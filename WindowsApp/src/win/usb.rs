//! Deck USB receivers in this PC's ports, and writing firmware to them over
//! their serial port. The Windows side of `MacApp/UsbReceivers/`.

use std::fs::{File, OpenOptions};
use std::io::{Read, Write};
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use windows::core::{w, PCWSTR};
use windows::Win32::Devices::Communication::{
    EscapeCommFunction, GetCommState, SetCommState, SetCommTimeouts, CLRDTR, COMMTIMEOUTS, DCB,
};
use windows::Win32::Devices::DeviceAndDriverInstallation::{
    CM_Get_Parent, SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInfo, SetupDiGetClassDevsW,
    SetupDiGetDevicePropertyW, SetupDiOpenDevRegKey, CR_SUCCESS, DICS_FLAG_GLOBAL, DIGCF_ALLCLASSES, DIGCF_PRESENT,
    DIREG_DEV, HDEVINFO, SP_DEVINFO_DATA,
};
use windows::Win32::Devices::Properties::{
    DEVPKEY_Device_BusReportedDeviceDesc, DEVPKEY_Device_HardwareIds, DEVPKEY_Device_LocationPaths, DEVPROPTYPE,
};
use windows::Win32::Foundation::{DEVPROPKEY, HANDLE};
use windows::Win32::System::Registry::{RegCloseKey, RegGetValueW, KEY_READ, RRF_RT_REG_SZ};

use super::{lock, Shared, WM_APP_RECEIVER};
use crate::receiver::{self, Firmware, Version};

const BOOTLOADERS: [u16; 2] = [0x0044, 0x0045];

