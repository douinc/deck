import Foundation
import CoreGraphics

/// Pure keystroke injection service
/// Sends keyboard events to the frontmost application
final class KeystrokeService {
    static let shared = KeystrokeService()

    private let permissionService: PermissionService

    // MARK: - Initialization
    init(permissionService: PermissionService = .shared) {
        self.permissionService = permissionService
    }

    // MARK: - Public Methods

    /// Sends a remote command as a keystroke
    /// - Parameter command: The command to send
    /// - Returns: true if keystroke was sent, false if permission denied or no keycode
    @discardableResult
    func sendCommand(_ command: RemoteCommand) -> Bool {
        // Skip keepalive commands - no keystroke needed
        guard let keyCode = command.keyCode else {
            print("No keystroke for command: \(command.rawValue)")
            return true // Not an error, just no keystroke needed
        }

        guard permissionService.hasAccessibilityPermission else {
            print("No accessibility permission - cannot send keystroke")
            return false
        }

        sendKeyPress(keyCode: keyCode)
        print("Sent keystroke for: \(command.rawValue)")
        return true
    }

    /// Applies a keyboard message from the iPhone. Call on the main thread.
    /// - Returns: false if accessibility permission is missing
    @discardableResult
    func handle(_ message: KeyboardMessage) -> Bool {
        // Restoring the input source needs no permission and must always get through
        if case .session(false) = message {
            endTyping()
            return true
        }
        guard permissionService.hasAccessibilityPermission else { return false }

        // An edit without a session still gets the Latin layout (no-op when held)
        layoutService.holdLatinLayout()

        switch message {
        case .session:
            break
        case .edit(let delete, let insert):
            let count = min(delete, Self.maxDelete)
            typingQueue.async {
                for _ in 0..<count {
                    self.sendKeyPress(keyCode: KeyboardMessage.Key.delete.keyCode, hold: Self.typingHold)
                }
                self.type(insert)
            }
        case .key(let key, let modifiers):
            typingQueue.async {
                self.sendKeyPress(keyCode: key.keyCode, modifiers: modifiers)
            }
        case .shortcut(let character, let modifiers):
            guard let (keyCode, needsShift) = layoutService.key(for: character) else { break }
            typingQueue.async {
                self.sendKeyPress(keyCode: keyCode, modifiers: needsShift ? modifiers.union(.shift) : modifiers)
            }
        }
        return true
    }

    /// The iPhone stopped typing (keyboard closed or it disconnected):
    /// give the Mac its own input source back. Call on the main thread.
    func endTyping() {
        layoutService.releaseLayout()
    }

    // MARK: - Private Methods

    private let layoutService = KeyboardLayoutService.shared

    /// Typed text is posted off the main thread, in order: a dictated
    /// sentence is many events with a short pause after each.
    private let typingQueue = DispatchQueue(label: "com.dou.deck.typing")

    private static let maxDelete = 500               // One message can't wipe a document
    private static let typingHold: useconds_t = 3000 // 3ms, typing doesn't need the full 10
    private static let unicodeChunk = 20             // UTF-16 units one key event can carry

    private func sendKeyPress(keyCode: UInt16, modifiers: KeyboardMessage.Modifiers = [], hold: useconds_t = 10000) {
        let source = CGEventSource(stateID: .hidSystemState)

        // Modifiers are pressed as keys of their own: the app switcher (⌘⇥)
        // waits for ⌘ to be let go
        let held = Self.modifierKeys.filter { modifiers.contains($0.modifier) }
        var flags: CGEventFlags = []
        for key in held {
            flags.insert(key.flag)
            post(key.keyCode, down: true, flags: flags, source: source)
        }
        defer {
            for key in held.reversed() {
                flags.remove(key.flag)
                post(key.keyCode, down: false, flags: flags, source: source)
            }
        }
        // System shortcuts such as ⌃← only match with the flags a real
        // keyboard sets on these keys
        let keyFlags = held.isEmpty ? [] : flags.union(Self.intrinsicFlags(of: keyCode))

        post(keyCode, down: true, flags: keyFlags, source: source)
        usleep(hold)
        post(keyCode, down: false, flags: keyFlags, source: source)
    }

    private func post(_ keyCode: UInt16, down: Bool, flags: CGEventFlags, source: CGEventSource?) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    private static let modifierKeys: [(modifier: KeyboardMessage.Modifiers, keyCode: UInt16, flag: CGEventFlags)] = [
        (.control, 59, .maskControl), (.option, 58, .maskAlternate), (.shift, 56, .maskShift), (.command, 55, .maskCommand)
    ]

    private static func intrinsicFlags(of keyCode: UInt16) -> CGEventFlags {
        switch keyCode {
        case 123...126: return [.maskSecondaryFn, .maskNumericPad]          // Arrows
        case 115, 116, 117, 119, 121: return .maskSecondaryFn               // Home, Page Up, ⌦, End, Page Down
        default: return []
        }
    }

    /// Types text as Unicode, independent of the Mac's keyboard layout
    private func type(_ text: String) {
        var units: [UniChar] = []

        func flush() {
            guard !units.isEmpty else { return }
            postUnicode(units)
            units = []
        }

        for character in text {
            // Line breaks and tabs only act as keys when sent as keys
            if character.isNewline {
                flush()
                sendKeyPress(keyCode: KeyboardMessage.Key.return.keyCode, hold: Self.typingHold)
                continue
            }
            if character == "\t" {
                flush()
                sendKeyPress(keyCode: KeyboardMessage.Key.tab.keyCode, hold: Self.typingHold)
                continue
            }

            // Never split a character across two events
            let next = Array(String(character).utf16)
            if units.count + next.count > Self.unicodeChunk { flush() }
            units += next
        }
        flush()
    }

    private func postUnicode(_ units: [UniChar]) {
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: keyDown)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
            if keyDown { usleep(Self.typingHold) }
        }
        usleep(Self.typingHold)
    }

    // MARK: - Convenience Methods

    func nextSlide() {
        sendCommand(.nextSlide)
    }

    func previousSlide() {
        sendCommand(.previousSlide)
    }

    func startPresentation() {
        sendCommand(.startPresentation)
    }

    func endPresentation() {
        sendCommand(.endPresentation)
    }
}
