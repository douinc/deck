//! Applies decoded messages as keyboard and mouse input, on one worker
//! thread in arrival order. The Windows side of `KeystrokeService.swift`
//! and `PointerService.swift`.
//!
//! `SendInput` can't reach windows of elevated (administrator) apps unless
//! Deck itself runs elevated (UIPI); the input is silently dropped there,
//! as it is on the secure desktop (UAC prompts, the lock screen).

use std::sync::mpsc::{Receiver, RecvTimeoutError};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use windows::Win32::Foundation::POINT;
use windows::Win32::Graphics::Gdi::{
    GetMonitorInfoW, MonitorFromPoint, MONITORINFO, MONITOR_DEFAULTTONEAREST, MONITOR_DEFAULTTONULL,
};
use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    GetKeyboardLayout, MapVirtualKeyW, SendInput, VkKeyScanExW, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE,
    KEYBDINPUT, KEYBD_EVENT_FLAGS, KEYEVENTF_EXTENDEDKEY, KEYEVENTF_KEYUP, KEYEVENTF_UNICODE, MAPVK_VK_TO_VSC,
    MOUSEEVENTF_ABSOLUTE, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MOVE,
    MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_VIRTUALDESK, MOUSEEVENTF_WHEEL, MOUSEINPUT,
    MOUSE_EVENT_FLAGS, VIRTUAL_KEY,
};
use windows::Win32::UI::WindowsAndMessaging::{
    GetCursorPos, GetForegroundWindow, GetSystemMetrics, GetWindowThreadProcessId, SetCursorPos, SM_CXVIRTUALSCREEN,
    SM_CYVIRTUALSCREEN, SM_SWAPBUTTON, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
};

use super::ble::Feedback;
use super::ime::ImeGuard;
use super::spotlight::SpotlightLink;
use super::targets::Targets;
use super::{lock, Shared};
use crate::i18n::tr;
use crate::keymap::{self, plan_text, Stroke, TypePiece, WinMods};
use crate::motion::{self, Accumulator, Rect};
use crate::protocol::{KeyboardMessage, Message, PointerMessage, SlideCommand, SnapStrength, MAX_DELETE};
use crate::snap::{Motion, Pixel};

/// Key hold for commands and shortcuts.
const KEY_HOLD: Duration = Duration::from_millis(10);
/// Key hold while typing: typing doesn't need the full 10 ms.
const TYPING_HOLD: Duration = Duration::from_millis(3);
/// Mouse button hold for a click.
const CLICK_HOLD: Duration = Duration::from_millis(10);

pub enum Job {
    Apply(Message, String),
    /// Every remote is gone: give the IME back.
    AllDisconnected,
    Quit,
}

pub fn spawn(shared: Arc<Shared>, spotlight: SpotlightLink, rx: Receiver<Job>, feedback: Feedback) -> JoinHandle<()> {
    thread::Builder::new()
        .name("deck-input".into())
        .spawn(move || Worker::new(shared, spotlight, feedback).run(rx))
        .expect("spawn input thread")
}

/// Without `ptr:hold` for this long, a drag's remote is gone: let go.
const DRAG_TIMEOUT: Duration = Duration::from_secs(2);

const FRAME: Duration = Duration::from_millis(16);

struct Animation {
    motion: Motion,
    last_pixel: Pixel,
    halo_visible: bool,
    last_move: Instant,
    last_frame: Instant,
}

struct Worker {
    feedback: Feedback,
    owner: Option<String>,
    /// From the remote's Snap Strength; older remotes never send it.
    snap_strength: SnapStrength,
    targets: Targets,
    animation: Option<Animation>,
    shared: Arc<Shared>,
    spotlight: SpotlightLink,
    ime: ImeGuard,
    pointer: Accumulator,
    scroll: Accumulator,
    /// The primary button is down for a drag; when its remote last said so.
    drag: Option<Instant>,
}

