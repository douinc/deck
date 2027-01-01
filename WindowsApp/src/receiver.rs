//! Firmware of the Deck USB receiver and the packets that install it. The
//! Windows side of `MacApp/UsbReceivers/ReceiverFirmware.swift`;
//! `win/usb.rs` finds the receivers and sends the packets.

use std::fmt;

/// Built by `just firmware`.
static BUNDLED: &[u8] = include_bytes!("../../UsbReceiver/firmware/deck-usb.bin");

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct Version {
    major: u8,
    minor: u8,
    patch: u8,
}

impl Version {
    /// From the USB device version: 0x0110 is 1.1.0.
    pub fn from_usb(bcd: u16) -> Version {
        let digit = |shift: u16| (bcd >> shift & 0xF) as u8;
        Version { major: digit(12) * 10 + digit(8), minor: digit(4), patch: digit(0) }
    }

    fn parse(text: &str) -> Option<Version> {
        let mut parts = text.split('.').map(|part| part.parse().ok());
        let version = Version { major: parts.next()??, minor: parts.next()??, patch: parts.next()?? };
        parts.next().is_none().then_some(version)
    }
}

impl fmt::Display for Version {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "{}.{}.{}", self.major, self.minor, self.patch)
    }
}

pub struct Firmware {
    pub image: &'static [u8],
    pub version: Version,
}

impl Firmware {
    pub fn bundled() -> Option<Firmware> {
        // `kVersionText` in UsbReceiver.ino
        const MARKER: &[u8] = b"DECK-USB-FIRMWARE ";
        let start = BUNDLED.windows(MARKER.len()).position(|part| part == MARKER)? + MARKER.len();
        let length = BUNDLED[start..].iter().position(|&byte| byte == 0)?;
        let version = Version::parse(std::str::from_utf8(&BUNDLED[start..start + length]).ok()?)?;
        Some(Firmware { image: BUNDLED, version })
    }
}

/// The product and version in a USB hardware id such as `USB\VID_2886&PID_8045&REV_0110`.
pub fn parse_hardware_id(id: &str) -> Option<(u16, Version)> {
    let id = id.to_ascii_uppercase();
    let rest = id.strip_prefix("USB\\VID_2886&PID_")?;
    let product = u16::from_str_radix(rest.get(..4)?, 16).ok()?;
    let revision = u16::from_str_radix(rest.get(4..)?.strip_prefix("&REV_")?.get(..4)?, 16).ok()?;
    Some((product, Version::from_usb(revision)))
}

pub const DATA_SIZE: usize = 512;

/// Payloads of the bootloader's protocol: Nordic's serial DFU.
pub fn start(image_size: usize) -> Vec<u8> {
    words(&[3, 4, 0, 0, image_size as u32]) // 4: an application
}

/// What the image is for: any revision of nRF52840 with SoftDevice S140 7.3.0.
pub fn initialize(image: &[u8]) -> Vec<u8> {
    let mut payload = words(&[1]);
    payload.extend([0x52, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 1, 0, 0x23, 0x01]);
    payload.extend(crc16(image).to_le_bytes());
    payload.extend([0, 0]);
    payload
}

pub fn data(chunk: &[u8]) -> Vec<u8> {
    let mut payload = words(&[4]);
    payload.extend(chunk);
    payload
}

pub fn stop() -> Vec<u8> {
    words(&[5])
}

/// An HCI packet in SLIP framing. `sequence` counts 1…7, 0, 1… over an update.
pub fn frame(payload: &[u8], sequence: u8) -> Vec<u8> {
    let length = payload.len();
    let mut packet =
        vec![sequence | ((sequence + 1) % 8) << 3 | 0xC0, 14 | ((length & 0xF) as u8) << 4, (length >> 4) as u8];
    packet.push(packet.iter().fold(0u8, |sum, &byte| sum.wrapping_sub(byte)));
    packet.extend(payload);
    packet.extend(crc16(&packet).to_le_bytes());

    let mut framed = vec![0xC0];
    for byte in packet {
        match byte {
            0xC0 => framed.extend([0xDB, 0xDC]),
            0xDB => framed.extend([0xDB, 0xDD]),
            _ => framed.push(byte),
        }
    }
    framed.push(0xC0);
    framed
}

