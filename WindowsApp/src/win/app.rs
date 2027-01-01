//! Tray app: hidden main window, notification-area icon and menu, message
//! loop. The Windows side of `MenuBarView.swift` / `MenuBarViewModel.swift`.

use std::cell::RefCell;
use std::sync::Arc;

use windows::core::{w, HSTRING, PCWSTR};
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::Shell::{
    ShellExecuteW, Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
};
use windows::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreatePopupMenu, CreateWindowExW, DefWindowProcW, DestroyMenu, DestroyWindow, DispatchMessageW,
    GetCursorPos, GetMessageW, GetSystemMetrics, LoadIconW, LoadImageW, MessageBoxW, PostMessageW, PostQuitMessage,
    RegisterClassW, RegisterWindowMessageW, SetForegroundWindow, TrackPopupMenu, TranslateMessage, HICON, HMENU,
    IDI_APPLICATION, IMAGE_ICON, LR_DEFAULTCOLOR, MB_ICONINFORMATION, MB_OK, MENU_ITEM_FLAGS, MF_CHECKED, MF_GRAYED,
    MF_SEPARATOR, MF_STRING, MSG, SM_CXSMICON, SM_CYSMICON, SW_SHOWNORMAL, TPM_BOTTOMALIGN, TPM_NONOTIFY,
    TPM_RETURNCMD, TPM_RIGHTBUTTON, WINDOW_EX_STYLE, WM_COMMAND, WM_CONTEXTMENU, WM_DESTROY, WM_DISPLAYCHANGE,
    WM_LBUTTONUP, WM_NULL, WM_RBUTTONUP, WM_TIMER, WNDCLASSW, WS_OVERLAPPED,
};

use super::ble::Ble;
use super::input::{self, Job};
use super::spotlight::{self, Spotlight};
use super::updater::{self, Update};
use super::usb::{self, Receiver};
use super::{autostart, copy_wide, lock, system, wide, BleStatus, Shared, WM_APP_RECEIVER, WM_APP_SPOTLIGHT, WM_APP_STATE, WM_APP_TRAY};
use crate::i18n::{self, tr, trf};
use crate::receiver::Firmware;

const VERSION: &str = env!("CARGO_PKG_VERSION");
const CLASS_NAME: PCWSTR = w!("DeckReceiverWindow");
const TRAY_ID: u32 = 1;
/// Resource id of the app icon (see build.rs).
const ICON_RESOURCE: u16 = 1;

const ID_TOGGLE: usize = 100;
const ID_LOGIN: usize = 101;
const ID_ABOUT: usize = 102;
const ID_QUIT: usize = 103;
const ID_BLUETOOTH_SETTINGS: usize = 104;
const ID_UPDATE: usize = 105;
const ID_INFO: usize = 200;
/// Updates `App::receivers[id - ID_RECEIVER]`.
const ID_RECEIVER: usize = 300;

struct App {
    shared: Arc<Shared>,
    hwnd: HWND,
    icon: HICON,
    spotlight: Spotlight,
    ble: Option<Ble>,
    input: std::sync::mpsc::Sender<Job>,
    input_thread: Option<std::thread::JoinHandle<()>>,
    listening: bool,
    taskbar_created: u32,
    /// As listed in the menu that was last shown.
    receivers: Vec<Receiver>,
}

thread_local! {
    static APP: RefCell<Option<App>> = const { RefCell::new(None) };
}

/// Runs `f` on the app state. Returns `None` if the state is missing or
/// already borrowed (a modal loop re-entering the window procedure), so a
/// re-entrant message is dropped instead of panicking.
fn with_app<R>(f: impl FnOnce(&mut App) -> R) -> Option<R> {
    APP.with(|cell| cell.try_borrow_mut().ok().and_then(|mut app| app.as_mut().map(f)))
}

