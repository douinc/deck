import AppKit
import CoreGraphics

/// Mouse injection service
/// Moves the cursor and clicks on behalf of the iPhone's pointer mode
final class PointerService {
    static let shared = PointerService()

    private let permissionService: PermissionService

    // Sub-point remainder carried between moves. The system reports the cursor
    // at whole points, so without this slow, precise motion would round to zero.
    private var residual = CGPoint.zero
    private var scrollResidual = CGPoint.zero

    // Keep the phone’s unassisted position independent of the animated cursor.
    private let snapService = PointerSnapService.shared
    private var freePosition: CGPoint?
    private var halo: PointerHalo?
    private var timer: Timer?
    private var lastFrame: TimeInterval = 0
    private var lastPosted: CGPoint?
    private var motion = SnapMotion()
    private var feedback = SnapFeedback()
    private var lastMove = Date.distantPast
    private var isDragging = false
    private var dragTimer: Timer?
    private let dragTimeout: TimeInterval = 2.0
    private var clickCount: Int64 = 1
    private var lastClickTime: TimeInterval = 0
    private var lastClickLocation = CGPoint.zero
    // After a pause the cursor may have been moved by the Mac's own mouse
    private let freePositionLifetime: TimeInterval = 1.0

    init(permissionService: PermissionService = .shared) {
        self.permissionService = permissionService
    }

    // MARK: - Public Methods

    /// Applies a pointer message from the iPhone
    /// - Returns: false if accessibility permission is missing
    @discardableResult
    func handle(_ message: PointerMessage, onSnap: () -> Void) -> Bool {
        // The overlay needs no permission, and "off" must always get through
        if case .spotlight(let on) = message {
            SpotlightOverlay.shared.setActive(on)
            return true
        }
        SpotlightOverlay.shared.keepAlive()

        guard permissionService.hasAccessibilityPermission else { return false }

        switch message {
        case .move(let dx, let dy):
            move(dx: dx, dy: dy, onSnap: onSnap)
        case .click:
            stopSnap()
            endDrag()
            click(.left)
            snapService.invalidate()
        case .press:
            stopSnap()
            startDrag()
        case .hold:
            if isDragging { keepDragging() }
        case .release:
            guard isDragging else { break }
            endDrag()
            snapService.invalidate()
        case .rightClick:
            stopSnap()
            endDrag()
            click(.right)
            snapService.invalidate()
        case .scroll(let dx, let dy):
            stopSnap()
            scroll(dx: dx, dy: dy)
            snapService.invalidate()
        case .snap(let on):
            // Sent at the start of every hold: the pull starts from the cursor
            snapService.setEnabled(on)
            stopSnap()
        case .snapStrength(let strength):
            snapService.setStrength(strength)
        case .spotlight:
            break
        }
        return true
    }

    // MARK: - Private Methods

    private var cursorLocation: CGPoint {
        // Global display coordinates, origin at the top-left of the main display
        CGEvent(source: nil)?.location ?? .zero
    }

    private func move(dx: Double, dy: Double, onSnap: () -> Void) {
        if snapService.isEnabled, !isDragging {
            moveSnapped(dx: dx, dy: dy, onSnap: onSnap)
            return
        }

        residual.x += dx
        residual.y += dy
        let stepX = residual.x.rounded(.towardZero)
        let stepY = residual.y.rounded(.towardZero)
        guard stepX != 0 || stepY != 0 else { return }
        residual.x -= stepX
        residual.y -= stepY

        let current = cursorLocation
        let target = clamp(CGPoint(x: current.x + stepX, y: current.y + stepY), from: current)
        postMove(to: target, from: current)
    }

