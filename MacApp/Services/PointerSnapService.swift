import AppKit
import ApplicationServices

/// Pulls the iPhone-driven cursor toward nearby clickable elements.
///
/// The frontmost app's focused window and menu bar are read through the
/// Accessibility API on a background queue, and the frames of their buttons,
/// links and similar controls are cached. `pull(_:)` then bends a cursor
/// position toward the nearest one. The receiver eases changes in the pull
/// when the nearest control changes.
final class PointerSnapService {
    static let shared = PointerSnapService()

    // MARK: - Tuning
    // At Medium strength; the remote's Snap Strength scales both
    private let basePullRadius: CGFloat = 28      // Points outside an element where the pull starts
    private let baseCoreInset: CGFloat = 14       // Inside a big element the cursor is free this far from its edges
    private let minimumSide: CGFloat = 4          // Smaller frames are separators and artifacts
    private let refreshInterval: TimeInterval = 0.4
    private let staleAfter: TimeInterval = 2.0    // Targets older than this are not trusted
    private let scanBudget: TimeInterval = 0.4    // One scan gives up after this long
    private let maxElements = 4000
    private let maxDepth = 40
    private let messagingTimeout: Float = 0.25    // A hung app must not stall the scan queue for long

    private static let clickableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXMenuButton", "AXMenuItem", "AXMenuBarItem", "AXDisclosureTriangle",
        "AXComboBox", "AXTextField", "AXIncrementor", "AXColorWell", "AXDockItem"
    ]
    // Their frames bound what is visible of their contents
    private static let clippingRoles: Set<String> = ["AXWindow", "AXScrollArea", "AXSheet", "AXDrawer"]
    // Their children are a menu that is only on screen while it is open
    private static let menuOwnerRoles: Set<String> = ["AXPopUpButton", "AXMenuButton", "AXMenuItem", "AXMenuBarItem"]

    private static let attributes = [
        "AXRole", "AXPosition", "AXSize", "AXChildren", "AXVisibleChildren", "AXEnabled", "AXSelected"
    ] as CFArray

    // MARK: - State
    private let lock = NSLock()
    private var enabled = false
    private var reach: CGFloat = 1
    private var targets: [CGRect] = []
    private var targetsDate = Date.distantPast
    private var lastScanStart = Date.distantPast
    private var scanning = false
    private var preparedPIDs: Set<pid_t> = []

    private let queue = DispatchQueue(label: "com.dou.deck.pointer-snap", qos: .userInitiated)

    private init() {
        // Applies to every accessibility call this process makes
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), messagingTimeout)
    }

    // MARK: - Public Methods

    var isEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return enabled
    }

    func setEnabled(_ on: Bool) {
        lock.lock()
        enabled = on
        if !on { targets = [] }
        lock.unlock()
        if on { refreshIfNeeded() }
    }

    /// How hard to pull, from the remote's Snap Strength. Remotes older than
    /// that setting never send it, so the last value (Medium at launch) stays.
    func setStrength(_ strength: SnapStrength) {
        lock.lock()
        reach = CGFloat(strength.reach)
        lock.unlock()
    }

    /// The window under the cursor probably changed (a click, a scroll), so
    /// the next move rescans without waiting. The old targets stay until then:
    /// dropping them would let the cursor spring off the element it is on.
    func invalidate() {
        lock.lock()
        lastScanStart = .distantPast
        lock.unlock()
    }

    /// Where the cursor should be drawn for a free-moving position `point`
    func pull(_ point: CGPoint) -> (position: CGPoint, strength: CGFloat, target: CGRect?) {
        refreshIfNeeded()

        lock.lock()
        let fresh = Date().timeIntervalSince(targetsDate) < staleAfter
        let rects = fresh ? targets : []
        let pullRadius = basePullRadius * reach
        let coreInset = baseCoreInset * reach
        lock.unlock()

        var best: CGRect?
        var bestDistance = pullRadius
        var bestArea = CGFloat.greatestFiniteMagnitude
        for rect in rects {
            let distance = Self.distance(from: point, to: rect)
            guard distance <= bestDistance else { continue }
            // Inside several at once (a button in a clickable row): the smallest wins
            let area = rect.width * rect.height
            if distance < bestDistance || area < bestArea {
                best = rect
                bestDistance = distance
                bestArea = area
            }
        }
        guard let rect = best else { return (point, 0, nil) }

        // A small element holds the cursor at its centre. A big one only keeps
        // it off the edges, so a wide button or a text field stays aimable.
        let core = rect.insetBy(dx: min(rect.width / 2, coreInset), dy: min(rect.height / 2, coreInset))
        let anchor = CGPoint(x: min(max(point.x, core.minX), core.maxX),
                             y: min(max(point.y, core.minY), core.maxY))

        // Full strength on the element, fading smoothly to nothing at the radius
        let t = 1 - bestDistance / pullRadius
        let strength = t * t * (3 - 2 * t)
        let position = CGPoint(x: point.x + (anchor.x - point.x) * strength,
                               y: point.y + (anchor.y - point.y) * strength)
        return (position, strength, rect)
    }

    // MARK: - Scanning

    private func refreshIfNeeded() {
        lock.lock()
        let due = enabled && !scanning && Date().timeIntervalSince(lastScanStart) >= refreshInterval
        if due {
            scanning = true
            lastScanStart = Date()
        }
        lock.unlock()
        guard due else { return }

        queue.async { [weak self] in
            guard let self else { return }
            let found = self.scan()
            self.lock.lock()
            if self.enabled {
                self.targets = found
                self.targetsDate = Date()
            }
            self.scanning = false
            self.lock.unlock()
        }
    }

    private func scan() -> [CGRect] {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return [] }
        let pid = app.processIdentifier
        let element = AXUIElementCreateApplication(pid)

        if !preparedPIDs.contains(pid) {
            preparedPIDs.insert(pid)
            // Electron and Chromium apps only build their accessibility tree
            // when asked. Apps that don't know the attribute ignore it.
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        var walk = Walk(deadline: Date().addingTimeInterval(scanBudget), remaining: maxElements)
        let screens = Self.displayBounds()

        // An open menu covers the window, so its items are the only targets
        if let menuBar = Self.element(of: element, attribute: "AXMenuBar") {
            collectMenuBar(menuBar, into: &walk)
            if walk.menuIsOpen { return walk.rects }
        }

        if let window = Self.element(of: element, attribute: "AXFocusedWindow")
            ?? Self.element(of: element, attribute: "AXMainWindow") {
            collect(window, clip: nil, depth: 0, into: &walk)
        }

        return walk.rects.filter { rect in screens.contains { $0.intersects(rect) } }
    }

    private struct Walk {
        let deadline: Date
        var remaining: Int
        var rects: [CGRect] = []
        var menuIsOpen = false

        mutating func take() -> Bool {
            guard remaining > 0, Date() < deadline else { return false }
            remaining -= 1
            return true
        }
    }

    private struct Node {
        var role: String?
        var frame: CGRect?
        var children: [AXUIElement] = []
        var enabled = true
        var selected = false
    }

    /// The menu bar's titles, plus the items of whichever menu is open
    private func collectMenuBar(_ menuBar: AXUIElement, into walk: inout Walk) {
        guard walk.take(), let bar = read(menuBar) else { return }
        for item in bar.children {
            guard walk.take(), let node = read(item) else { continue }
            if let frame = node.frame, node.enabled, usable(frame) {
                walk.rects.append(frame)
            }
            if node.selected {
                let before = walk.rects.count
                for child in node.children {
                    collect(child, clip: nil, depth: 1, into: &walk)
                }
                if walk.rects.count > before { walk.menuIsOpen = true }
            }
        }
    }

    private func collect(_ element: AXUIElement, clip: CGRect?, depth: Int, into walk: inout Walk) {
        guard depth < maxDepth, walk.take(), let node = read(element) else { return }

        var clip = clip
        if let frame = node.frame, frame.width > 0, frame.height > 0 {
            // Scrolled out of view, along with everything inside it
            if let bounds = clip, !bounds.intersects(frame) { return }

            if let role = node.role, Self.clickableRoles.contains(role), node.enabled {
                let visible = clip.map { frame.intersection($0) } ?? frame
                if usable(visible) { walk.rects.append(visible) }
            }
            if let role = node.role, Self.clippingRoles.contains(role) {
                clip = clip.map { $0.intersection(frame) } ?? frame
            }
        }

        // A closed menu still reports its items, with frames that mean nothing
        if let role = node.role, Self.menuOwnerRoles.contains(role), !node.selected { return }

        for child in node.children {
            collect(child, clip: clip, depth: depth + 1, into: &walk)
        }
    }

    private func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && frame.width >= minimumSide && frame.height >= minimumSide
    }

    /// Everything the walk needs from one element, in a single round trip
    private func read(_ element: AXUIElement) -> Node? {
        var result: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(
            element, Self.attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &result)
        guard error == .success, let values = result as? [AnyObject], values.count == 7 else { return nil }

        var node = Node()
        node.role = values[0] as? String
        if let origin = Self.point(values[1]), let size = Self.size(values[2]) {
            node.frame = CGRect(origin: origin, size: size)
        }
        // Tables and outlines list every row as a child; the visible ones are enough
        let children = Self.elements(values[4])
        node.children = children.isEmpty ? Self.elements(values[3]) : children
        node.enabled = (values[5] as? Bool) ?? true
        node.selected = (values[6] as? Bool) ?? false
        return node
    }

    // MARK: - Accessibility Values
    // A missing attribute comes back as an AXValue holding an error, which
    // fails each of these checks.

    private static func point(_ value: AnyObject) -> CGPoint? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func size(_ value: AnyObject) -> CGSize? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }

    private static func elements(_ value: AnyObject) -> [AXUIElement] {
        guard let list = value as? [AnyObject] else { return [] }
        return list.compactMap { item in
            CFGetTypeID(item) == AXUIElementGetTypeID() ? (item as! AXUIElement) : nil
        }
    }

    private static func element(of parent: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    // MARK: - Geometry

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func displayBounds() -> [CGRect] {
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(UInt32(displays.count), &displays, &count) == .success else { return [] }
        return displays.prefix(Int(count)).map { CGDisplayBounds($0) }
    }
}