pub fn run() {
    system::enable_dpi_awareness();
    i18n::set_language(system::ui_language());
    let restarted = std::env::args().any(|arg| arg == updater::RESTARTED);
    let instance_lock = if restarted { system::single_instance_after_restart() } else { system::single_instance() };
    let Some(_instance_lock) = instance_lock else {
        message_box(tr("Deck is already running. Look for its icon in the notification area of the taskbar."));
        return;
    };
    autostart::refresh();

    let shared = Shared::new(system::display_name());
    let Some(hwnd) = create_main_window() else {
        message_box(tr("Deck couldn't start (no main window)."));
        return;
    };
    shared.set_hwnd(hwnd);

    let (spotlight, link) = Spotlight::new(hwnd, shared.clone());
    let (input_tx, input_rx) = std::sync::mpsc::channel();
    let ble = Ble::spawn(shared.clone(), input_tx.clone());
    let input_thread = input::spawn(shared.clone(), link, input_rx, ble.feedback());

    let app = App {
        shared,
        hwnd,
        icon: load_icon(),
        spotlight,
        ble: Some(ble),
        input: input_tx,
        input_thread: Some(input_thread),
        listening: true,
        taskbar_created: unsafe { RegisterWindowMessageW(w!("TaskbarCreated")) },
        receivers: Vec::new(),
    };
    APP.with(|cell| *cell.borrow_mut() = Some(app));
    with_app(|app| {
        app.add_tray_icon();
        updater::spawn(app.shared.clone());
    });

    unsafe {
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }

    // Shut down: withdraw the Bluetooth service, then stop the input thread
    // (which gives the IME back).
    if let Some(mut app) = APP.with(|cell| cell.borrow_mut().take()) {
        if let Some(ble) = app.ble.take() {
            ble.shutdown();
        }
        let _ = app.input.send(Job::Quit);
        if let Some(thread) = app.input_thread.take() {
            let _ = thread.join();
        }
        app.spotlight.destroy();
    }
}

fn create_main_window() -> Option<HWND> {
    unsafe {
        let instance = GetModuleHandleW(None).ok()?;
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance.into(),
            lpszClassName: CLASS_NAME,
            ..Default::default()
        };
        RegisterClassW(&class);
        // A real (never shown) top-level window, not a message-only one:
        // only top-level windows get WM_DISPLAYCHANGE and TaskbarCreated.
        CreateWindowExW(
            WINDOW_EX_STYLE(0),
            CLASS_NAME,
            w!("Deck"),
            WS_OVERLAPPED,
            0,
            0,
            0,
            0,
            None,
            None,
            Some(instance.into()),
            None,
        )
        .ok()
    }
}

fn load_icon() -> HICON {
    unsafe {
        let instance = GetModuleHandleW(None).ok();
        let (cx, cy) = (GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON));
        if let Ok(handle) = LoadImageW(
            instance.map(Into::into),
            PCWSTR(ICON_RESOURCE as usize as *const u16),
            IMAGE_ICON,
            cx,
            cy,
            LR_DEFAULTCOLOR,
        ) {
            return HICON(handle.0);
        }
        LoadIconW(None, IDI_APPLICATION).unwrap_or_default()
    }
}

fn message_box(text: &str) {
    let text = wide(text);
    unsafe {
        MessageBoxW(None, PCWSTR(text.as_ptr()), w!("Deck"), MB_OK | MB_ICONINFORMATION);
    }
}

unsafe extern "system" fn window_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_APP_TRAY => {
            let event = (lparam.0 & 0xFFFF) as u32;
            if event == WM_RBUTTONUP || event == WM_LBUTTONUP || event == WM_CONTEXTMENU {
                show_menu(hwnd);
            }
            LRESULT(0)
        }
        WM_APP_STATE => {
            with_app(|app| app.update_tooltip());
            LRESULT(0)
        }
        super::WM_APP_HALO => {
            with_app(|app| app.spotlight.halo.update(wparam.0 as u8));
            LRESULT(0)
        }
        WM_APP_RECEIVER => {
            message_box(match usb::Outcome::from_wparam(wparam.0) {
                usb::Outcome::Updated => tr("The Deck USB receiver is up to date."),
                usb::Outcome::NotStarted => tr(
                    "The update didn't start, and the receiver works as before. Unplug it, plug it in and try again.",
                ),
                usb::Outcome::Interrupted => tr(
                    "The update didn't finish. Try again. If that doesn't help, unplug the receiver and plug it in first.",
                ),
            });
            LRESULT(0)
        }
        WM_APP_SPOTLIGHT => {
            with_app(|app| app.spotlight.set_active(wparam.0 != 0));
            LRESULT(0)
        }
        WM_TIMER if wparam.0 == spotlight::TIMER_ID => {
            with_app(|app| app.spotlight.tick());
            LRESULT(0)
        }
        WM_DISPLAYCHANGE => {
            with_app(|app| app.spotlight.displays_changed());
            DefWindowProcW(hwnd, msg, wparam, lparam)
        }
        WM_COMMAND => {
            handle_command(wparam.0 & 0xFFFF);
            LRESULT(0)
        }
        WM_DESTROY => {
            with_app(|app| app.remove_tray_icon());
            PostQuitMessage(0);
            LRESULT(0)
        }
        _ => {
            // Explorer restarted: the tray icon has to be added again.
            if with_app(|app| msg != 0 && msg == app.taskbar_created) == Some(true) {
                with_app(|app| app.add_tray_icon());
                return LRESULT(0);
            }
            DefWindowProcW(hwnd, msg, wparam, lparam)
        }
    }
}