    /// Moves a free position by the iPhone's deltas and draws the cursor where
    /// the snap service pulls it. The free position keeps travelling while the
    /// cursor is held on an element, so enough motion always carries it off.
    private func moveSnapped(dx: Double, dy: Double, onSnap: () -> Void) {
        let current = cursorLocation
        let now = Date()
        if now.timeIntervalSince(lastMove) > freePositionLifetime { stopSnap() }
        lastMove = now

        if freePosition == nil { motion = SnapMotion(position: current) }
        let start = freePosition ?? current
        let free = clamp(CGPoint(x: start.x + dx, y: start.y + dy), from: current)
        freePosition = free
        let pull = snapService.pull(free)
        motion.destination = pull.position
        motion.strength = pull.position == free ? 0 : pull.strength
        if feedback.engage(target: pull.target, strength: pull.strength,
                           offset: hypot(pull.position.x - free.x, pull.position.y - free.y),
                           now: CACurrentMediaTime()) {
            onSnap()
        }

        // Apply the thumb's movement immediately. Only the magnetic correction
        // needs extra frames, including after the phone stops sending deltas.
        motion.advanceInput(from: start, to: free)
        drawSnap(from: current)
        guard timer == nil, motion.isActive else { return }
        lastFrame = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.tickSnap()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tickSnap() {
        let current = cursorLocation
        // Yield to a physical mouse instead of pulling it back to the phone.
        if let lastPosted, hypot(current.x - lastPosted.x, current.y - lastPosted.y) > 2 {
            stopSnap()
            return
        }
        let now = CACurrentMediaTime()
        if Date().timeIntervalSince(lastMove) > 0.35 { motion.strength = 0 }
        motion.step(seconds: now - lastFrame)
        lastFrame = now
        drawSnap(from: current)
        if !motion.isActive {
            timer?.invalidate()
            timer = nil
        }
    }

    private func drawSnap(from current: CGPoint) {
        let p = motion.position
        let target = clamp(CGPoint(x: p.x.rounded(), y: p.y.rounded()), from: current)
        if target != current { postMove(to: target, from: current) }
        lastPosted = target
        if motion.intensity > 0, halo == nil { halo = PointerHalo() }
        halo?.update(at: target, strength: motion.intensity)
    }

    private func stopSnap() {
        timer?.invalidate()
        timer = nil
        freePosition = nil
        lastPosted = nil
        motion = SnapMotion()
        feedback = SnapFeedback()
        halo?.update(at: .zero, strength: 0)
    }

    private func postMove(to target: CGPoint, from current: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        let event = CGEvent(mouseEventSource: source, mouseType: isDragging ? .leftMouseDragged : .mouseMoved,
                            mouseCursorPosition: target, mouseButton: .left)
        // Some apps read the deltas rather than the absolute position
        event?.setIntegerValueField(.mouseEventDeltaX, value: Int64(target.x - current.x))
        event?.setIntegerValueField(.mouseEventDeltaY, value: Int64(target.y - current.y))
        if isDragging { event?.setIntegerValueField(.mouseEventClickState, value: clickCount) }
        event?.post(tap: .cghidEventTap)
    }

    /// Scrolls whatever is under the cursor so its content moves by (dx, dy),
    /// the way it follows a finger on a trackpad with natural scrolling.
    private func scroll(dx: Double, dy: Double) {
        scrollResidual.x += dx
        scrollResidual.y += dy
        let stepX = scrollResidual.x.rounded(.towardZero)
        let stepY = scrollResidual.y.rounded(.towardZero)
        guard stepX != 0 || stepY != 0 else { return }
        scrollResidual.x -= stepX
        scrollResidual.y -= stepY

        // Wheel 1 is vertical (positive moves content down), wheel 2 horizontal
        // (positive moves content right). Posted events are taken as they are,
        // whatever the Mac's own scroll direction setting.
        let source = CGEventSource(stateID: .hidSystemState)
        let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                            wheel1: Int32(stepY), wheel2: Int32(stepX), wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }

    // MARK: - Dragging

    private func startDrag() {
        guard !isDragging else { return keepDragging() }
        countClick()
        postLeftButton(down: true)
        isDragging = true
        keepDragging()
    }

    private func endDrag() {
        guard isDragging else { return }
        dragTimer?.invalidate()
        dragTimer = nil
        isDragging = false
        postLeftButton(down: false)
    }

    /// A remote that disappears mid-drag must not leave the button down.
    private func keepDragging() {
        dragTimer?.invalidate()
        let timer = Timer(timeInterval: dragTimeout, repeats: false) { [weak self] _ in self?.endDrag() }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    private func postLeftButton(down: Bool) {
        let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState),
                            mouseType: down ? .leftMouseDown : .leftMouseUp,
                            mouseCursorPosition: cursorLocation, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventClickState, value: clickCount)
        event?.post(tap: .cghidEventTap)
    }

