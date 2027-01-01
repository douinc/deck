//! Windows receiver: tray app, Bluetooth LE peripheral, input injection.
//!
//! Threads:
//! - **UI thread** (`app`): Win32 message loop, tray icon and menu, the
//!   spotlight overlay windows. Everything that owns an `HWND`.
//! - **Bluetooth thread** (`ble`): creates/tears down the GATT service and
//!   checks adapter health every 3 s. WinRT callbacks (writes, subscriptions)
//!   arrive on the system thread pool and only touch shared state and the
//!   input queue.
//! - **Input thread** (`input`): applies decoded messages with `SendInput`,
//!   one at a time in arrival order, so typing never blocks Bluetooth.
//! - **Accessibility thread** (`targets`): queries UI Automation independently
//!   so a slow provider never blocks input or Bluetooth.
//! - **Update thread** (`updater`): checks for a new version once a day.

pub mod app;
pub mod autostart;
pub mod ble;
pub mod ime;
pub mod input;
pub mod spotlight;
pub mod system;
mod targets;
pub mod updater;
pub mod usb;

use std::sync::atomic::{AtomicIsize, Ordering};
use std::sync::{Arc, Mutex};

use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, WM_APP};

use crate::i18n::{tr, trf};

/// Posted to the main window when `Shared` changed (status or devices).
pub const WM_APP_STATE: u32 = WM_APP + 1;
/// Posted to the main window to turn the spotlight on (wParam 1) or off (0).
pub const WM_APP_SPOTLIGHT: u32 = WM_APP + 2;
/// Tray icon callback message.
pub const WM_APP_TRAY: u32 = WM_APP + 3;
/// Ring opacity (0–255) around the current cursor.
pub const WM_APP_HALO: u32 = WM_APP + 4;

/// A USB receiver's update ended (wParam: `usb::Outcome`).
pub const WM_APP_RECEIVER: u32 = WM_APP + 5;

/// Bluetooth state as shown in the tray menu.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BleStatus {
    Starting,
    Advertising,
    Paused,
    NoAdapter,
    PeripheralUnsupported,
    RadioOff,
    Error(String),
}

impl BleStatus {
    pub fn summary(&self) -> String {
        match self {
            BleStatus::Starting => tr("Starting Bluetooth…").into(),
            BleStatus::Advertising => tr("Ready: advertising over Bluetooth").into(),
            BleStatus::Paused => tr("Deck is paused").into(),
            BleStatus::NoAdapter => tr("No Bluetooth adapter found").into(),
            BleStatus::PeripheralUnsupported => {
                tr("This PC's Bluetooth can't act as a receiver (peripheral role not supported)").into()
            }
            BleStatus::RadioOff => tr("Bluetooth is off").into(),
            BleStatus::Error(e) => trf("Bluetooth error: {0}", &[e]),
        }
    }
}

/// State shared between threads, read by the UI when it draws the menu.
pub struct Shared {
    /// The main (hidden) window, as a raw value so it can cross threads.
    hwnd: AtomicIsize,
    pub display_name: String,
    pub status: Mutex<BleStatus>,
    /// Names of the connected remotes, sorted.
    pub devices: Mutex<Vec<String>>,
    /// Friendly name of the last slide command applied.
    pub last_command: Mutex<Option<&'static str>>,
    pub update: Mutex<Option<updater::Update>>,
    /// Percent done while a USB receiver is being updated.
    pub receiver_update: Mutex<Option<u8>>,
}

impl Shared {
    pub fn new(display_name: String) -> Arc<Shared> {
        Arc::new(Shared {
            hwnd: AtomicIsize::new(0),
            display_name,
            status: Mutex::new(BleStatus::Starting),
            devices: Mutex::new(Vec::new()),
            last_command: Mutex::new(None),
            update: Mutex::new(None),
            receiver_update: Mutex::new(None),
        })
    }

    pub fn set_hwnd(&self, hwnd: HWND) {
        self.hwnd.store(hwnd.0 as isize, Ordering::SeqCst);
    }

    /// Posts a message to the main window; a no-op before it exists.
    pub fn post(&self, msg: u32, wparam: usize) {
        let raw = self.hwnd.load(Ordering::SeqCst);
        if raw != 0 {
            unsafe {
                let _ = PostMessageW(Some(HWND(raw as *mut _)), msg, WPARAM(wparam), LPARAM(0));
            }
        }
    }

    pub fn set_status(&self, status: BleStatus) {
        let mut current = lock(&self.status);
        if *current != status {
            *current = status;
            drop(current);
            self.post(WM_APP_STATE, 0);
        }
    }

    pub fn set_devices(&self, devices: Vec<String>) {
        *lock(&self.devices) = devices;
        self.post(WM_APP_STATE, 0);
    }
}

/// Locks a mutex, recovering from poisoning (a panicked callback must not
/// take the receiver down with it).
pub fn lock<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

/// NUL-terminated UTF-16 for Win32.
pub fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

/// Copies `s` into a fixed UTF-16 buffer (e.g. a tray tooltip), truncating.
pub fn copy_wide(dst: &mut [u16], s: &str) {
    let mut n = 0;
    for unit in s.encode_utf16() {
        if n + 1 >= dst.len() {
            break;
        }
        dst[n] = unit;
        n += 1;
    }
    if !dst.is_empty() {
        dst[n] = 0;
    }
}
