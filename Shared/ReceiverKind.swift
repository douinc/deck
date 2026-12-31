import Foundation

/// What a receiver runs on, for its icon in the connection screens. A guess
/// from what every released receiver already shows (wiki/Protocol.md,
/// "Telling receivers apart"), so it must never decide how to talk to one.
enum ReceiverKind {
    case mac, windows, usb

    /// Only the Mac app is on Wi-Fi (MultipeerConnectivity). Over Bluetooth
    /// the USB receiver is known by its name, and Windows can't put a local
    /// name in its advertisement.
    static func overBluetooth(name: String, advertisesName: Bool) -> ReceiverKind {
        if name.hasPrefix("Deck USB ") { return .usb }
        return advertisesName ? .mac : .windows
    }
}
