//! Dims every display except a circle around the cursor while the remote's
//! pointer button is held in spotlight mode. The Windows side of
//! `SpotlightOverlay.swift`.
//!
//! One black, layered, click-through, topmost tool window per monitor. The
//! hole is a window region (rect minus ellipse) moved with the cursor on a
//! ~60 Hz timer, and the dim is the window's constant alpha, so no
//! full-screen bitmaps are redrawn per frame. Region edges are not
//! anti-aliased.
//!
//! Runs on the UI thread; other threads talk to it through [`SpotlightLink`].

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use windows::core::{w, BOOL, PCWSTR};
use windows::Win32::Foundation::{COLORREF, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::{
    CombineRgn, CreateEllipticRgn, CreateRectRgn, DeleteObject, EnumDisplayMonitors, GetStockObject, SetWindowRgn,
    BLACK_BRUSH, HBRUSH, HDC, HMONITOR, RGN_DIFF,
};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, GetCursorPos, KillTimer, RegisterClassW,
    SetLayeredWindowAttributes, SetTimer, SetWindowPos, ShowWindow, HTTRANSPARENT, HWND_TOPMOST, LWA_ALPHA,
    SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SW_HIDE, SW_SHOWNOACTIVATE, WM_NCHITTEST, WNDCLASSW, WS_EX_LAYERED,
    WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT, WS_POPUP,
};

use super::{Shared, WM_APP_SPOTLIGHT};
use crate::motion::spotlight_radius;

const DIM_OPACITY: f64 = 0.65;
const FADE: Duration = Duration::from_millis(150);
/// The remote re-sends "on" twice a second while held. If those stop
/// (dropped link, app killed mid-hold) the overlay lifts itself rather than
/// leaving the screen dimmed with nobody able to turn it off.
const TIMEOUT_MS: u64 = 2000;
const FRAME_MS: u32 = 16;
/// Timer id on the main window.
pub const TIMER_ID: usize = 0x5B07;

const CLASS_NAME: PCWSTR = w!("DeckSpotlightOverlay");

static EPOCH: OnceLock<Instant> = OnceLock::new();

fn now_ms() -> u64 {
    EPOCH.get_or_init(Instant::now).elapsed().as_millis() as u64
}

/// Thread-safe handle used by the input worker.
#[derive(Clone)]
pub struct SpotlightLink {
    ping: Arc<AtomicU64>,
    shared: Arc<Shared>,
}

impl SpotlightLink {
    pub fn set(&self, on: bool) {
        if on {
            self.ping.store(now_ms(), Ordering::SeqCst);
        }
        self.shared.post(WM_APP_SPOTLIGHT, on as usize);
    }

    /// Any pointer traffic counts as proof the remote is still holding.
    pub fn keep_alive(&self) {
        self.ping.store(now_ms(), Ordering::SeqCst);
    }
}

struct Overlay {
    hwnd: HWND,
    rect: RECT,
}

pub struct Spotlight {
    pub halo: Halo,
    host: HWND,
    ping: Arc<AtomicU64>,
    overlays: Vec<Overlay>,
    active: bool,
    timer: bool,
    /// Fade state: alpha (0…1 of the dim) moves from `from` to `to`.
    alpha: f64,
    from: f64,
    to: f64,
    fade_start: Instant,
    applied_alpha: Option<u8>,
    last_cursor: Option<(i32, i32)>,
}

impl Spotlight {
    pub fn new(host: HWND, shared: Arc<Shared>) -> (Spotlight, SpotlightLink) {
        register_class();
        let ping = Arc::new(AtomicU64::new(0));
        let link = SpotlightLink { ping: ping.clone(), shared };
        let spotlight = Spotlight {
            halo: Halo::default(),
            host,
            ping,
            overlays: Vec::new(),
            active: false,
            timer: false,
            alpha: 0.0,
            from: 0.0,
            to: 0.0,
            fade_start: Instant::now(),
            applied_alpha: None,
            last_cursor: None,
        };
        (spotlight, link)
    }

    pub fn set_active(&mut self, on: bool) {
        if on {
            self.show();
        } else {
            self.hide();
        }
    }

