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

// MARK: - Snap strength
/// How hard Snap to Buttons pulls the cursor (Settings → Pointer). Scales the
/// distance at which a button starts to pull and how firmly the cursor is held.
enum SnapStrength: String, CaseIterable, Identifiable {
    case light, medium, strong

    static let storageKey = "pointerSnapStrength"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return String(localized: "Light")
        case .medium: return String(localized: "Medium")
        case .strong: return String(localized: "Strong")
        }
    }

    /// Multiplies the receiver's pull radius and hold area. Medium is the 2.3 tuning.
    var reach: Double {
        switch self {
        case .light: return 0.6
        case .medium: return 1.0
        case .strong: return 1.6
        }
    }
}

// MARK: - Pointer messages sent from iPhone to Mac
// Sent over the same MCSession data channel as RemoteCommand, as "ptr:"-prefixed
// strings. Older Mac builds fail to decode them as a RemoteCommand and drop them,
// so a new iPhone build stays compatible with an old Mac (minus the pointer).
enum PointerMessage: Equatable {
    /// Receiver → remote notification, never sent as a pointer command.
    static let snapped = "ptr:snapped"
    /// Receiver → remote answer to every `release`: this receiver can drag.
    /// Those up to 2.5.0 stay silent.
    static let canDrag = "ptr:candrag"

    case move(dx: Double, dy: Double)   // Relative cursor motion in points (y grows downward)
    case click                          // Left click at the current cursor position
    case rightClick                     // Right click there; receivers up to 2.4.0 ignore it
    case press                          // Left button down, for a drag. Moves until `release` drag.
    case hold                           // Still down: re-sent as a heartbeat, or the receiver lets go
    case release                        // Left button up. Harmless when it isn't down.
    case scroll(dx: Double, dy: Double) // Move the content under the cursor by this many points (y grows downward)
    case spotlight(Bool)                // Dim the Mac's screen around the cursor; re-sent as a heartbeat while on
    case snap(Bool)                     // Pull the cursor toward nearby clickable elements; sent as each hold begins
    case snapStrength(SnapStrength)     // How hard the snap pulls; sent just before snap(true)

    private static let prefix = "ptr:"

    var wireString: String {
        switch self {
        case .move(let dx, let dy):
            return String(format: "\(Self.prefix)m:%.1f,%.1f", dx, dy)
        case .click:
            return "\(Self.prefix)click"
        case .rightClick:
            return "\(Self.prefix)rclick"
        case .press:
            return "\(Self.prefix)down"
        case .hold:
            return "\(Self.prefix)hold"
        case .release:
            return "\(Self.prefix)up"
        case .scroll(let dx, let dy):
            return String(format: "\(Self.prefix)sc:%.1f,%.1f", dx, dy)
        case .spotlight(let on):
            return "\(Self.prefix)spot:\(on ? 1 : 0)"
        case .snap(let on):
            return "\(Self.prefix)snap:\(on ? 1 : 0)"
        case .snapStrength(let strength):
            return "\(Self.prefix)pull:\(strength.rawValue)"
        }
    }

    init?(wireString: String) {
        guard wireString.hasPrefix(Self.prefix) else { return nil }
        let body = wireString.dropFirst(Self.prefix.count)
        if body == "click" {
            self = .click
            return
        }
        if body == "rclick" {
            self = .rightClick
            return
        }
        if body == "down" {
            self = .press
            return
        }
        if body == "hold" {
            self = .hold
            return
        }
        if body == "up" {
            self = .release
            return
        }
        if body == "spot:1" || body == "spot:0" {
            self = .spotlight(body == "spot:1")
            return
        }
        if body == "snap:1" || body == "snap:0" {
            self = .snap(body == "snap:1")
            return
        }
        if body.hasPrefix("pull:") {
            guard let strength = SnapStrength(rawValue: String(body.dropFirst(5))) else { return nil }
            self = .snapStrength(strength)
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
        // Added after 2.2.0: an older Mac drops these
        case forwardDelete = "fwddelete", home, end, pageUp = "pageup", pageDown = "pagedown"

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
            case .forwardDelete: return 117
            case .home: return 115
            case .end: return 119
            case .pageUp: return 116
            case .pageDown: return 121
            }
        }
    }

    /// Modifier keys held with a key press or a shortcut
    struct Modifiers: OptionSet, Hashable {
        let rawValue: Int

        static let control = Modifiers(rawValue: 1 << 0)
        static let option = Modifiers(rawValue: 1 << 1)
        static let shift = Modifiers(rawValue: 1 << 2)
        static let command = Modifiers(rawValue: 1 << 3)

        /// Wire marks, in the order they are written. `cmd+` on its own is
        /// what 2.2.0 sent, so ⌘-only messages still reach an older Mac.
        fileprivate static let marks: [(modifier: Modifiers, mark: String)] = [
            (.control, "ctrl+"), (.option, "opt+"), (.shift, "shift+"), (.command, "cmd+")
        ]

        fileprivate var wirePrefix: String {
            Self.marks.filter { contains($0.modifier) }.map { $0.mark }.joined()
        }

        /// Reads marks off the front of `text`, in any order, always leaving
        /// at least one character: the key name, or the shortcut's character.
        fileprivate static func parse(_ text: Substring) -> (modifiers: Modifiers, rest: Substring) {
            var modifiers: Modifiers = []
            var rest = text
            var found = true
            while found {
                found = false
                for (modifier, mark) in marks
                where !modifiers.contains(modifier) && rest.hasPrefix(mark) && rest.count > mark.count {
                    modifiers.insert(modifier)
                    rest = rest.dropFirst(mark.count)
                    found = true
                }
            }
            return (modifiers, rest)
        }
    }

    case session(Bool)                              // The iPhone keyboard opened or closed
    case edit(delete: Int, insert: String)          // Backspace `delete` times, then type `insert`
    case key(Key, modifiers: Modifiers)             // One key press, e.g. ⇧⇥ or ⌘←
    case shortcut(Character, modifiers: Modifiers)  // Modifiers + a character, e.g. ⌘A or ⌃C

    private static let prefix = "kbd:"

    var wireString: String {
        switch self {
        case .session(let on):
            return "\(Self.prefix)s:\(on ? 1 : 0)"
        case .edit(let delete, let insert):
            return "\(Self.prefix)e:\(delete):\(insert)"
        case .key(let key, let modifiers):
            return "\(Self.prefix)k:\(modifiers.wirePrefix)\(key.rawValue)"
        case .shortcut(let character, let modifiers):
            // A bare character means ⌘, as it did in 2.2.0
            return "\(Self.prefix)c:\(modifiers == .command ? "" : modifiers.wirePrefix)\(character)"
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
            let (modifiers, name) = Modifiers.parse(payload)
            guard let key = Key(rawValue: String(name)) else { return nil }
            self = .key(key, modifiers: modifiers)
        case "c":
            let (modifiers, rest) = Modifiers.parse(payload)
            guard rest.count == 1, let character = rest.first else { return nil }
            self = .shortcut(character, modifiers: modifiers.isEmpty ? .command : modifiers)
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