impl Worker {
    fn new(shared: Arc<Shared>, spotlight: SpotlightLink, feedback: Feedback) -> Self {
        Worker {
            feedback,
            owner: None,
            snap_strength: SnapStrength::default(),
            targets: Targets::new(),
            animation: None,
            shared,
            spotlight,
            ime: ImeGuard::default(),
            pointer: Accumulator::default(),
            scroll: Accumulator::default(),
            drag: None,
        }
    }

    fn run(mut self, rx: Receiver<Job>) {
        loop {
            // A continuous stream of input must not starve the animation.
            let job = if let Some(a) = &self.animation {
                let wait = FRAME.saturating_sub(a.last_frame.elapsed());
                if wait.is_zero() {
                    self.tick();
                    continue;
                }
                match rx.recv_timeout(wait) {
                    Ok(job) => job,
                    Err(RecvTimeoutError::Timeout) => continue,
                    Err(RecvTimeoutError::Disconnected) => break,
                }
            } else if let Some(heard) = self.drag {
                match rx.recv_timeout(DRAG_TIMEOUT.saturating_sub(heard.elapsed())) {
                    Ok(job) => job,
                    Err(RecvTimeoutError::Timeout) => {
                        self.end_drag();
                        continue;
                    }
                    Err(RecvTimeoutError::Disconnected) => break,
                }
            } else if let Ok(job) = rx.recv() {
                job
            } else {
                break;
            };
            match job {
                Job::Apply(message, device) => self.apply(message, device),
                Job::AllDisconnected => {
                    self.owner = None;
                    self.stop_motion();
                    self.end_drag();
                    self.ime.release();
                }
                Job::Quit => break,
            }
        }
        self.end_drag();
        self.ime.release();
        self.spotlight.set(false);
    }

    fn apply(&mut self, message: Message, device: String) {
        match message {
            Message::Slide(command) => {
                press(Stroke::plain(keymap::slide_vk(command)), KEY_HOLD);
                *lock(&self.shared.last_command) = Some(friendly_name(command));
                self.shared.post(super::WM_APP_STATE, 0);
            }
            Message::Pointer(pointer) => self.pointer(pointer, device),
            Message::Keyboard(keyboard) => self.keyboard(keyboard),
            // Link-level messages are handled by the Bluetooth layer.
            Message::Keepalive | Message::KeepaliveAck | Message::Hello(_) => {}
        }
    }

    // MARK: Pointer

    fn pointer(&mut self, message: PointerMessage, device: String) {
        if let PointerMessage::Spotlight(on) = message {
            self.spotlight.set(on);
            return;
        }
        // Any pointer traffic proves the remote is still holding the button.
        self.spotlight.keep_alive();
        if self.owner.as_ref().is_some_and(|owner| owner != &device) {
            self.stop_motion();
            self.owner = None;
        }
        match message {
            PointerMessage::Move { dx, dy } => self.move_by(dx, dy),
            PointerMessage::Click => {
                self.stop_motion();
                self.end_drag();
                click(false);
            }
            PointerMessage::Press => {
                self.stop_motion();
                if self.drag.replace(Instant::now()).is_none() {
                    button(false, true);
                }
            }
            PointerMessage::Hold => {
                if let Some(heard) = &mut self.drag {
                    *heard = Instant::now();
                }
            }
            PointerMessage::Release => self.end_drag(),
            PointerMessage::RightClick => {
                self.stop_motion();
                self.end_drag();
                click(true);
            }
            PointerMessage::Scroll { dx, dy } => {
                self.stop_motion();
                self.scroll_by(dx, dy);
            }
            PointerMessage::Snap(on) => {
                self.stop_motion();
                self.owner = on.then_some(device);
                if on {
                    self.targets.refresh();
                }
            }
            PointerMessage::SnapStrength(strength) => self.snap_strength = strength,
            PointerMessage::Spotlight(_) => {}
        }
    }

    fn end_drag(&mut self) {
        if self.drag.take().is_some() {
            button(false, false);
        }
    }