/// Builds the menu from current state, shows it, and runs the chosen item.
/// No app borrow is held while the menu's modal loop runs.
fn show_menu(hwnd: HWND) {
    let Some(menu) = with_app(|app| app.build_menu()).flatten() else { return };
    let command = unsafe {
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        // Required for the menu to close when the user clicks elsewhere.
        let _ = SetForegroundWindow(hwnd);
        let chosen = TrackPopupMenu(
            menu,
            TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN,
            p.x,
            p.y,
            None,
            hwnd,
            None,
        );
        let _ = PostMessageW(Some(hwnd), WM_NULL, WPARAM(0), LPARAM(0));
        let _ = DestroyMenu(menu);
        chosen.0 as usize
    };
    if command != 0 {
        handle_command(command);
    }
}

fn handle_command(command: usize) {
    match command {
        ID_TOGGLE => {
            with_app(|app| {
                app.listening = !app.listening;
                if let Some(ble) = &app.ble {
                    ble.set_listening(app.listening);
                }
                if app.listening {
                    app.shared.set_status(BleStatus::Starting);
                }
            });
        }
        ID_LOGIN => {
            let enable = !autostart::is_enabled();
            if let Err(error) = autostart::set_enabled(enable) {
                message_box(match error {
                    autostart::AutostartError::DisabledInSettings => {
                        tr("Launch at Login is turned off for Deck in Windows Settings. Turn it on in Settings → Apps → Startup.")
                    }
                    autostart::AutostartError::ManagedByPolicy => {
                        tr("Launch at Login for Deck is managed by your organization.")
                    }
                    autostart::AutostartError::Other => tr("Deck couldn't change Launch at Login."),
                });
            }
        }
        ID_BLUETOOTH_SETTINGS => unsafe {
            ShellExecuteW(None, w!("open"), w!("ms-settings:bluetooth"), None, None, SW_SHOWNORMAL);
        },
        ID_ABOUT => {
            let name = with_app(|app| app.shared.display_name.clone()).unwrap_or_default();
            message_box(&trf(
                "Deck for Windows {0}\n\nReceiver for the Deck presentation remote, over Bluetooth LE.\nPhones see this PC as “{1}”.\n\nhttps://github.com/douinc/deck\n© DOU Inc.",
                &[VERSION, &name],
            ));
        }
        ID_UPDATE => match with_app(|app| lock(&app.shared.update).clone()).flatten() {
            Some(Update::Ready(_)) if updater::start_new_version() => quit(),
            Some(_) => unsafe {
                ShellExecuteW(None, w!("open"), &HSTRING::from(updater::RELEASE_PAGE), None, None, SW_SHOWNORMAL);
            },
            None => {}
        },
        ID_QUIT => quit(),
        id if id >= ID_RECEIVER => {
            with_app(|app| {
                if let Some(receiver) = app.receivers.get(id - ID_RECEIVER) {
                    usb::update(app.shared.clone(), receiver.clone());
                }
            });
        }
        _ => {}
    }
}

fn quit() {
    if let Some(hwnd) = with_app(|app| app.hwnd) {
        unsafe {
            let _ = DestroyWindow(hwnd);
        }
    }
}

impl App {
    fn status_line(&self) -> String {
        let status = lock(&self.shared.status).clone();
        let devices = lock(&self.shared.devices).clone();
        if !self.listening {
            return tr("Deck is paused").into();
        }
        if status == BleStatus::Advertising && !devices.is_empty() {
            return trf("Connected to {0}", &[&devices.join(", ")]);
        }
        status.summary()
    }

