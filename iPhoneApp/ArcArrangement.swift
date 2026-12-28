import SwiftUI

// MARK: - Arc Arrangement
/// The user's own layout: which button is the main one, where each button
/// sits, how big it is and which are hidden. Edited in arrange mode and in
/// Settings → Buttons. Kept in step with `ArcArrangement` in `ArcLayout.kt`.
struct ArcArrangement: Equatable {
    /// The largest, white button, under the resting thumb
    private(set) var main: ArcControl = .pointer
    /// Normalized positions of the buttons that were moved, see `ArcLayout`
    var positions: [ArcControl: CGPoint] = [:]
    /// Size relative to the button's normal size; absent means 1
    private(set) var sizes: [ArcControl: Double] = [:]
    /// Optional buttons start here, until the user adds them
    var hidden: Set<ArcControl> = ArcControl.optional

    /// Small enough to tuck away but still a comfortable target, up to a button
    /// that fills the thumb's reach
    static let sizeRange: ClosedRange<Double> = 0.7...1.6

    static let positionsKey = "arcButtonPositions"
    static let hiddenKey = "arcHiddenButtons"
    /// Optional buttons the user added. Kept apart from the hidden ones, so an
    /// optional button that is new in an update stays out of a saved layout.
    static let addedKey = "arcAddedButtons"
    static let mainKey = "arcMainButton"
    static let sizesKey = "arcButtonSizes"

    var isCustomized: Bool { self != ArcArrangement() }

    // MARK: Geometry

    /// The main button takes Next's place in the middle of the inner row, and
    /// Next moves to where the main button would have been.
    private func slot(of control: ArcControl) -> ArcControl {
        if control == main { return .next }
        if control == .next { return main }
        return control
    }

    /// Position in the units of `ArcLayout.normalized`
    func normalizedPosition(of control: ArcControl) -> CGPoint {
        if let custom = positions[control] { return custom }
        let slot = slot(of: control)
        let radius = slot.ring.radius
        let angle = slot.defaultDegrees * .pi / 180
        return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
    }

    func size(of control: ArcControl) -> Double { sizes[control] ?? 1 }

    func diameter(of control: ArcControl, in layout: ArcLayout) -> CGFloat {
        (control == main ? layout.primaryDiameter : layout.secondaryDiameter) * size(of: control)
    }

    // MARK: Editing

    mutating func setSize(_ size: Double, of control: ArcControl) {
        let clamped = min(max(size, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        sizes[control] = abs(clamped - 1) < 0.01 ? nil : clamped
    }

    /// The new main button trades places with the old one
    mutating func setMain(_ control: ArcControl) {
        hidden.remove(control)
        guard control != main else { return }
        if !positions.isEmpty {
            // Someone arranged this by hand: only the two buttons may move
            let current = Dictionary(uniqueKeysWithValues: ArcControl.allCases.map { ($0, normalizedPosition(of: $0)) })
            positions = current
            positions[control] = current[main]
            positions[main] = current[control]
        }
        main = control
    }

    // MARK: Storage

    static func load(from defaults: UserDefaults = .standard) -> ArcArrangement {
        var arrangement = ArcArrangement()

        let storedPositions = defaults.dictionary(forKey: positionsKey) as? [String: [Double]] ?? [:]
        for (key, value) in storedPositions {
            guard let control = ArcControl(rawValue: key), value.count == 2 else { continue }
            arrangement.positions[control] = CGPoint(x: value[0], y: value[1])
        }
        for (key, value) in defaults.dictionary(forKey: sizesKey) as? [String: Double] ?? [:] {
            guard let control = ArcControl(rawValue: key) else { continue }
            arrangement.setSize(value, of: control)
        }
        let storedHidden = defaults.stringArray(forKey: hiddenKey) ?? []
        let added = Set((defaults.stringArray(forKey: addedKey) ?? []).compactMap(ArcControl.init(rawValue:)))
        arrangement.hidden = Set(storedHidden.compactMap(ArcControl.init(rawValue:)).filter(\.isRemovable))
            .union(ArcControl.optional.subtracting(added))

        if let stored = defaults.string(forKey: mainKey) {
            arrangement.main = ArcControl(rawValue: stored) ?? .pointer
        } else if !arrangement.positions.isEmpty {
            // Arranged before there was a choice of main button: keep that
            // layout as it was, with the newer button waiting under Hidden.
            arrangement.main = .next
            arrangement.hidden.insert(.keepAwake)
            arrangement.save(to: defaults)
        }
        return arrangement
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(main.rawValue, forKey: Self.mainKey)
        defaults.set(Dictionary(uniqueKeysWithValues: positions.map { ($0.key.rawValue, [Double($0.value.x), Double($0.value.y)]) }),
                     forKey: Self.positionsKey)
        defaults.set(Dictionary(uniqueKeysWithValues: sizes.map { ($0.key.rawValue, $0.value) }), forKey: Self.sizesKey)
        defaults.set(hidden.map(\.rawValue).sorted(), forKey: Self.hiddenKey)
        defaults.set(ArcControl.optional.subtracting(hidden).map(\.rawValue).sorted(), forKey: Self.addedKey)
    }
}