    /// Moves by (dx, dy) points. Points are DIPs, so they are scaled by the
    /// DPI of the display under the cursor; this process is per-monitor
    /// aware, so cursor coordinates are physical pixels.
    fn move_by(&mut self, dx: f64, dy: f64) {
        let Some(current) = cursor_pos() else { return };
        let scale = dpi_scale(current);
        let (step_x, step_y) = self.pointer.add(dx * scale, dy * scale);
        if step_x == 0 && step_y == 0 {
            return;
        }
        let here = (current.x, current.y);
        // Snapping would pull what is being dragged off its path.
        if self.owner.is_none() || self.drag.is_some() {
            let wanted = (current.x.saturating_add(step_x), current.y.saturating_add(step_y));
            move_to(clamp_to_monitors(wanted, here));
            return;
        }
        if self.interrupted(here) {
            self.stop_motion();
        }
        self.targets.refresh();
        let now = Instant::now();
        let reach = self.snap_strength.reach();
        let a = self.animation.get_or_insert_with(|| Animation {
            motion: Motion::new(here).with_reach(reach),
            last_pixel: here,
            halo_visible: false,
            last_move: now,
            last_frame: now,
        });
        a.last_move = now;
        let (x, y) = a.motion.free;
        let free = clamp_to_monitors((x.saturating_add(step_x), y.saturating_add(step_y)), here);
        self.render(here, free, scale, now, false);
    }

    fn interrupted(&self, here: Pixel) -> bool {
        self.animation.as_ref().is_some_and(|a| {
            self.targets.foreground_changed()
                || a.last_pixel.0.abs_diff(here.0) > 2
                || a.last_pixel.1.abs_diff(here.1) > 2
        })
    }

    fn stop_motion(&mut self) {
        if self.animation.take().is_some() {
            self.shared.post(super::WM_APP_HALO, 0);
        }
        self.targets.invalidate();
        self.pointer = Accumulator::default();
    }

    fn tick(&mut self) {
        let Some(p) = cursor_pos() else { return self.stop_motion() };
        let here = (p.x, p.y);
        let Some(a) = &self.animation else { return };
        if self.interrupted(here) || a.last_move.elapsed() >= Duration::from_secs(1) {
            return self.stop_motion();
        }
        let free = a.motion.free;
        self.render(here, free, dpi_scale(p), Instant::now(), true);
    }

    fn render(&mut self, here: Pixel, free: Pixel, scale: f64, now: Instant, tick: bool) {
        let Some(a) = &mut self.animation else { return };
        let idle = now.duration_since(a.last_move) > Duration::from_millis(350);
        if !idle {
            // The first snapshot may arrive after the last move.
            if tick {
                self.targets.refresh();
            }
            if a.motion.update(free, scale, self.targets.rects(), now) {
                if let Some(device) = &self.owner {
                    self.feedback.snapped(device);
                }
            }
        }
        if tick {
            a.motion.step(now.duration_since(a.last_frame).as_secs_f64(), idle);
            a.last_frame = now;
        }
        let target = clamp_to_monitors(a.motion.pixel(), here);
        if target != here {
            move_to(target);
        }
        a.last_pixel = target;
        if tick {
            let opacity = (a.motion.intensity * 255.0).round() as usize;
            if opacity != 0 || a.halo_visible {
                self.shared.post(super::WM_APP_HALO, opacity);
                a.halo_visible = opacity != 0;
            }
        }
    }

    fn scroll_by(&mut self, dx: f64, dy: f64) {
        let (wheel, hwheel) = motion::scroll_to_wheel(dx, dy);
        let (h, v) = self.scroll.add(hwheel, wheel);
        if v != 0 {
            send(&[mouse(0, 0, v as u32, MOUSEEVENTF_WHEEL)]);
        }
        if h != 0 {
            send(&[mouse(0, 0, h as u32, MOUSEEVENTF_HWHEEL)]);
        }
    }

    // MARK: Keyboard

