import Foundation
#if canImport(MultipeerConnectivity)
import MultipeerConnectivity
#endif

// MARK: - Commands sent from iPhone to Mac
enum RemoteCommand: String, Codable {
    case nextSlide = "next"
    case previousSlide = "previous"
    case startPresentation = "start"
    case endPresentation = "end"
    case blackScreen = "black"
    case keepalive = "keepalive"          // iPhone → Mac liveness probe (also keeps hotspot NAT warm)
    case keepaliveAck = "keepalive_ack"   // Mac → iPhone reply, lets the phone detect a half-open link

    var keyCode: UInt16? {
        switch self {
        case .nextSlide: return 124          // Right Arrow
        case .previousSlide: return 123       // Left Arrow
        case .startPresentation: return 36    // Return (to start slideshow)
        case .endPresentation: return 53      // Escape
        case .blackScreen: return 11          // 'B' key (PowerPoint black screen)
        case .keepalive: return nil           // No keystroke for keepalive
        case .keepaliveAck: return nil        // No keystroke for keepalive ack
        }
    }
}

// MARK: - Pointer messages sent from iPhone to Mac
// Sent over the same MCSession data channel as RemoteCommand, as "ptr:"-prefixed
// strings. Older Mac builds fail to decode them as a RemoteCommand and drop them,
// so a new iPhone build stays compatible with an old Mac (minus the pointer).
enum PointerMessage: Equatable {
    case move(dx: Double, dy: Double)   // Relative cursor motion in points (y grows downward)
    case click                          // Left click at the current cursor position
    case scroll(dx: Double, dy: Double) // Move the content under the cursor by this many points (y grows downward)
    case spotlight(Bool)                // Dim the Mac's screen around the cursor; re-sent as a heartbeat while on

    private static let prefix = "ptr:"

    var wireString: String {
        switch self {
        case .move(let dx, let dy):
            return String(format: "\(Self.prefix)m:%.1f,%.1f", dx, dy)
        case .click:
            return "\(Self.prefix)click"
        case .scroll(let dx, let dy):
            return String(format: "\(Self.prefix)sc:%.1f,%.1f", dx, dy)
        case .spotlight(let on):
            return "\(Self.prefix)spot:\(on ? 1 : 0)"
        }
    }

    init?(wireString: String) {
        guard wireString.hasPrefix(Self.prefix) else { return nil }
        let body = wireString.dropFirst(Self.prefix.count)
        if body == "click" {
            self = .click
            return
        }
        if body == "spot:1" || body == "spot:0" {
            self = .spotlight(body == "spot:1")
            return
        }
        let isScroll = body.hasPrefix("sc:")
        guard isScroll || body.hasPrefix("m:") else { return nil }
        let parts = body.dropFirst(isScroll ? 3 : 2).split(separator: ",")
        guard parts.count == 2, let dx = Double(parts[0]), let dy = Double(parts[1]) else { return nil }
        self = isScroll ? .scroll(dx: dx, dy: dy) : .move(dx: dx, dy: dy)
    }
}

// MARK: - Keyboard messages sent from iPhone to Mac
// "kbd:"-prefixed strings on the same channel as RemoteCommand and
// PointerMessage. Older Mac builds drop them, like pointer messages.
enum KeyboardMessage: Equatable {
    /// Keys the iPhone keyboard lacks, or that mean "act" rather than "insert"
    enum Key: String, CaseIterable {
        case `return`, tab, escape, delete, left, right, up, down

        var keyCode: UInt16 {
            switch self {
            case .return: return 36
            case .tab: return 48
            case .escape: return 53
            case .delete: return 51     // Backspace
            case .left: return 123
            case .right: return 124
            case .down: return 125
            case .up: return 126
            }
        }
    }

    case session(Bool)                       // The iPhone keyboard opened or closed
    case edit(delete: Int, insert: String)   // Backspace `delete` times, then type `insert`
    case key(Key, command: Bool)             // One key press, optionally with ⌘
    case shortcut(Character)                 // ⌘ + a character, e.g. ⌘A

    private static let prefix = "kbd:"
    private static let commandMark = "cmd+"

