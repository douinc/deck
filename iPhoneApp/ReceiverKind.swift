import SwiftUI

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

/// The icon for one kind of receiver, `size` points wide.
struct ReceiverIcon: View {
    let kind: ReceiverKind
    let size: CGFloat

    var body: some View {
        switch kind {
        case .mac:
            Image(systemName: "macbook")
                .resizable()
                .scaledToFit()
                .fontWeight(.light)
                .frame(width: size)
        case .windows:
            asset("ReceiverWindows")
        case .usb:
            asset("ReceiverUSB")
        }
    }

    private func asset(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.9, height: size * 0.9)
    }
}
