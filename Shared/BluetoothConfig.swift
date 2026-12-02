import Foundation

// MARK: - Bluetooth LE fallback transport
// MultipeerConnectivity needs a network both devices can reach each other on.
// Hotel, school and guest Wi-Fi often isolate clients, so the Mac also
// publishes a small Bluetooth LE service that the iPhone falls back to. It
// carries exactly the same wire strings as the MCSession data channel
// (`RemoteCommand` raw values and `ptr:` pointer messages).
//
// The Watch never talks to the Mac directly, so this is iPhone + Mac only.
#if !os(watchOS)
import CoreBluetooth

enum BluetoothServiceConfig {
    /// The Deck service. The iPhone scans for this UUID.
    static let serviceUUID = CBUUID(string: "5B855ADD-EC3F-4473-B0C1-1F0FB7C6777A")

    /// iPhone → Mac. Written with response for commands and clicks, without
    /// response for high-frequency pointer moves.
    static let commandUUID = CBUUID(string: "232B5B42-120F-4649-AF36-3137E01105B2")

    /// Mac → iPhone notifications (keepalive acks), so the phone can tell the
    /// link is alive in both directions.
    static let ackUUID = CBUUID(string: "5AF8FB1C-DD88-4886-8C51-5A2805DCB3F3")

    /// Read-only. The Mac's full display name — the same string it uses as its
    /// MultipeerConnectivity peer name, so the iPhone can show one row per Mac
    /// no matter which transport found it. (An advertisement only has room for
    /// about 8 characters of name next to a 128-bit service UUID.)
    static let nameUUID = CBUUID(string: "FB618688-1A02-413C-84E1-696CAA06FC69")

    /// First write after connecting: tells the Mac the iPhone's name, which a
    /// Bluetooth peripheral can't otherwise learn about a central.
    static let helloPrefix = "hello:"
}
#endif