    var wireString: String {
        switch self {
        case .session(let on):
            return "\(Self.prefix)s:\(on ? 1 : 0)"
        case .edit(let delete, let insert):
            return "\(Self.prefix)e:\(delete):\(insert)"
        case .key(let key, let command):
            return "\(Self.prefix)k:\(command ? Self.commandMark : "")\(key.rawValue)"
        case .shortcut(let character):
            return "\(Self.prefix)c:\(character)"
        }
    }

    init?(wireString: String) {
        guard wireString.hasPrefix(Self.prefix) else { return nil }
        let body = wireString.dropFirst(Self.prefix.count)
        guard body.count >= 2, body.dropFirst().first == ":" else { return nil }
        let payload = body.dropFirst(2)

        switch body.first {
        case "s":
            guard payload == "1" || payload == "0" else { return nil }
            self = .session(payload == "1")
        case "e":
            // The text may itself contain colons: split on the first one only
            guard let colon = payload.firstIndex(of: ":"),
                  let delete = Int(payload[..<colon]), delete >= 0 else { return nil }
            self = .edit(delete: delete, insert: String(payload[payload.index(after: colon)...]))
        case "k":
            let command = payload.hasPrefix(Self.commandMark)
            let name = command ? payload.dropFirst(Self.commandMark.count) : payload
            guard let key = Key(rawValue: String(name)) else { return nil }
            self = .key(key, command: command)
        case "c":
            guard payload.count == 1, let character = payload.first else { return nil }
            self = .shortcut(character)
        default:
            return nil
        }
    }

    /// Splits an edit so every wire string fits in `maxBytes` of UTF-8.
    /// Bluetooth writes must fit one packet; other messages are returned as is.
    /// Text is cut between characters, or between scalars when a single
    /// character (a long emoji sequence) is itself too big for a packet.
    func split(maxBytes: Int) -> [KeyboardMessage] {
        guard case .edit(let delete, let insert) = self, wireString.utf8.count > maxBytes else { return [self] }

        var parts: [KeyboardMessage] = []
        var pendingDelete = delete
        var chunk = ""

        func room() -> Int {
            maxBytes - KeyboardMessage.edit(delete: pendingDelete, insert: "").wireString.utf8.count
        }
        func flush() {
            guard pendingDelete > 0 || !chunk.isEmpty else { return }
            parts.append(.edit(delete: pendingDelete, insert: chunk))
            pendingDelete = 0
            chunk = ""
        }

        for character in insert {
            let pieces = String(character).utf8.count <= room()
                ? [String(character)]
                : character.unicodeScalars.map { String($0) }
            for piece in pieces {
                if chunk.utf8.count + piece.utf8.count > room() { flush() }
                guard piece.utf8.count <= room() else { continue }   // Can't fit even alone
                chunk += piece
            }
        }
        flush()
        return parts
    }
}

// MARK: - Service Configuration
struct RemoteServiceConfig {
    static let serviceType = "clickerremote"  // Must be 1-15 chars, lowercase, no spaces
    static let displayName = "Deck"
}

// MARK: - Persistent Peer Identity
// MultipeerConnectivity is unavailable on watchOS, so this helper is compiled
// only for the Mac and iPhone targets that actually own an MCSession.
//
// Apple recommends reusing a single MCPeerID instance rather than recreating one
// on every launch: a fresh MCPeerID with the same display name is treated as a
// *different* peer, which produces phantom/duplicate peers and confuses
// reconnection-by-name. Persisting it across launches keeps identity stable.
#if canImport(MultipeerConnectivity)
extension RemoteServiceConfig {
    private static let peerIDDataKey = "DeckCachedPeerIDData"
    private static let peerIDNameKey = "DeckCachedPeerIDName"

    static func persistentPeerID(displayName: String) -> MCPeerID {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: peerIDNameKey) == displayName,
           let data = defaults.data(forKey: peerIDDataKey),
           let peerID = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data) {
            return peerID
        }

        let peerID = MCPeerID(displayName: displayName)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: peerID, requiringSecureCoding: true) {
            defaults.set(data, forKey: peerIDDataKey)
            defaults.set(displayName, forKey: peerIDNameKey)
        }
        return peerID
    }
}
#endif
