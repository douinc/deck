//! Keeps an input method from composing typed text while the remote's
//! keyboard is open (the Windows side of `KeyboardLayoutService.swift`).
//!
//! Best effort. Text arrives as `KEYEVENTF_UNICODE` (`VK_PACKET`) events,
//! which most IMEs pass straight through, but an open Korean, Japanese or
//! Chinese IME can still swallow or recompose them, and turns shortcut
//! letters into composition. While a session is open we close the IME of
//! the foreground window through its default IME window
//! (`WM_IME_CONTROL`/`IMC_SETOPENSTATUS`, which works across processes),
//! and reopen it when the session ends or the remote disconnects.
//!
//! Limits: only the window that was in front when typing began is
//! restored; apps using a TSF-only text stack without IMM compatibility
//! may ignore the request; and a user who switches the IME back on in the
//! same window during the session is left alone.

use std::time::Duration;

use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::Input::Ime::ImmGetDefaultIMEWnd;
use windows::Win32::UI::WindowsAndMessaging::{
    GetForegroundWindow, SendMessageTimeoutW, SMTO_ABORTIFHUNG, WM_IME_CONTROL,
};

const IMC_GETOPENSTATUS: usize = 0x0005;
const IMC_SETOPENSTATUS: usize = 0x0006;
const TIMEOUT: Duration = Duration::from_millis(200);

#[derive(Default)]
pub struct ImeGuard {
    /// The window whose IME we closed, and whether it was open before.
    held: Option<(isize, bool)>,
}

impl ImeGuard {
    /// Closes the foreground window's IME (no-op if already done for it).
    pub fn hold(&mut self) {
        let foreground = unsafe { GetForegroundWindow() };
        if foreground.0.is_null() {
            return;
        }
        if let Some((hwnd, _)) = self.held {
            if hwnd == foreground.0 as isize {
                // Already handled. If the user turned the IME back on
                // themselves, leave it on rather than fight them.
                return;
            }
            self.release();
        }
        let was_open = match ime_window(foreground) {
            Some(ime) => {
                let open = send(ime, IMC_GETOPENSTATUS, 0).unwrap_or(0) != 0;
                if open {
                    let _ = send(ime, IMC_SETOPENSTATUS, 0);
                }
                open
            }
            None => false,
        };
        self.held = Some((foreground.0 as isize, was_open));
    }

    /// Gives the window its IME back, if we closed one.
    pub fn release(&mut self) {
        if let Some((hwnd, true)) = self.held.take() {
            if let Some(ime) = ime_window(HWND(hwnd as *mut _)) {
                let _ = send(ime, IMC_SETOPENSTATUS, 1);
            }
        }
    }
}

fn ime_window(hwnd: HWND) -> Option<HWND> {
    let ime = unsafe { ImmGetDefaultIMEWnd(hwnd) };
    (!ime.0.is_null()).then_some(ime)
}

fn send(ime: HWND, command: usize, value: isize) -> Option<usize> {
    let mut result = 0usize;
    let ok = unsafe {
        SendMessageTimeoutW(
            ime,
            WM_IME_CONTROL,
            WPARAM(command),
            LPARAM(value),
            SMTO_ABORTIFHUNG,
            TIMEOUT.as_millis() as u32,
            Some(&mut result),
        )
    };
    (ok.0 != 0).then_some(result)
}