    fn keyboard(&mut self, message: KeyboardMessage) {
        match message {
            KeyboardMessage::Session(false) => {
                self.ime.release();
                return;
            }
            // An edit without a session still gets the IME closed.
            _ => self.ime.hold(),
        }
        match message {
            KeyboardMessage::Session(_) => {}
            KeyboardMessage::Edit { delete, insert } => {
                for _ in 0..delete.min(MAX_DELETE) {
                    press(Stroke::plain(keymap::vk::BACK), TYPING_HOLD);
                }
                type_text(&insert);
            }
            KeyboardMessage::Key { key, mods } => {
                for stroke in keymap::translate_key(key, mods) {
                    press(stroke, KEY_HOLD);
                }
            }
            KeyboardMessage::Shortcut { ch, mods } => {
                if let Some(vk) = shortcut_vk(ch) {
                    press(Stroke { vk, mods: WinMods::from_remote(mods) }, KEY_HOLD);
                }
            }
        }
    }
}

fn friendly_name(command: SlideCommand) -> &'static str {
    match command {
        SlideCommand::Next => tr("Next Slide"),
        SlideCommand::Previous => tr("Previous Slide"),
        SlideCommand::Start => tr("Start Slideshow"),
        SlideCommand::End => tr("End Slideshow"),
        SlideCommand::Black => tr("Black Screen"),
    }
}

// MARK: - Keyboard events

fn key(vk: u16, up: bool) -> INPUT {
    let scan = unsafe { MapVirtualKeyW(vk as u32, MAPVK_VK_TO_VSC) } as u16;
    let mut flags = KEYBD_EVENT_FLAGS(0);
    if keymap::is_extended(vk) {
        flags |= KEYEVENTF_EXTENDEDKEY;
    }
    if up {
        flags |= KEYEVENTF_KEYUP;
    }
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT { wVk: VIRTUAL_KEY(vk), wScan: scan, dwFlags: flags, time: 0, dwExtraInfo: 0 },
        },
    }
}

fn unicode(unit: u16, up: bool) -> INPUT {
    let flags = if up { KEYEVENTF_UNICODE | KEYEVENTF_KEYUP } else { KEYEVENTF_UNICODE };
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT { wVk: VIRTUAL_KEY(0), wScan: unit, dwFlags: flags, time: 0, dwExtraInfo: 0 },
        },
    }
}

/// Modifiers down, key down, hold, key up, modifiers up (reverse order).
fn press(stroke: Stroke, hold: Duration) {
    let mods = stroke.mods.keys();
    let mut down: Vec<INPUT> = mods.iter().map(|&m| key(m, false)).collect();
    down.push(key(stroke.vk, false));
    send(&down);
    thread::sleep(hold);
    let mut up = vec![key(stroke.vk, true)];
    up.extend(mods.iter().rev().map(|&m| key(m, true)));
    send(&up);
}

/// Types text as Unicode, independent of the keyboard layout. Line breaks
/// and tabs are sent as keys, since only keys act as Return and Tab.
fn type_text(text: &str) {
    for piece in plan_text(text) {
        match piece {
            TypePiece::Key(vk) => press(Stroke::plain(vk), TYPING_HOLD),
            TypePiece::Units(units) => {
                // A surrogate pair is two consecutive units, high then low.
                let events: Vec<INPUT> = units.iter().flat_map(|&u| [unicode(u, false), unicode(u, true)]).collect();
                send(&events);
                thread::sleep(TYPING_HOLD);
            }
        }
    }
}

/// The virtual key that types `ch` (lowercased) on the foreground window's
/// keyboard layout; Latin letters and digits fall back to their ASCII keys
/// when the layout has no such key (Cyrillic, Greek, …), so ⌘C still copies.
fn shortcut_vk(ch: char) -> Option<u16> {
    let lower = ch.to_lowercase().next().unwrap_or(ch);
    if (lower as u32) <= 0xFFFF {
        unsafe {
            let thread = GetWindowThreadProcessId(GetForegroundWindow(), None);
            let layout = GetKeyboardLayout(thread);
            let result = VkKeyScanExW(lower as u16, layout);
            if result != -1 {
                let vk = (result as u16) & 0xFF;
                if vk != 0xFF {
                    return Some(vk);
                }
            }
        }
    }
    keymap::fallback_char_vk(ch)
}

