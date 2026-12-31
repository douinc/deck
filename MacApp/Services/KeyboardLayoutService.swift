import Foundation
import Carbon.HIToolbox

/// Keyboard-layout helpers for text typed from the iPhone. Main thread only
/// (Text Input Sources is not thread-safe).
final class KeyboardLayoutService {
    static let shared = KeyboardLayoutService()

    private var heldSource: TISInputSource?

    // MARK: - Input source

    /// Switches the Mac to its Latin layout while the iPhone is typing.
    ///
    /// Typed text arrives as finished Unicode (the iPhone's keyboard has
    /// already composed Hangul, kana and so on). An input method left active
    /// on the Mac would try to compose those keystrokes a second time.
    func holdLatinLayout() {
        guard heldSource == nil,
              let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              !isASCIICapable(current),
              let latin = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() else { return }
        if TISSelectInputSource(latin) == noErr {
            heldSource = current
        }
    }

    /// Puts back whatever input source was active before `holdLatinLayout`
    func releaseLayout() {
        guard let source = heldSource else { return }
        heldSource = nil
        TISSelectInputSource(source)
    }

    private func isASCIICapable(_ source: TISInputSource) -> Bool {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable) else { return true }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue())
    }

    // MARK: - Key codes

    /// The key that produces `character` on the Mac's Latin layout, for ⌘
    /// shortcuts, and whether it takes Shift (? and + on a US layout). Falls
    /// back to the ANSI positions if the layout can't be read.
    func key(for character: Character) -> (keyCode: UInt16, needsShift: Bool)? {
        let target = String(character).lowercased()
        if let keyCode = layoutKeyCode(for: target, shift: false) ?? Self.ansiKeyCodes[target] {
            return (keyCode, false)
        }
        return layoutKeyCode(for: target, shift: true).map { ($0, true) }
    }

    private func layoutKeyCode(for target: String, shift: Bool) -> UInt16? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data

        return data.withUnsafeBytes { buffer -> UInt16? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            // 0...50 covers every printing key on ANSI, ISO and JIS keyboards
            for keyCode in UInt16(0)...50 {
                var deadKeys: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, keyCode, UInt16(kUCKeyActionDown), shift ? UInt32(shiftKey >> 8) : 0, UInt32(LMGetKbdType()),
                    OptionBits(1 << kUCKeyTranslateNoDeadKeysBit),
                    &deadKeys, characters.count, &length, &characters
                )
                if status == noErr, length > 0,
                   String(utf16CodeUnits: characters, count: length) == target {
                    return keyCode
                }
            }
            return nil
        }
    }

    /// What a key types on the Mac's Latin layout, whatever input method is
    /// active. Nil for keys that don't type anything.
    func text(for keyCode: UInt16, shift: Bool, capsLock: Bool) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data

        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let modifiers = (shift ? shiftKey : 0) | (capsLock ? alphaLock : 0)
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown), UInt32(modifiers >> 8), UInt32(LMGetKbdType()),
                OptionBits(1 << kUCKeyTranslateNoDeadKeysBit),
                &deadKeys, characters.count, &length, &characters
            )
            guard status == noErr, length > 0 else { return nil }
            let text = String(utf16CodeUnits: characters, count: length)
            // Function keys translate to control characters
            return text.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F } ? text : nil
        }
    }

    private static let ansiKeyCodes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
        "n": 45, "m": 46, ".": 47, " ": 49, "`": 50
    ]
}
