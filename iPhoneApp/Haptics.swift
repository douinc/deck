import UIKit

// MARK: - Haptic Strength
/// How hard the phone taps back. Two settings use it (Settings → Haptics):
/// one for the controls, one for the tap when the receiver's cursor snaps onto a
/// button. Timer alerts are not affected: they have their own switch.
enum HapticStrength: String, CaseIterable, Identifiable {
    case off, light, medium, strong

    /// Buttons, keys and the pointer's own taps
    static let controlsKey = "hapticStrength"
    /// The tap when the cursor snaps onto a button (Snap to Buttons)
    static let snapKey = "pointerSnapHapticStrength"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return String(localized: "Off")
        case .light: return String(localized: "Light")
        case .medium: return String(localized: "Medium")
        case .strong: return String(localized: "Strong")
        }
    }

    /// Medium unless the user chose otherwise
    static func stored(_ key: String) -> HapticStrength {
        HapticStrength(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .medium
    }
}

// MARK: - Haptics
/// Every control haptic goes through here so the strength settings apply.
/// Call on the main thread, like the feedback generators it wraps.
final class Haptics {
    static let shared = Haptics()

    enum Kind {
        case key        // A key on the keyboard bar, or a shortcut went out
        case engage     // The pointer or scroll hold took effect
        case command    // A slide command or click went out
        case click      // The pointer button was tapped
        case tick       // A step while dragging (timer arc minutes) or a repeating arrow key
        case snap       // The receiver's cursor snapped onto a button
    }

    private let selection = UISelectionFeedbackGenerator()
    private let impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [
        .light: UIImpactFeedbackGenerator(style: .light),
        .soft: UIImpactFeedbackGenerator(style: .soft),
        .medium: UIImpactFeedbackGenerator(style: .medium),
        .rigid: UIImpactFeedbackGenerator(style: .rigid),
        .heavy: UIImpactFeedbackGenerator(style: .heavy),
    ]

    private enum Effect {
        case selection
        case impact(UIImpactFeedbackGenerator.FeedbackStyle, CGFloat)
    }

    /// Wakes the Taptic Engine so the next `play` lands without delay
    func prepare(_ kind: Kind) {
        guard let effect = effect(for: kind, strength: strength(for: kind)) else { return }
        switch effect {
        case .selection: selection.prepare()
        case .impact(let style, _): impacts[style]?.prepare()
        }
    }

    func play(_ kind: Kind) {
        play(kind, strength: strength(for: kind))
    }

    /// Plays at a given strength, whatever is stored (the Settings preview)
    func play(_ kind: Kind, strength: HapticStrength) {
        guard let effect = effect(for: kind, strength: strength) else { return }
        switch effect {
        case .selection:
            selection.selectionChanged()
            selection.prepare()     // Stay awake for the next one: keys come in runs
        case .impact(let style, let intensity):
            impacts[style]?.impactOccurred(intensity: intensity)
            impacts[style]?.prepare()
        }
    }

    private func strength(for kind: Kind) -> HapticStrength {
        HapticStrength.stored(kind == .snap ? HapticStrength.snapKey : HapticStrength.controlsKey)
    }

    /// Medium is what Deck played before the settings existed, except for
    /// keys and the snap tap: their old Medium was too faint to notice, so it
    /// is now Light and every level above it is firmer.
    private func effect(for kind: Kind, strength: HapticStrength) -> Effect? {
        switch (kind, strength) {
        case (_, .off): return nil

        case (.key, .light): return .impact(.light, 1)
        case (.key, .medium): return .impact(.rigid, 0.8)
        case (.key, .strong): return .impact(.heavy, 1)

        case (.engage, .light): return .impact(.soft, 0.5)
        case (.engage, .medium): return .impact(.soft, 1)
        case (.engage, .strong): return .impact(.medium, 1)

        case (.command, .light): return .impact(.medium, 0.5)
        case (.command, .medium): return .impact(.medium, 1)
        case (.command, .strong): return .impact(.heavy, 1)

        case (.click, .light): return .impact(.rigid, 0.5)
        case (.click, .medium): return .impact(.rigid, 1)
        case (.click, .strong): return .impact(.heavy, 1)

        case (.tick, .light): return .impact(.light, 0.3)
        case (.tick, .medium): return .selection
        case (.tick, .strong): return .impact(.light, 1)

        case (.snap, .light): return .selection
        case (.snap, .medium): return .impact(.rigid, 0.8)
        case (.snap, .strong): return .impact(.heavy, 1)
        }
    }
}
