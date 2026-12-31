import SwiftUI

/// A computer in the dock: a Deck receiver plus how the user wants it shown.
struct RemoteComputer: Codable, Identifiable, Equatable {
    /// The receiver's own name, e.g. "Deck USB 1A2B". How it is found again.
    let receiver: String
    var name: String
    var symbol: String
    var tint: Tint

    var id: String { receiver }

    enum Tint: String, Codable, CaseIterable {
        case blue, teal, green, orange, red, pink, purple, gray

        var color: Color {
            switch self {
            case .blue: return .blue
            case .teal: return .teal
            case .green: return .green
            case .orange: return .orange
            case .red: return .red
            case .pink: return .pink
            case .purple: return .purple
            case .gray: return .gray
            }
        }
    }

    static let symbols = [
        "desktopcomputer", "laptopcomputer", "pc", "server.rack",
        "xserve", "macmini.fill", "macstudio.fill", "macpro.gen3.fill",
        "display", "tv", "gamecontroller.fill", "terminal.fill",
        "cpu", "briefcase.fill", "house.fill", "star.fill"
    ]

    init(receiver: String, kind: ReceiverKind, tint: Tint) {
        self.receiver = receiver
        self.name = receiver
        self.tint = tint
        switch kind {
        case .mac: symbol = "laptopcomputer"
        case .windows: symbol = "pc"
        case .usb: symbol = "desktopcomputer"
        }
    }
}
