//! UI Automation providers may block. Keep COM objects on one MTA thread,
//! and pass only a snapshot of screen rectangles to the input worker.
use crate::motion::Rect;
use std::sync::mpsc::{channel, sync_channel, Receiver, SyncSender};
use std::time::{Duration, Instant};
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::System::Com::{
    CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED,
};
use windows::Win32::UI::Accessibility::*;
use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowRect};

struct Snapshot {
    window: usize,
    started: Instant,
    rects: Vec<Rect>,
}

pub struct Targets {
    request: SyncSender<usize>,
    results: Receiver<Snapshot>,
    requested: Option<Instant>,
    current: Option<Snapshot>,
    since: Instant,
    window: usize,
}

impl Targets {
    pub fn new() -> Self {
        let (request, rx) = sync_channel(1);
        let (tx, results) = channel();
        let _ = std::thread::Builder::new().name("deck-accessibility".into()).spawn(move || unsafe {
            if CoInitializeEx(None, COINIT_MULTITHREADED).is_err() {
                return;
            }
            if let Ok(ui) = CoCreateInstance::<_, IUIAutomation2>(&CUIAutomation8, None, CLSCTX_INPROC_SERVER) {
                let _ = ui.SetConnectionTimeout(400);
                let _ = ui.SetTransactionTimeout(400);
                for window in rx {
                    let started = Instant::now();
                    if GetForegroundWindow().0 as usize != window {
                        continue;
                    }
                    let rects = scan(&ui, HWND(window as *mut _)).unwrap_or_default();
                    if tx.send(Snapshot { window, started, rects }).is_err() {
                        break;
                    }
                }
            }
            CoUninitialize();
        });
        Self { request, results, requested: None, current: None, since: Instant::now(), window: 0 }
    }

    pub fn invalidate(&mut self) {
        self.current = None;
        self.requested = None;
        self.since = Instant::now();
    }

    pub fn refresh(&mut self) {
        let window = unsafe { GetForegroundWindow() }.0 as usize;
        if self.window != window {
            self.invalidate();
            self.window = window;
        }
        if window != 0
            && self.requested.is_none_or(|t| t.elapsed() >= Duration::from_millis(400))
            && self.request.try_send(window).is_ok()
        {
            self.requested = Some(Instant::now());
        }
        while let Ok(snapshot) = self.results.try_recv() {
            if snapshot.window == window && snapshot.started >= self.since {
                self.current = Some(snapshot);
            }
        }
    }

    pub fn rects(&self) -> &[Rect] {
        self.current
            .as_ref()
            .filter(|s| s.started.elapsed() < Duration::from_secs(2))
            .map_or(&[], |s| s.rects.as_slice())
    }

    pub fn foreground_changed(&self) -> bool {
        self.window != unsafe { GetForegroundWindow() }.0 as usize
    }
}

unsafe fn scan(ui: &IUIAutomation2, window: HWND) -> windows::core::Result<Vec<Rect>> {
    let mut bounds = RECT::default();
    GetWindowRect(window, &mut bounds)?;
    let root = ui.ElementFromHandle(window)?;
    let cache = ui.CreateCacheRequest()?;
    cache.SetAutomationElementMode(AutomationElementMode_None)?;
    for id in
        [UIA_ControlTypePropertyId, UIA_IsEnabledPropertyId, UIA_IsOffscreenPropertyId, UIA_BoundingRectanglePropertyId]
    {
        cache.AddProperty(id)?;
    }
    let elements = root.FindAllBuildCache(TreeScope_Descendants, &ui.ControlViewCondition()?, &cache)?;
    let mut rects = Vec::new();
    for i in 0..elements.Length()?.min(4000) {
        let Ok(e) = elements.GetElement(i) else { continue };
        const TYPES: &[UIA_CONTROLTYPE_ID] = &[
            UIA_ButtonControlTypeId,
            UIA_SplitButtonControlTypeId,
            UIA_CheckBoxControlTypeId,
            UIA_RadioButtonControlTypeId,
            UIA_ComboBoxControlTypeId,
            UIA_HyperlinkControlTypeId,
            UIA_MenuItemControlTypeId,
            UIA_EditControlTypeId,
            UIA_TabItemControlTypeId,
        ];
        if !e.CachedControlType().is_ok_and(|t| TYPES.contains(&t))
            || !e.CachedIsEnabled().is_ok_and(|b| b.as_bool())
            || !e.CachedIsOffscreen().is_ok_and(|b| !b.as_bool())
        {
            continue;
        }
        if let Ok(r) = e.CachedBoundingRectangle() {
            rects.push(Rect {
                left: r.left.max(bounds.left),
                top: r.top.max(bounds.top),
                right: r.right.min(bounds.right),
                bottom: r.bottom.min(bounds.bottom),
            });
        }
    }
    Ok(rects)
}