    fn show(&mut self) {
        if self.active {
            return;
        }
        self.active = true;
        if self.overlays.is_empty() {
            self.build();
        }
        self.last_cursor = None;
        self.start_fade(1.0);
        self.update_holes();
        self.apply_alpha();
        for overlay in &self.overlays {
            unsafe {
                let _ = ShowWindow(overlay.hwnd, SW_SHOWNOACTIVATE);
                // Above full-screen slideshows.
                let _ = SetWindowPos(
                    overlay.hwnd,
                    Some(HWND_TOPMOST),
                    0,
                    0,
                    0,
                    0,
                    SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
                );
            }
        }
        if !self.timer {
            unsafe { SetTimer(Some(self.host), TIMER_ID, FRAME_MS, None) };
            self.timer = true;
        }
    }

    fn hide(&mut self) {
        if !self.active {
            return;
        }
        self.active = false;
        // The timer keeps running until the fade-out finishes.
        self.start_fade(0.0);
    }

    fn start_fade(&mut self, to: f64) {
        self.from = self.alpha;
        self.to = to;
        self.fade_start = Instant::now();
    }

    /// Called on the main window's `WM_TIMER` for [`TIMER_ID`].
    pub fn tick(&mut self) {
        if self.active && now_ms().saturating_sub(self.ping.load(Ordering::SeqCst)) > TIMEOUT_MS {
            self.hide();
        }
        let progress = (self.fade_start.elapsed().as_secs_f64() / FADE.as_secs_f64()).min(1.0);
        self.alpha = self.from + (self.to - self.from) * progress;
        if self.active {
            self.update_holes();
        }
        self.apply_alpha();
        if !self.active && progress >= 1.0 {
            for overlay in &self.overlays {
                unsafe {
                    let _ = ShowWindow(overlay.hwnd, SW_HIDE);
                }
            }
            self.stop_timer();
        }
    }

    /// Displays were added, removed or rearranged: rebuild the windows.
    pub fn displays_changed(&mut self) {
        let was_active = self.active;
        self.destroy();
        if was_active {
            self.show();
        }
    }

    pub fn destroy(&mut self) {
        self.stop_timer();
        for overlay in self.overlays.drain(..) {
            unsafe {
                let _ = DestroyWindow(overlay.hwnd);
            }
        }
        self.applied_alpha = None;
        self.active = false;
        self.alpha = 0.0;
    }

    fn stop_timer(&mut self) {
        if self.timer {
            unsafe {
                let _ = KillTimer(Some(self.host), TIMER_ID);
            }
            self.timer = false;
        }
    }

    fn build(&mut self) {
        let instance = unsafe { GetModuleHandleW(None) }.ok();
        for rect in monitor_rects() {
            let hwnd = unsafe {
                CreateWindowExW(
                    WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                    CLASS_NAME,
                    w!("Deck Spotlight"),
                    WS_POPUP,
                    rect.left,
                    rect.top,
                    rect.right - rect.left,
                    rect.bottom - rect.top,
                    None,
                    None,
                    instance.map(Into::into),
                    None,
                )
            };
            if let Ok(hwnd) = hwnd {
                unsafe {
                    let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 0, LWA_ALPHA);
                }
                self.overlays.push(Overlay { hwnd, rect });
            }
        }
        self.applied_alpha = None;
    }

    fn apply_alpha(&mut self) {
        let byte = (self.alpha * DIM_OPACITY * 255.0).round().clamp(0.0, 255.0) as u8;
        if self.applied_alpha == Some(byte) {
            return;
        }
        self.applied_alpha = Some(byte);
        for overlay in &self.overlays {
            unsafe {
                let _ = SetLayeredWindowAttributes(overlay.hwnd, COLORREF(0), byte, LWA_ALPHA);
            }
        }
    }

    /// Cuts the hole around the cursor on every display. A hole centred off
    /// a display is simply clipped, and one straddling two shows on both.
    fn update_holes(&mut self) {
        let mut p = POINT::default();
        if unsafe { GetCursorPos(&mut p) }.is_err() {
            return;
        }
        if self.last_cursor == Some((p.x, p.y)) {
            return;
        }
        self.last_cursor = Some((p.x, p.y));
        for overlay in &self.overlays {
            let r = overlay.rect;
            let (width, height) = (r.right - r.left, r.bottom - r.top);
            let radius = spotlight_radius(height);
            let (cx, cy) = (p.x - r.left, p.y - r.top);
            unsafe {
                let region = CreateRectRgn(0, 0, width, height);
                let hole = CreateEllipticRgn(cx - radius, cy - radius, cx + radius + 1, cy + radius + 1);
                CombineRgn(Some(region), Some(region), Some(hole), RGN_DIFF);
                let _ = DeleteObject(hole.into());
                // The window owns the region from here on.
                SetWindowRgn(overlay.hwnd, Some(region), true);
            }
        }
    }
}

