//! Deck for Windows: receiver for the Deck presentation remote, over
//! Bluetooth LE. The Windows counterpart of `MacApp/`.
//!
//! The protocol, key mapping and motion math are platform independent and
//! unit tested on any host (`cargo test`); everything that touches Windows
//! lives in `win/` and only builds for Windows targets.

#![cfg_attr(not(test), windows_subsystem = "windows")]
#![cfg_attr(not(windows), allow(dead_code))]

mod i18n;
mod keymap;
mod motion;
mod protocol;
mod receiver;
mod snap;
mod strings;
mod update;
#[cfg(windows)]
mod win;

#[cfg(windows)]
fn main() {
    win::app::run();
}

#[cfg(not(windows))]
fn main() {
    println!(
        "Deck for Windows {} is a Windows app. Build it for a Windows target, e.g. \
         `cargo build --release --target x86_64-pc-windows-msvc` on Windows.",
        env!("CARGO_PKG_VERSION")
    );
}
