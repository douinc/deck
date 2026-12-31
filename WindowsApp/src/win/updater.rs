//! Automatic updates for the plain Deck.exe. The Microsoft Store updates the
//! packaged build itself.
//!
//! Once a day Deck looks at the newest GitHub release, downloads it, checks its
//! signature and puts it in place of the running program. Windows doesn't let
//! a running .exe be overwritten, but it can be renamed. The new version runs from the
//! next start on: Deck never restarts on its own, someone may be presenting.

use std::ffi::{c_void, OsString};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use windows::core::{w, Error, Result, HSTRING, PCWSTR};
use windows::Win32::Foundation::E_FAIL;
use windows::Win32::Networking::WinHttp::{
    WinHttpCloseHandle, WinHttpConnect, WinHttpOpen, WinHttpOpenRequest, WinHttpQueryHeaders, WinHttpReadData,
    WinHttpReceiveResponse, WinHttpSendRequest, WinHttpSetTimeouts, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
    WINHTTP_FLAG_SECURE, WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_QUERY_STATUS_CODE,
};

use super::{autostart, lock, Shared, WM_APP_STATE};
use crate::update::Manifest;

/// Tells the new process that the old one is still quitting.
pub const RESTARTED: &str = "--restarted";
pub const RELEASE_PAGE: &str = "https://github.com/douinc/deck/releases/latest";

const HOST: PCWSTR = w!("github.com");
const FIRST_CHECK: Duration = Duration::from_secs(30);
const CHECK_EVERY: Duration = Duration::from_secs(24 * 60 * 60);
/// After a failure: no network yet, or a release that is still being published.
const RETRY_AFTER: Duration = Duration::from_secs(60 * 60);
const MAX_MANIFEST: usize = 4 * 1024;
const MAX_EXE: usize = 64 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Update {
    /// In place; runs from the next start on.
    Ready(String),
    /// Deck can't write to its own folder, so it has to be downloaded by hand.
    Available(String),
}

pub fn spawn(shared: Arc<Shared>) {
    if autostart::is_packaged() {
        return;
    }
    let Ok(exe) = std::env::current_exe() else { return };
    // Left by the previous update
    let _ = fs::remove_file(beside(&exe, ".old"));
    let _ = fs::remove_file(beside(&exe, ".new"));

    thread::spawn(move || {
        let mut installed = env!("CARGO_PKG_VERSION").to_string();
        thread::sleep(FIRST_CHECK);
        loop {
            let wait = match check(&exe, &installed) {
                Ok(Some(update)) => {
                    if let Update::Ready(version) = &update {
                        installed = version.clone();
                    }
                    *lock(&shared.update) = Some(update);
                    shared.post(WM_APP_STATE, 0);
                    CHECK_EVERY
                }
                Ok(None) => CHECK_EVERY,
                Err(_) => RETRY_AFTER,
            };
            thread::sleep(wait);
        }
    });
}

/// Starts the program that is now in Deck's place. The caller then quits.
pub fn start_new_version() -> bool {
    std::env::current_exe().is_ok_and(|exe| std::process::Command::new(exe).arg(RESTARTED).spawn().is_ok())
}

fn check(exe: &Path, installed: &str) -> Result<Option<Update>> {
    let text = get("/douinc/deck/releases/latest/download/Deck-windows-update.txt", MAX_MANIFEST)?;
    let manifest = Manifest::parse(&String::from_utf8_lossy(&text)).ok_or(Error::from(E_FAIL))?;
    if !manifest.is_newer_than(installed) {
        return Ok(None);
    }
    let program = get(&format!("/douinc/deck/releases/download/v{}/{}", manifest.version, manifest.asset()), MAX_EXE)?;
    if !manifest.matches(&program) {
        return Err(E_FAIL.into());
    }
    Ok(Some(match replace(exe, &program) {
        Ok(()) => Update::Ready(manifest.version),
        Err(_) => Update::Available(manifest.version),
    }))
}

