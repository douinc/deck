//! Process-level setup: display name, single instance, DPI awareness.

use windows::core::{w, PWSTR};
use windows::Win32::Foundation::{CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE};
use windows::Win32::Globalization::GetUserDefaultUILanguage;
use windows::Win32::System::SystemInformation::{ComputerNamePhysicalDnsHostname, GetComputerNameExW};
use windows::Win32::System::Threading::CreateMutexW;
use windows::Win32::UI::HiDpi::{SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};

/// The name remotes list this PC under: the device name from
/// Settings › System › About (the DNS host name, e.g. "DONNY-LAPTOP").
/// It is also the name Windows gives the PC's Bluetooth radio.
pub fn display_name() -> String {
    unsafe {
        let mut len = 0u32;
        // First call reports the size needed (including the NUL).
        let _ = GetComputerNameExW(ComputerNamePhysicalDnsHostname, None, &mut len);
        if len > 0 {
            let mut buf = vec![0u16; len as usize];
            if GetComputerNameExW(ComputerNamePhysicalDnsHostname, Some(PWSTR(buf.as_mut_ptr())), &mut len).is_ok() {
                let name = String::from_utf16_lossy(&buf[..len as usize]);
                if !name.trim().is_empty() {
                    return name;
                }
            }
        }
    }
    std::env::var("COMPUTERNAME").unwrap_or_else(|_| "Windows PC".into())
}

/// The LANGID Windows shows its own menus in.
pub fn ui_language() -> u16 {
    unsafe { GetUserDefaultUILanguage() }
}

/// Holds a named mutex for the life of the process. Returns `None` if
/// another Deck is already running in this session.
pub fn single_instance() -> Option<HANDLE> {
    unsafe {
        let handle = CreateMutexW(None, false, w!("Local\\com.dou.deck.windows.receiver")).ok()?;
        if GetLastError() == ERROR_ALREADY_EXISTS {
            // Or this process would keep the mutex alive itself
            let _ = CloseHandle(handle);
            return None;
        }
        Some(handle)
    }
}

/// `single_instance`, giving the version this one replaces time to quit.
pub fn single_instance_after_restart() -> Option<HANDLE> {
    for _ in 0..100 {
        if let Some(handle) = single_instance() {
            return Some(handle);
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    None
}

/// Per-monitor v2 DPI awareness. The embedded manifest already asks for it;
/// this covers builds without the manifest and fails harmlessly otherwise.
pub fn enable_dpi_awareness() {
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
}