/// The sequence number the bootloader expects next, once `received` holds a
/// whole acknowledgement.
pub fn acknowledged(received: &[u8]) -> Option<u8> {
    let start = received.iter().position(|&byte| byte == 0xC0)?;
    let first = start + received[start..].iter().position(|&byte| byte != 0xC0)?;
    let body = &received[first..];
    body.iter().position(|&byte| byte == 0xC0)?;
    let header = match body {
        [0xDB, 0xDC, ..] => 0xC0,
        [0xDB, ..] => 0xDB,
        _ => body[0],
    };
    Some(header >> 3 & 7)
}

fn crc16(bytes: &[u8]) -> u16 {
    bytes.iter().fold(0xFFFF, |crc: u16, &byte| {
        let mut crc = crc.rotate_left(8) ^ u16::from(byte);
        crc ^= (crc & 0xFF) >> 4;
        crc ^= crc << 12;
        crc ^ (crc & 0xFF) << 5
    })
}

fn words(values: &[u32]) -> Vec<u8> {
    values.iter().flat_map(|value| value.to_le_bytes()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|byte| format!("{byte:02x}")).collect()
    }

    /// Made with `adafruit-nrfutil` for this 40-byte image, which has both bytes SLIP escapes.
    #[test]
    fn packets_match_nrfutil() {
        let image: Vec<u8> = (0xB8..0xE0).collect();
        assert_eq!(hex(&frame(&start(image.len()), 1)), "c0d14e01e00300000004000000000000000000000028000000e61dc0");
        assert_eq!(hex(&frame(&initialize(&image), 2)), "c0da4e01d7010000005200ffffffffffff010023015a44000063d6c0");
        assert_eq!(hex(&frame(&data(&image), 3)), "c0e3ce024d04000000b8b9babbbcbdbebfdbdcc1c2c3c4c5c6c7c8c9cacbcccdcecfd0d1d2d3d4d5d6d7d8d9dadbdddcdddedf258ac0");
        assert_eq!(hex(&frame(&stop(), 4)), "c0ec4e00c605000000acfdc0");
    }

    #[test]
    fn reads_acknowledgements() {
        assert_eq!(acknowledged(&[]), None);
        assert_eq!(acknowledged(&[0xC0, 0x10, 0x00]), None);
        assert_eq!(acknowledged(&[0xC0, 0x10, 0x00, 0x00, 0xF0, 0xC0]), Some(2));
        assert_eq!(acknowledged(&[0xC0, 0xC0, 0x38, 0x00, 0x00, 0xC8, 0xC0]), Some(7));
    }

    #[test]
    fn reads_versions() {
        assert!(Version::from_usb(0x0110) > Version::from_usb(0x0100));
        assert_eq!(Version::from_usb(0x0123).to_string(), "1.2.3");
        assert_eq!(parse_hardware_id("USB\\VID_2886&PID_8045&REV_0110"), Some((0x8045, Version::from_usb(0x0110))));
        assert_eq!(parse_hardware_id("USB\\VID_2886&PID_8045&REV_0110&MI_02"), Some((0x8045, Version::from_usb(0x0110))));
        assert_eq!(parse_hardware_id("USB\\VID_1234&PID_8045&REV_0110"), None);
        assert_eq!(parse_hardware_id("USB\\ROOT_HUB30"), None);
    }

    #[test]
    fn carries_firmware() {
        let firmware = Firmware::bundled().unwrap();
        assert!(firmware.version >= Version::from_usb(0x0110));
        assert!(firmware.image.len() > 50_000);
    }
}
