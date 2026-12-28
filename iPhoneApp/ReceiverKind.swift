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

/// The icon for a receiver, `size` points wide. A USB receiver looks like the
/// Deck logo, which its case is shaped after, unless the user picked an icon.
struct ReceiverIcon: View {
    let kind: ReceiverKind
    let size: CGFloat
    /// The receiver's own name, to look up the user's icon
    var name: String?
    @ObservedObject private var saved = SavedReceivers.shared

    init(kind: ReceiverKind, size: CGFloat, name: String? = nil) {
        self.kind = kind
        self.size = size
        self.name = name
    }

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
            switch name.flatMap({ saved.icons[$0] }) {
            case .emoji(let emoji):
                Text(verbatim: emoji)
                    .font(.system(size: size * 0.8))
                    .fixedSize()
                    .frame(width: size, height: size)
            case .photo(let photo):
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            case nil:
                Image("DeckLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            }
        }
    }

    private func asset(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.9, height: size * 0.9)
    }
}
