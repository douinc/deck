import Foundation

/// A firmware version, as the receiver's USB device version carries it.
struct FirmwareVersion: Comparable, CustomStringConvertible {
    let major, minor, patch: Int

    /// USB "bcdDevice": 0x0110 is 1.1.0
    init(usb: Int) {
        major = (usb >> 12 & 0xF) * 10 + (usb >> 8 & 0xF)
        minor = usb >> 4 & 0xF
        patch = usb & 0xF
    }

    init?(_ text: String) {
        let parts = text.split(separator: ".").map { Int($0) }
        guard parts.count == 3, let major = parts[0], let minor = parts[1], let patch = parts[2] else { return nil }
        (self.major, self.minor, self.patch) = (major, minor, patch)
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (a: Self, b: Self) -> Bool { (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch) }
}

/// The receiver firmware inside Deck, built by `just firmware`.
struct ReceiverFirmware {
    let image: Data
    let version: FirmwareVersion

    static let bundled: ReceiverFirmware? = {
        guard let url = Bundle.main.url(forResource: "deck-usb", withExtension: "bin"),
              let image = try? Data(contentsOf: url) else { return nil }
        return ReceiverFirmware(image: image)
    }()

    init?(image: Data) {
        // `kVersionText` in UsbReceiver.ino
        guard let marker = image.range(of: Data("DECK-USB-FIRMWARE ".utf8)),
              let end = image[marker.upperBound...].firstIndex(of: 0),
              let version = FirmwareVersion(String(decoding: image[marker.upperBound..<end], as: UTF8.self)) else { return nil }
        self.image = image
        self.version = version
    }
}

/// Packets of the board's bootloader: Nordic's serial DFU protocol, in HCI
/// frames with SLIP framing, as `adafruit-nrfutil dfu serial` sends them.
enum DfuPacket {
    static let dataSize = 512

    static func start(imageSize: Int) -> Data { words(3, 4, 0, 0, UInt32(imageSize)) }  // 4: an application
    static func data(_ chunk: Data) -> Data { words(4) + chunk }
    static let stop = words(5)

    /// What the image is for: any revision of nRF52840 with SoftDevice S140 7.3.0
    static func initialize(image: Data) -> Data {
        let crc = crc16(image)
        return words(1) + Data([0x52, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 1, 0, 0x23, 0x01,
                                UInt8(crc & 0xFF), UInt8(crc >> 8), 0, 0])
    }

    /// `sequence` counts 1…7, 0, 1… over the packets of an update.
    static func frame(_ payload: Data, sequence: UInt8) -> Data {
        let next = (sequence + 1) % 8
        var packet = Data([sequence | next << 3 | 0xC0, 14 | UInt8(payload.count & 0xF) << 4, UInt8(payload.count >> 4 & 0xFF)])
        packet.append(0 &- packet.reduce(0, &+))
        packet += payload
        let crc = crc16(packet)
        packet += [UInt8(crc & 0xFF), UInt8(crc >> 8)]

        var framed = Data([0xC0])
        for byte in packet {
            switch byte {
            case 0xC0: framed += [0xDB, 0xDC]
            case 0xDB: framed += [0xDB, 0xDD]
            default: framed.append(byte)
            }
        }
        framed.append(0xC0)
        return framed
    }

    /// The sequence number the bootloader expects next, once `received` holds
    /// a whole acknowledgement.
    static func acknowledged(_ received: Data) -> UInt8? {
        guard let start = received.firstIndex(of: 0xC0) else { return nil }
        let body = received[(start + 1)...].drop { $0 == 0xC0 }
        guard let end = body.firstIndex(of: 0xC0) else { return nil }
        var header = body[..<end]
        guard var first = header.popFirst() else { return nil }
        if first == 0xDB { first = header.first == 0xDC ? 0xC0 : 0xDB }
        return first >> 3 & 7
    }

    static func crc16(_ data: Data) -> UInt16 {
        data.reduce(0xFFFF) { crc, byte in
            var crc = crc >> 8 | crc << 8
            crc ^= UInt16(byte)
            crc ^= (crc & 0xFF) >> 4
            crc ^= crc << 12
            crc ^= (crc & 0xFF) << 5
            return crc
        }
    }

    private static func words(_ values: UInt32...) -> Data {
        values.reduce(into: Data()) { data, value in
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
    }
}