    fn build_menu(&mut self) -> Option<HMENU> {
        let status = lock(&self.shared.status).clone();
        let devices = lock(&self.shared.devices).clone();
        let last = *lock(&self.shared.last_command);
        self.receivers = usb::connected();
        let name = &self.shared.display_name;

        let mut items: Vec<(MENU_ITEM_FLAGS, usize, String)> = Vec::new();
        let info = |text: String| (MF_STRING | MF_GRAYED, ID_INFO, text);

        // 1. Problems first, each with a fix where there is one.
        match &status {
            BleStatus::RadioOff => {
                items.push(info(tr("Bluetooth is off").into()));
                items.push((MF_STRING, ID_BLUETOOTH_SETTINGS, tr("Turn On Bluetooth…").into()));
                items.push((MF_SEPARATOR, 0, String::new()));
            }
            BleStatus::NoAdapter | BleStatus::PeripheralUnsupported | BleStatus::Error(_) if self.listening => {
                items.push(info(status.summary()));
                if status == BleStatus::PeripheralUnsupported {
                    items.push(info(tr("A Bluetooth adapter with LE peripheral support is needed").into()));
                }
                items.push((MF_SEPARATOR, 0, String::new()));
            }
            _ => {}
        }

        // 2. Where things stand, in plain words.
        if !self.listening {
            items.push(info(tr("Deck is paused").into()));
            items.push(info(tr("Your phone can't connect while paused").into()));
        } else if !devices.is_empty() {
            for device in &devices {
                items.push(info(trf("Connected to {0}", &[device])));
            }
            items.push(info(match last {
                Some(command) => trf("Last: {0}", &[command]),
                None => tr("Tap Next on your phone to change slides").into(),
            }));
        } else if status == BleStatus::Advertising {
            items.push(info(tr("Waiting for your phone…").into()));
            items.push(info(trf("Open Deck on your phone and tap “{0}”", &[name])));
        } else if status == BleStatus::Starting {
            items.push(info(status.summary()));
        }
        items.push((MF_SEPARATOR, 0, String::new()));

        items.push((MF_STRING, ID_TOGGLE, if self.listening { tr("Stop Listening") } else { tr("Start Listening") }.into()));
        let login = if autostart::is_enabled() { MF_STRING | MF_CHECKED } else { MF_STRING };
        items.push((login, ID_LOGIN, tr("Launch at Login").into()));
        items.push((MF_SEPARATOR, 0, String::new()));
        if let Some(percent) = *lock(&self.shared.receiver_update) {
            items.push(info(trf("Updating Deck USB… {0}%. Keep it plugged in.", &[&percent.to_string()])));
            items.push((MF_SEPARATOR, 0, String::new()));
        } else if let Some(firmware) = Firmware::bundled().filter(|_| !self.receivers.is_empty()) {
            for (index, receiver) in self.receivers.iter().enumerate() {
                let name = receiver.name.as_deref().unwrap_or("Deck USB");
                items.push(info(match receiver.version {
                    Some(version) => trf("{0}: firmware {1}", &[name, &version.to_string()]),
                    None => trf("{0}: waiting for firmware", &[name]),
                }));
                if receiver.version.is_none_or(|version| version < firmware.version) {
                    let text = trf("Update {0} to {1}", &[name, &firmware.version.to_string()]);
                    items.push((MF_STRING, ID_RECEIVER + index, text));
                }
            }
            items.push((MF_SEPARATOR, 0, String::new()));
        }
        match &*lock(&self.shared.update) {
            Some(Update::Ready(version)) => {
                items.push((MF_STRING, ID_UPDATE, trf("Restart to Update (v{0})", &[version])));
            }
            Some(Update::Available(version)) => {
                items.push((MF_STRING, ID_UPDATE, trf("Update Available (v{0})", &[version])));
            }
            None => {}
        }
        items.push((MF_STRING, ID_ABOUT, trf("About Deck {0}…", &[VERSION])));
        items.push((MF_STRING, ID_QUIT, tr("Quit Deck").into()));

        unsafe {
            let menu = CreatePopupMenu().ok()?;
            for (flags, id, text) in items {
                let text = wide(&text.replace('&', "&&"));
                let label = if flags == MF_SEPARATOR { PCWSTR::null() } else { PCWSTR(text.as_ptr()) };
                let _ = AppendMenuW(menu, flags, id, label);
            }
            Some(menu)
        }
    }

    fn tray_data(&self) -> NOTIFYICONDATAW {
        let mut data = NOTIFYICONDATAW {
            cbSize: std::mem::size_of::<NOTIFYICONDATAW>() as u32,
            hWnd: self.hwnd,
            uID: TRAY_ID,
            uFlags: NIF_ICON | NIF_MESSAGE | NIF_TIP,
            uCallbackMessage: WM_APP_TRAY,
            hIcon: self.icon,
            ..Default::default()
        };
        copy_wide(&mut data.szTip, &format!("Deck: {}", self.status_line()));
        data
    }

    fn add_tray_icon(&self) {
        unsafe {
            let _ = Shell_NotifyIconW(NIM_ADD, &self.tray_data());
        }
    }

    fn update_tooltip(&self) {
        unsafe {
            let _ = Shell_NotifyIconW(NIM_MODIFY, &self.tray_data());
        }
    }

    fn remove_tray_icon(&self) {
        unsafe {
            let _ = Shell_NotifyIconW(NIM_DELETE, &self.tray_data());
        }
    }
}