fn register_class() {
    unsafe {
        let instance = GetModuleHandleW(None).unwrap_or_default();
        let class = WNDCLASSW {
            lpfnWndProc: Some(overlay_proc),
            hInstance: instance.into(),
            lpszClassName: CLASS_NAME,
            hbrBackground: HBRUSH(GetStockObject(BLACK_BRUSH).0),
            ..Default::default()
        };
        RegisterClassW(&class);
    }
}

unsafe extern "system" fn overlay_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if msg == WM_NCHITTEST {
        // Clicks go through to the slides.
        return LRESULT(HTTRANSPARENT as isize);
    }
    DefWindowProcW(hwnd, msg, wparam, lparam)
}

/// Every monitor's bounds, in physical virtual-desktop pixels.
fn monitor_rects() -> Vec<RECT> {
    unsafe extern "system" fn collect(_: HMONITOR, _: HDC, rect: *mut RECT, data: LPARAM) -> BOOL {
        let rects = &mut *(data.0 as *mut Vec<RECT>);
        if !rect.is_null() {
            rects.push(*rect);
        }
        BOOL(1)
    }
    let mut rects: Vec<RECT> = Vec::new();
    unsafe {
        let _ = EnumDisplayMonitors(None, None, Some(collect), LPARAM(&mut rects as *mut Vec<RECT> as isize));
    }
    rects
}

/// Independent of the spotlight setting. Like the dimmer, never activates,
/// receives clicks or draws over the system cursor.
#[derive(Default)]
pub struct Halo {
    hwnd: Option<HWND>,
    radius: i32,
}

impl Halo {
    pub fn update(&mut self, opacity: u8) {
        use windows::Win32::Graphics::Gdi::{GetSysColorBrush, COLOR_HIGHLIGHT};
        unsafe {
            if opacity == 0 {
                if let Some(hwnd) = self.hwnd {
                    let _ = ShowWindow(hwnd, SW_HIDE);
                }
                return;
            }
            let mut p = POINT::default();
            if GetCursorPos(&mut p).is_err() {
                return;
            }
            let scale = super::input::dpi_scale(p);
            let radius = ((23. - 9. * opacity as f64 / 255.) * scale).round() as i32;
            let size = 2 * radius + 1;
            let hwnd = if let Some(hwnd) = self.hwnd {
                hwnd
            } else {
                let instance = GetModuleHandleW(None).unwrap_or_default();
                let class = WNDCLASSW {
                    lpfnWndProc: Some(overlay_proc),
                    hInstance: instance.into(),
                    lpszClassName: w!("DeckPointerHalo"),
                    hbrBackground: GetSysColorBrush(COLOR_HIGHLIGHT),
                    ..Default::default()
                };
                RegisterClassW(&class);
                let Ok(hwnd) = CreateWindowExW(
                    WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                    class.lpszClassName,
                    w!("Deck Pointer"),
                    WS_POPUP,
                    0,
                    0,
                    size,
                    size,
                    None,
                    None,
                    Some(instance.into()),
                    None,
                ) else {
                    return;
                };
                self.hwnd = Some(hwnd);
                hwnd
            };
            if self.radius != radius {
                let border = (2. * scale).round() as i32;
                let ring = CreateEllipticRgn(0, 0, size, size);
                let hole = CreateEllipticRgn(border, border, size - border, size - border);
                CombineRgn(Some(ring), Some(ring), Some(hole), RGN_DIFF);
                let _ = DeleteObject(hole.into());
                if SetWindowRgn(hwnd, Some(ring), true) == 0 {
                    let _ = DeleteObject(ring.into());
                    return;
                }
                self.radius = radius;
            }
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), opacity, LWA_ALPHA);
            let _ = SetWindowPos(hwnd, Some(HWND_TOPMOST), p.x - radius, p.y - radius, size, size, SWP_NOACTIVATE);
            let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        }
    }
}

impl Drop for Halo {
    fn drop(&mut self) {
        if let Some(hwnd) = self.hwnd {
            unsafe {
                let _ = DestroyWindow(hwnd);
            }
        }
    }
}