    /// macOS doesn't count posted clicks itself: without this, two quick
    /// clicks never make a double click.
    private func countClick() {
        let location = cursorLocation
        let now = CACurrentMediaTime()
        let isNext = now - lastClickTime < NSEvent.doubleClickInterval
            && hypot(location.x - lastClickLocation.x, location.y - lastClickLocation.y) < 5
        clickCount = isNext ? clickCount + 1 : 1
        lastClickTime = now
        lastClickLocation = location
    }

    private func click(_ button: CGMouseButton) {
        if button == .left {
            countClick()
            postLeftButton(down: true)
            usleep(10000) // 10ms
            postLeftButton(down: false)
            return
        }
        let location = cursorLocation
        let source = CGEventSource(stateID: .hidSystemState)

        let down = CGEvent(mouseEventSource: source, mouseType: .rightMouseDown,
                           mouseCursorPosition: location, mouseButton: button)
        down?.post(tap: .cghidEventTap)

        usleep(10000) // 10ms

        let up = CGEvent(mouseEventSource: source, mouseType: .rightMouseUp,
                         mouseCursorPosition: location, mouseButton: button)
        up?.post(tap: .cghidEventTap)
    }

    /// Keeps the cursor on a display. Moving between displays is allowed; moving
    /// off every display clamps to the edge of the display the cursor was on.
    private func clamp(_ point: CGPoint, from origin: CGPoint) -> CGPoint {
        var count: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(UInt32(displays.count), &displays, &count) == .success, count > 0 else {
            return point
        }
        let bounds = displays.prefix(Int(count)).map { CGDisplayBounds($0) }

        if bounds.contains(where: { $0.contains(point) }) { return point }

        let home = bounds.first(where: { $0.contains(origin) }) ?? CGDisplayBounds(CGMainDisplayID())
        return CGPoint(
            x: min(max(point.x, home.minX), home.maxX - 1),
            y: min(max(point.y, home.minY), home.maxY - 1)
        )
    }
}

/// Smooth changes of target without adding inertia to ordinary pointer travel.
struct SnapMotion {
    var destination = CGPoint.zero
    var strength: CGFloat = 0
    private(set) var position = CGPoint.zero
    private(set) var intensity: CGFloat = 0

    init(position: CGPoint = .zero) { self.position = position }

    var isActive: Bool { position != destination || intensity > 0 || strength > 0 }

    mutating func advanceInput(from start: CGPoint, to end: CGPoint) {
        // Never let direct movement overshoot a held button or run backwards
        // when the nearest button switches to the other side of the cursor.
        func advance(_ value: CGFloat, _ delta: CGFloat, _ goal: CGFloat) -> CGFloat {
            min(max(value + delta, min(value, goal)), max(value, goal))
        }
        position.x = advance(position.x, end.x - start.x, destination.x)
        position.y = advance(position.y, end.y - start.y, destination.y)
    }

    mutating func step(seconds: TimeInterval) {
        let blend = 1 - exp(-seconds / 0.045)
        position.x += (destination.x - position.x) * blend
        position.y += (destination.y - position.y) * blend
        if hypot(destination.x - position.x, destination.y - position.y) < 0.25 {
            position = destination
        }
        intensity += (strength - intensity) * (1 - exp(-seconds / 0.065))
        if abs(strength - intensity) < 0.01 { intensity = strength }
    }
}

/// Latch a control until the pointer leaves its pull, even if the cursor
/// crosses its center (zero offset). Suppress rapid switches at shared edges.
struct SnapFeedback {
    private var engaged: CGRect?
    private var lastTap = -TimeInterval.infinity

    mutating func engage(target: CGRect?, strength: CGFloat, offset: CGFloat, now: TimeInterval) -> Bool {
        guard let target, strength > 0.35 else {
            engaged = nil
            return false
        }
        guard target != engaged, strength >= 0.8, offset >= 2 else { return false }
        engaged = target
        guard now - lastTap >= 0.15 else { return false }
        lastTap = now
        return true
    }
}