// MARK: - Mouse events

fn mouse(dx: i32, dy: i32, data: u32, flags: MOUSE_EVENT_FLAGS) -> INPUT {
    INPUT {
        r#type: INPUT_MOUSE,
        Anonymous: INPUT_0 { mi: MOUSEINPUT { dx, dy, mouseData: data, dwFlags: flags, time: 0, dwExtraInfo: 0 } },
    }
}

fn send(inputs: &[INPUT]) {
    unsafe {
        SendInput(inputs, std::mem::size_of::<INPUT>() as i32);
    }
}

fn cursor_pos() -> Option<POINT> {
    let mut p = POINT::default();
    unsafe { GetCursorPos(&mut p) }.ok().map(|_| p)
}

pub(super) fn dpi_scale(at: POINT) -> f64 {
    unsafe {
        let monitor = MonitorFromPoint(at, MONITOR_DEFAULTTONEAREST);
        let (mut x, mut y) = (0u32, 0u32);
        match GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut x, &mut y) {
            Ok(()) if x > 0 => x as f64 / 96.0,
            _ => 1.0,
        }
    }
}

/// Keeps the cursor on a display; moving off every display clamps to the
/// edge of the display the cursor came from.
fn clamp_to_monitors(wanted: (i32, i32), origin: (i32, i32)) -> (i32, i32) {
    unsafe {
        let on_a_display = !MonitorFromPoint(POINT { x: wanted.0, y: wanted.1 }, MONITOR_DEFAULTTONULL).is_invalid();
        if on_a_display {
            return wanted;
        }
        let home = MonitorFromPoint(POINT { x: origin.0, y: origin.1 }, MONITOR_DEFAULTTONEAREST);
        let mut info = MONITORINFO { cbSize: std::mem::size_of::<MONITORINFO>() as u32, ..Default::default() };
        if !GetMonitorInfoW(home, &mut info).as_bool() {
            return origin;
        }
        let r = info.rcMonitor;
        motion::clamp_to_displays(
            wanted,
            origin,
            &[Rect { left: r.left, top: r.top, right: r.right, bottom: r.bottom }],
        )
    }
}

/// Absolute move, so Windows' pointer acceleration ("Enhance pointer
/// precision") can't distort the remote's motion. Sent as real input so it
/// wakes the display and unhides a cursor a slideshow has hidden; corrected
/// with `SetCursorPos` if rounding landed on a neighbouring pixel.
fn move_to((x, y): (i32, i32)) {
    unsafe {
        let left = GetSystemMetrics(SM_XVIRTUALSCREEN);
        let top = GetSystemMetrics(SM_YVIRTUALSCREEN);
        let width = GetSystemMetrics(SM_CXVIRTUALSCREEN);
        let height = GetSystemMetrics(SM_CYVIRTUALSCREEN);
        let nx = motion::normalize_absolute(x, left, width);
        let ny = motion::normalize_absolute(y, top, height);
        send(&[mouse(nx, ny, 0, MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK)]);
        if let Some(p) = cursor_pos() {
            if p.x != x || p.y != y {
                let _ = SetCursorPos(x, y);
            }
        }
    }
}

/// A primary or secondary click at the cursor.
fn click(secondary: bool) {
    button(secondary, true);
    thread::sleep(CLICK_HOLD);
    button(secondary, false);
}

/// Presses or releases a button at the cursor. `SendInput` buttons are
/// physical, so with swapped buttons the primary one is the right button.
fn button(secondary: bool, down: bool) {
    let swapped = unsafe { GetSystemMetrics(SM_SWAPBUTTON) } != 0;
    let flags = match (swapped != secondary, down) {
        (true, true) => MOUSEEVENTF_RIGHTDOWN,
        (true, false) => MOUSEEVENTF_RIGHTUP,
        (false, true) => MOUSEEVENTF_LEFTDOWN,
        (false, false) => MOUSEEVENTF_LEFTUP,
    };
    send(&[mouse(0, 0, 0, flags)]);
}
