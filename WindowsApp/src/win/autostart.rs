//! Launch at Login.
//!
//! - **Plain Deck.exe**: a value under `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
//! - **Microsoft Store (MSIX) package**: the package's `windows.startupTask`
//!   (`StartupTask` id [`TASK_ID`], declared in `packaging/AppxManifest.xml`).
//!   Writes to `HKCU` from a packaged app land in a private per-app copy of
//!   the registry, so the Run key would silently do nothing there.

use windows::core::{w, HSTRING, PCWSTR, PWSTR};
use windows::ApplicationModel::{StartupTask, StartupTaskState};
use windows::Win32::Foundation::APPMODEL_ERROR_NO_PACKAGE;
use windows::Win32::Storage::Packaging::Appx::GetCurrentPackageFullName;
use windows::Win32::System::Registry::{
    RegDeleteKeyValueW, RegGetValueW, RegSetKeyValueW, HKEY_CURRENT_USER, REG_SZ, RRF_RT_REG_SZ,
};

const RUN_KEY: PCWSTR = w!("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
const VALUE_NAME: PCWSTR = w!("Deck");
/// `TaskId` of the startup task in the package manifest.
const TASK_ID: &str = "DeckStartup";

/// Why Launch at Login couldn't be turned on.
pub enum AutostartError {
    /// The user turned Deck off in Settings → Apps → Startup; only they can turn it back on there.
    DisabledInSettings,
    /// A policy set by the PC's administrator decides it.
    ManagedByPolicy,
    Other,
}

/// True when this copy of Deck runs from an MSIX package (the Microsoft Store build).
pub fn is_packaged() -> bool {
    let mut length = 0u32;
    let result = unsafe { GetCurrentPackageFullName(&mut length, PWSTR::null()) };
    result != APPMODEL_ERROR_NO_PACKAGE
}

fn startup_task() -> windows::core::Result<StartupTask> {
    StartupTask::GetAsync(&HSTRING::from(TASK_ID))?.join()
}

pub fn is_enabled() -> bool {
    if is_packaged() {
        return startup_task()
            .and_then(|task| task.State())
            .map(|state| state == StartupTaskState::Enabled || state == StartupTaskState::EnabledByPolicy)
            .unwrap_or(false);
    }
    let mut size = 0u32;
    unsafe { RegGetValueW(HKEY_CURRENT_USER, RUN_KEY, VALUE_NAME, RRF_RT_REG_SZ, None, None, Some(&mut size)).is_ok() }
}

pub fn set_enabled(enabled: bool) -> Result<(), AutostartError> {
    if is_packaged() {
        return set_task_enabled(enabled);
    }
    set_run_key(enabled).map_err(|_| AutostartError::Other)
}

fn set_task_enabled(enabled: bool) -> Result<(), AutostartError> {
    let task = startup_task().map_err(|_| AutostartError::Other)?;
    if !enabled {
        return task.Disable().map_err(|_| AutostartError::Other);
    }
    let state = task
        .RequestEnableAsync()
        .and_then(|op| op.join())
        .map_err(|_| AutostartError::Other)?;
    match state {
        StartupTaskState::Enabled | StartupTaskState::EnabledByPolicy => Ok(()),
        StartupTaskState::DisabledByUser => Err(AutostartError::DisabledInSettings),
        StartupTaskState::DisabledByPolicy => Err(AutostartError::ManagedByPolicy),
        _ => Err(AutostartError::Other),
    }
}

fn set_run_key(enabled: bool) -> windows::core::Result<()> {
    unsafe {
        if !enabled {
            return RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN_KEY, VALUE_NAME).ok();
        }
        let exe = std::env::current_exe().map_err(|_| windows::core::Error::from_thread())?;
        let command = super::wide(&format!("\"{}\"", exe.display()));
        RegSetKeyValueW(
            HKEY_CURRENT_USER,
            RUN_KEY,
            VALUE_NAME,
            REG_SZ.0,
            Some(command.as_ptr().cast()),
            (command.len() * 2) as u32,
        )
        .ok()
    }
}

/// If Launch at Login is on, points it at this copy of Deck.exe (the user
/// may have moved it since). The packaged build's startup task always
/// starts the installed version, so there is nothing to refresh.
pub fn refresh() {
    if !is_packaged() && is_enabled() {
        let _ = set_run_key(true);
    }
}