/// Puts `program` where the running `exe` is, or leaves everything as it was.
fn replace(exe: &Path, program: &[u8]) -> io::Result<()> {
    let (new, old) = (beside(exe, ".new"), beside(exe, ".old"));
    if let Err(error) = fs::write(&new, program) {
        let _ = fs::remove_file(&new);
        return Err(error);
    }
    // Still running if this is the second update since Deck started
    if old.exists() && fs::remove_file(&old).is_err() {
        // Then `exe` isn't running, and can be overwritten
        return fs::rename(&new, exe);
    }
    fs::rename(exe, &old)?;
    fs::rename(&new, exe).inspect_err(|_| {
        let _ = fs::rename(&old, exe);
    })
}

fn beside(exe: &Path, suffix: &str) -> PathBuf {
    let mut name = OsString::from(exe);
    name.push(suffix);
    name.into()
}

struct Handle(*mut c_void);

impl Handle {
    fn new(raw: *mut c_void) -> Result<Handle> {
        if raw.is_null() {
            return Err(Error::from_thread());
        }
        Ok(Handle(raw))
    }
}

impl Drop for Handle {
    fn drop(&mut self) {
        unsafe {
            let _ = WinHttpCloseHandle(self.0);
        }
    }
}

/// The body of `https://github.com<path>`, following redirects.
fn get(path: &str, limit: usize) -> Result<Vec<u8>> {
    unsafe {
        let session = Handle::new(WinHttpOpen(
            w!("Deck"),
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
            PCWSTR::null(),
            PCWSTR::null(),
            0,
        ))?;
        WinHttpSetTimeouts(session.0, 15_000, 15_000, 30_000, 30_000)?;
        let connection = Handle::new(WinHttpConnect(session.0, HOST, 443, 0))?;
        let request = Handle::new(WinHttpOpenRequest(
            connection.0,
            w!("GET"),
            &HSTRING::from(path),
            PCWSTR::null(),
            PCWSTR::null(),
            std::ptr::null(),
            WINHTTP_FLAG_SECURE,
        ))?;
        WinHttpSendRequest(request.0, None, None, 0, 0, 0)?;
        WinHttpReceiveResponse(request.0, std::ptr::null_mut())?;

        let mut status = 0u32;
        let mut size = size_of::<u32>() as u32;
        WinHttpQueryHeaders(
            request.0,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            PCWSTR::null(),
            Some((&raw mut status).cast()),
            &mut size,
            std::ptr::null_mut(),
        )?;
        if status != 200 {
            return Err(E_FAIL.into());
        }

        let mut body = Vec::new();
        let mut chunk = vec![0u8; 64 * 1024];
        loop {
            let mut read = 0u32;
            WinHttpReadData(request.0, chunk.as_mut_ptr().cast(), chunk.len() as u32, &mut read)?;
            if read == 0 {
                return Ok(body);
            }
            body.extend_from_slice(&chunk[..read as usize]);
            if body.len() > limit {
                return Err(E_FAIL.into());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::{Command, Stdio};

    /// On a real running program, because renaming one is what this relies on.
    #[test]
    fn replaces_a_running_program() {
        let folder = std::env::temp_dir().join(format!("deck-update-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let exe = folder.join("Deck.exe");
        fs::copy(std::env::var("ComSpec").unwrap(), &exe).unwrap();
        // Waits for input that never comes
        let mut running = Command::new(&exe).stdin(Stdio::piped()).stdout(Stdio::null()).spawn().unwrap();

        assert!(fs::write(&exe, b"x").is_err(), "the program should be locked");
        replace(&exe, b"first").unwrap();
        assert_eq!(fs::read(&exe).unwrap(), b"first");
        replace(&exe, b"second").unwrap();
        assert_eq!(fs::read(&exe).unwrap(), b"second");
        assert!(running.try_wait().unwrap().is_none(), "the old one should still run");

        running.kill().unwrap();
        running.wait().unwrap();
        replace(&exe, b"third").unwrap();
        assert_eq!(fs::read(&exe).unwrap(), b"third");
        fs::remove_dir_all(&folder).unwrap();
    }

    #[test]
    fn downloads_from_a_release() {
        let path = "/douinc/deck/releases/download/v2.5.0/Deck-2.5.0-windows-x64.exe";
        let program = get(path, MAX_EXE).unwrap();
        assert!(program.starts_with(b"MZ") && program.len() > 100_000);
        assert!(get(path, 1000).is_err(), "over the limit");
        assert!(get("/douinc/deck/releases/download/v0.0.0/none", MAX_EXE).is_err(), "not found");
    }
}