#[derive(Debug, Clone, PartialEq)]
pub struct Receiver {
    /// Where it is plugged in. Stays the same when an update restarts it.
    location: String,
    /// `Deck USB XXXX`, as in the remotes. Unknown before firmware 1.1.0.
    pub name: Option<String>,
    /// `None`: its bootloader waits for firmware.
    pub version: Option<Version>,
    serial_port: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
#[repr(usize)]
pub enum Outcome {
    Updated,
    /// Nothing was written: the receiver works as before.
    NotStarted,
    /// The receiver now waits for firmware. Trying again fixes it.
    Interrupted,
}

impl Outcome {
    pub fn from_wparam(value: usize) -> Outcome {
        match value {
            0 => Outcome::Updated,
            1 => Outcome::NotStarted,
            _ => Outcome::Interrupted,
        }
    }
}

// MARK: - Finding receivers

/// One entry of Windows' device list: a USB device, or one interface of it.
struct Node {
    instance: u32,
    parent: u32,
    hardware_id: String,
    description: String,
    location: String,
    serial_port: Option<String>,
}

pub fn connected() -> Vec<Receiver> {
    let nodes = nodes();
    nodes
        .iter()
        .filter(|node| !node.hardware_id.to_ascii_uppercase().contains("&MI_"))
        .filter_map(|device| {
            let (product, version) = receiver::parse_hardware_id(&device.hardware_id)?;
            let version = if device.description == "Deck USB Receiver" {
                Some(version)
            } else if BOOTLOADERS.contains(&product) {
                None
            } else {
                return None; // Someone's XIAO with another program
            };
            let interfaces = || nodes.iter().filter(|node| node.parent == device.instance);
            Some(Receiver {
                location: device.location.clone(),
                name: interfaces().map(|node| node.description.clone()).find(|name| name.starts_with("Deck USB ")),
                version,
                serial_port: device.serial_port.clone().or_else(|| interfaces().find_map(|node| node.serial_port.clone())),
            })
        })
        .collect()
}

fn nodes() -> Vec<Node> {
    let mut nodes = Vec::new();
    unsafe {
        let Ok(list) = SetupDiGetClassDevsW(None, w!("USB"), None, DIGCF_ALLCLASSES | DIGCF_PRESENT) else { return nodes };
        for index in 0.. {
            let mut device = SP_DEVINFO_DATA { cbSize: size_of::<SP_DEVINFO_DATA>() as u32, ..Default::default() };
            if SetupDiEnumDeviceInfo(list, index, &mut device).is_err() {
                break;
            }
            let hardware_id = property(list, &device, &DEVPKEY_Device_HardwareIds);
            if !hardware_id.to_ascii_uppercase().starts_with("USB\\VID_2886&") {
                continue;
            }
            let mut parent = 0;
            if CM_Get_Parent(&mut parent, device.DevInst, 0) != CR_SUCCESS {
                parent = 0;
            }
            nodes.push(Node {
                instance: device.DevInst,
                parent,
                hardware_id,
                description: property(list, &device, &DEVPKEY_Device_BusReportedDeviceDesc),
                location: property(list, &device, &DEVPKEY_Device_LocationPaths),
                serial_port: serial_port(list, &device),
            });
        }
        let _ = SetupDiDestroyDeviceInfoList(list);
    }
    nodes
}

/// A text property, or the first of a list. Empty if there is none.
unsafe fn property(list: HDEVINFO, device: &SP_DEVINFO_DATA, key: &DEVPROPKEY) -> String {
    let mut kind = DEVPROPTYPE::default();
    let mut buffer = [0u8; 2048];
    if SetupDiGetDevicePropertyW(list, device, key, &mut kind, Some(&mut buffer), None, 0).is_err() {
        return String::new();
    }
    let text: Vec<u16> = buffer.as_chunks::<2>().0.iter().map(|pair| u16::from_le_bytes(*pair)).collect();
    until_nul(&text)
}

unsafe fn serial_port(list: HDEVINFO, device: &SP_DEVINFO_DATA) -> Option<String> {
    let key = SetupDiOpenDevRegKey(list, device, DICS_FLAG_GLOBAL.0, 0, DIREG_DEV, KEY_READ.0).ok()?;
    let mut buffer = [0u16; 64];
    let mut size = size_of_val(&buffer) as u32;
    let result = RegGetValueW(
        key,
        PCWSTR::null(),
        w!("PortName"),
        RRF_RT_REG_SZ,
        None,
        Some(buffer.as_mut_ptr().cast()),
        Some(&mut size),
    );
    let _ = RegCloseKey(key);
    result.is_ok().then(|| until_nul(&buffer)).filter(|name| name.starts_with("COM"))
}

fn until_nul(text: &[u16]) -> String {
    String::from_utf16_lossy(text.split(|&unit| unit == 0).next().unwrap_or_default())
}

// MARK: - Updating

/// Updates `receiver` on its own thread. `Shared::receiver_update` holds the
/// progress; `WM_APP_RECEIVER` reports the outcome.
pub fn update(shared: Arc<Shared>, receiver: Receiver) {
    let Some(firmware) = Firmware::bundled() else { return };
    {
        let mut progress = lock(&shared.receiver_update);
        if progress.is_some() {
            return;
        }
        *progress = Some(0);
    }
    thread::spawn(move || {
        let outcome = install(&receiver, &firmware, |percent| *lock(&shared.receiver_update) = Some(percent));
        *lock(&shared.receiver_update) = None;
        shared.post(WM_APP_RECEIVER, outcome as usize);
    });
}

fn install(receiver: &Receiver, firmware: &Firmware, on_progress: impl Fn(u8)) -> Outcome {
    if receiver.version.is_some() {
        // Opening the port at 1200 baud and closing it restarts the board into its bootloader
        let Some(port) = receiver.serial_port.as_deref().and_then(|name| SerialPort::open(name, 1200)) else {
            return Outcome::NotStarted;
        };
        thread::sleep(Duration::from_millis(100));
        port.hang_up();
    }
    // Windows may install the bootloader's driver first
    let bootloader = wait(30, &receiver.location, |found| found.version.is_none() && found.serial_port.is_some());
    let Some(name) = bootloader.and_then(|found| found.serial_port) else { return Outcome::NotStarted };
    thread::sleep(Duration::from_millis(500)); // The port exists a little before it can be used
    let Some(mut port) = SerialPort::open(&name, 115_200) else { return Outcome::Interrupted };
    if send(&mut port, firmware.image, on_progress).is_none() {
        return Outcome::Interrupted;
    }
    drop(port);
    match wait(30, &receiver.location, |found| found.version == Some(firmware.version)) {
        Some(_) => Outcome::Updated,
        None => Outcome::Interrupted,
    }
}

fn send(port: &mut SerialPort, image: &[u8], on_progress: impl Fn(u8)) -> Option<()> {
    const PAGE: usize = 4096;
    const WRITE_PAGE: Duration = Duration::from_micros(102_400);
    let mut sequence = 0;
    let mut exchange = |payload: Vec<u8>| {
        sequence = (sequence + 1) % 8;
        let frame = receiver::frame(&payload, sequence);
        (0..3).any(|_| port.write(&frame) && port.acknowledges(sequence)).then_some(())
    };

    // The bootloader doesn't answer while it erases and writes flash, so give
    // it the longest time the chip takes (see adafruit-nrfutil)
    exchange(receiver::start(image.len()))?;
    thread::sleep(Duration::from_millis(500).max(Duration::from_micros(89_700) * (image.len() / PAGE + 1) as u32));
    exchange(receiver::initialize(image))?;
    for (index, chunk) in image.chunks(receiver::DATA_SIZE).enumerate() {
        exchange(receiver::data(chunk))?;
        if index % 8 == 0 {
            thread::sleep(WRITE_PAGE);
        }
        on_progress((index * receiver::DATA_SIZE * 100 / image.len()) as u8);
    }
    thread::sleep(WRITE_PAGE);
    exchange(receiver::stop())
}

fn wait(seconds: u64, location: &str, ready: impl Fn(&Receiver) -> bool) -> Option<Receiver> {
    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(seconds) {
        if let Some(found) = connected().into_iter().find(|found| found.location == location && ready(found)) {
            return Some(found);
        }
        thread::sleep(Duration::from_millis(100));
    }
    None
}

struct SerialPort(File);

impl SerialPort {
    fn open(name: &str, baud: u32) -> Option<SerialPort> {
        let file = OpenOptions::new().read(true).write(true).share_mode(0).open(format!("\\\\.\\{name}")).ok()?;
        let port = SerialPort(file);
        let mut settings = DCB { DCBlength: size_of::<DCB>() as u32, ..Default::default() };
        // A read returns what has arrived, or nothing after 50 ms
        let timeouts = COMMTIMEOUTS {
            ReadIntervalTimeout: u32::MAX,
            ReadTotalTimeoutMultiplier: u32::MAX,
            ReadTotalTimeoutConstant: 50,
            WriteTotalTimeoutMultiplier: 0,
            WriteTotalTimeoutConstant: 2000,
        };
        unsafe {
            GetCommState(port.handle(), &mut settings).ok()?;
            settings.BaudRate = baud;
            settings.ByteSize = 8;
            settings.Parity = Default::default();
            settings.StopBits = Default::default();
            settings._bitfield = 1 | 1 << 4 | 1 << 12; // Binary, DTR and RTS on, no flow control
            SetCommState(port.handle(), &settings).ok()?;
            SetCommTimeouts(port.handle(), &timeouts).ok()?;
        }
        Some(port)
    }

    fn handle(&self) -> HANDLE {
        HANDLE(self.0.as_raw_handle())
    }

    fn hang_up(self) {
        unsafe {
            let _ = EscapeCommFunction(self.handle(), CLRDTR);
        }
    }

    fn write(&mut self, bytes: &[u8]) -> bool {
        self.0.write_all(bytes).is_ok()
    }

    fn acknowledges(&mut self, sequence: u8) -> bool {
        let start = Instant::now();
        let mut received = Vec::new();
        let mut buffer = [0u8; 64];
        while start.elapsed() < Duration::from_secs(1) {
            match self.0.read(&mut buffer) {
                Ok(count) => received.extend(&buffer[..count]),
                Err(_) => return false,
            }
            if let Some(next) = receiver::acknowledged(&received) {
                return next == (sequence + 1) % 8;
            }
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// No receiver on the build machine, but the device list must be readable.
    #[test]
    fn lists_receivers() {
        assert_eq!(connected(), []);
        assert!(SerialPort::open("COM250", 1200).is_none());
    }
}
