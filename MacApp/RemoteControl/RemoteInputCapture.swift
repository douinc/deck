import AppKit

/// Takes this Mac's keyboard, mouse and trackpad while another computer is
/// being controlled. Nothing taken reaches the Mac's own apps. Main thread only.
final class RemoteInputCapture {

    enum Input {
        case key(KeyboardMessage)
        /// A click, or the start, heartbeat or end of a drag
        case button(PointerMessage)
        case move(dx: Double, dy: Double)
        case scroll(dx: Double, dy: Double)
        case modifiers(KeyboardMessage.Modifiers)
        /// How many of the Shift taps that give the Mac back have been made
        case returnTaps(Int)
        /// Shift was tapped often enough: give the Mac back
        case release
        /// ⌃⌥1 to ⌃⌥9, counted from 0
        case shortcut(Int)
    }

    var onInput: ((Input) -> Void)?

    /// Taps of Shift, with nothing in between, that return to the Mac
    static let tapsToReturn = 5
    /// The longest a tap, or the pause between two, may take
    static let tapTimeout: TimeInterval = 0.5
    /// The key codes of 1 to 9, which aren't in order
    static let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    private static let namedKeys: [UInt16: KeyboardMessage.Key] = {
        var keys = Dictionary(uniqueKeysWithValues: KeyboardMessage.Key.allCases.map { ($0.keyCode, $0) })
        keys[76] = .return   // Enter on the number pad
        return keys
    }()

    private(set) var isActive = false
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    /// Keys that went down while capturing and haven't come up yet
    private var pressed: Set<UInt16> = []
    private var shiftTaps = 0
    private var shiftIsDown = false
    private var tapTimer: Timer?
    private var drainTimer: Timer?
    private var cursorHidden = false

    /// Set once the receiver says it can drag. Others only get whole clicks.
    var canDrag = false
    /// The left button is down and it isn't decided yet: a click or a drag.
    /// Holds the motion so far, so the drag starts where the button went down.
    private var undecided: CGPoint?
    private var isDragging = false
    private var dragTimer: Timer?
    /// How far the mouse moves, or how long the button is held, to make a drag
    private static let dragDistance: CGFloat = 3
    private static let dragDelay: TimeInterval = 0.4
    private static let dragHeartbeat: TimeInterval = 0.5
    /// Where an app that posts mouse events last put the cursor
    private var postedLocation = CGPoint.zero

    // MARK: - Start and stop

    /// False if macOS doesn't allow it (no Accessibility permission).
    func start() -> Bool {
        guard !isActive else { return true }
        drainTimer?.invalidate()
        drainTimer = nil
        pressed = []
        guard tap != nil || installTap() else { return false }
        isActive = true
        postedLocation = CGEvent(source: nil)?.location ?? .zero
        // The cursor stays where it is; events keep reporting how far the mouse moved
        CGAssociateMouseAndMouseCursorPosition(0)
        return true
    }

    /// Works only while Deck is the active app, so it is separate from `start`.
    func hideCursor() {
        guard isActive, !cursorHidden else { return }
        cursorHidden = true
        NSCursor.hide()
    }

    func stop() {
        guard isActive else { return }
        leftButtonUp(cancelled: true)
        isActive = false
        resetTaps()
        CGAssociateMouseAndMouseCursorPosition(1)
        if cursorHidden {
            cursorHidden = false
            NSCursor.unhide()
        }
        // The key that ended this is still down and repeating. Keep it away
        // from the app that gets the keyboard back until it is let go.
        dropReleasedKeys()
        guard !pressed.isEmpty else {
            removeTap()
            return
        }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            self.dropReleasedKeys()
            if self.pressed.isEmpty {
                timer.invalidate()
                self.drainTimer = nil
                self.removeTap()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        drainTimer = timer
    }

    private func dropReleasedKeys() {
        pressed = pressed.filter { CGEventSource.keyState(.hidSystemState, key: $0) }
    }

    // MARK: - Event tap

    private func installTap() -> Bool {
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged, .mouseMoved, .scrollWheel,
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let capture = Unmanaged<RemoteInputCapture>.fromOpaque(context).takeUnretainedValue()
            return capture.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        tapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func removeTap() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        tapSource = nil
    }

    // MARK: - Events

    /// True if the event was taken and must not reach the Mac. Also called by
    /// the dock's panel: while an app has secure input on, key presses skip
    /// the tap and arrive at the focused window instead.
    @discardableResult
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        // What a connected phone does on this Mac stays on this Mac
        if event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return false }

        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        guard isActive else {
            return (type == .keyDown || type == .keyUp) && pressed.contains(keyCode)
        }

        switch type {
        case .keyDown:
            keyDown(keyCode, event)
        case .keyUp:
            pressed.remove(keyCode)
        case .flagsChanged:
            let modifiers = Self.modifiers(event.flags)
            onInput?(.modifiers(modifiers))
            countTaps(modifiers)
            return false   // Otherwise the Mac would think a modifier is still down
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let motion = motion(of: event)
            if motion != .zero { moved(motion) }
        case .leftMouseDown:
            resetTaps()
            leftButtonDown()
        case .leftMouseUp:
            leftButtonUp()
        case .rightMouseDown:
            resetTaps()
            onInput?(.button(.rightClick))
        case .scrollWheel:
            let dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
            let dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            if dx != 0 || dy != 0 { onInput?(.scroll(dx: dx, dy: dy)) }
        default:
            break
        }
        return true
    }

    // MARK: - Click or drag

    private func leftButtonDown() {
        guard canDrag else {
            onInput?(.button(.click))
            return
        }
        undecided = .zero
        // Held still: also a drag, for things that react to a long press
        startDragTimer(Self.dragDelay, repeats: false) { $0.startDrag() }
    }

    private func moved(_ motion: CGPoint) {
        if let sum = undecided {
            let sum = CGPoint(x: sum.x + motion.x, y: sum.y + motion.y)
            undecided = sum
            if hypot(sum.x, sum.y) > Self.dragDistance { startDrag() }
        } else {
            onInput?(.move(dx: motion.x, dy: motion.y))
        }
    }

    private func startDrag() {
        guard let motion = undecided else { return }
        undecided = nil
        isDragging = true
        onInput?(.button(.press))
        if motion != .zero { onInput?(.move(dx: motion.x, dy: motion.y)) }
        startDragTimer(Self.dragHeartbeat, repeats: true) { $0.onInput?(.button(.hold)) }
    }

    /// - Parameter cancelled: control is ending, so an undecided press is dropped
    private func leftButtonUp(cancelled: Bool = false) {
        dragTimer?.invalidate()
        dragTimer = nil
        if isDragging {
            isDragging = false
            onInput?(.button(.release))
        } else if let motion = undecided, !cancelled {
            undecided = nil
            onInput?(.button(.click))
            if motion != .zero { onInput?(.move(dx: motion.x, dy: motion.y)) }
        }
        undecided = nil
    }

    private func startDragTimer(_ interval: TimeInterval, repeats: Bool, _ action: @escaping (RemoteInputCapture) -> Void) {
        dragTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: repeats) { [weak self] _ in self.map(action) }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    /// How far the mouse moved. Screen sharing and KVM apps post events with
    /// a position only and no distance, so theirs is the change in position.
    private func motion(of event: CGEvent) -> CGPoint {
        let delta = CGPoint(x: event.getDoubleValueField(.mouseEventDeltaX),
                            y: event.getDoubleValueField(.mouseEventDeltaY))
        guard delta == .zero, event.getIntegerValueField(.eventSourceUnixProcessID) != 0 else { return delta }

        let location = event.location
        let moved = CGPoint(x: location.x - postedLocation.x, y: location.y - postedLocation.y)
        postedLocation = location
        return moved == .zero ? Self.push(at: location) : moved
    }

    /// An event that didn't change the position means the mouse is pushing
    /// against a screen edge. The other computer's cursor may still have room.
    private static func push(at location: CGPoint) -> CGPoint {
        var display = CGDirectDisplayID()
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(location, 1, &display, &count) == .success, count > 0 else { return .zero }
        let bounds = CGDisplayBounds(display)
        let step: CGFloat = 8
        return CGPoint(x: location.x <= bounds.minX + 1 ? -step : location.x >= bounds.maxX - 2 ? step : 0,
                       y: location.y <= bounds.minY + 1 ? -step : location.y >= bounds.maxY - 2 ? step : 0)
    }

    private func keyDown(_ keyCode: UInt16, _ event: CGEvent) {
        resetTaps()
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if isRepeat {
            // A key already down when capture began, e.g. the shortcut's own
            guard pressed.contains(keyCode) else { return }
        } else {
            pressed.insert(keyCode)
        }

        let modifiers = Self.modifiers(event.flags)
        if modifiers == [.control, .option], let index = Self.digitKeyCodes.firstIndex(of: keyCode) {
            if !isRepeat { onInput?(.shortcut(index)) }
            return
        }
        if let message = Self.message(keyCode, modifiers, capsLock: event.flags.contains(.maskAlphaShift)) {
            onInput?(.key(message))
        }
    }

    /// Counts Shift going down and up on its own. Safe to call twice for the
    /// same change: only a change of Shift counts.
    private func countTaps(_ modifiers: KeyboardMessage.Modifiers) {
        guard modifiers.isSubset(of: .shift) else { return resetTaps() }
        let isDown = modifiers == .shift
        guard isDown != shiftIsDown else { return }
        shiftIsDown = isDown
        startTapTimer()
        guard !isDown else { return }

        shiftTaps += 1
        onInput?(.returnTaps(shiftTaps))
        if shiftTaps == Self.tapsToReturn {
            resetTaps()
            onInput?(.release)
        }
    }

    private func startTapTimer() {
        tapTimer?.invalidate()
        let timer = Timer(timeInterval: Self.tapTimeout, repeats: false) { [weak self] _ in self?.resetTaps() }
        RunLoop.main.add(timer, forMode: .common)
        tapTimer = timer
    }

    /// Also forgets a Shift that is down, so letting it go isn't a tap.
    private func resetTaps() {
        tapTimer?.invalidate()
        tapTimer = nil
        shiftIsDown = false
        guard shiftTaps > 0 else { return }
        shiftTaps = 0
        onInput?(.returnTaps(0))
    }

    // MARK: - Keys to messages

    static func modifiers(_ flags: CGEventFlags) -> KeyboardMessage.Modifiers {
        var modifiers: KeyboardMessage.Modifiers = []
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        return modifiers
    }

    /// Nil for keys the protocol has no message for (F1, volume and so on).
    static func message(_ keyCode: UInt16, _ modifiers: KeyboardMessage.Modifiers,
                        capsLock: Bool) -> KeyboardMessage? {
        if let key = namedKeys[keyCode] { return .key(key, modifiers: modifiers) }

        let layout = KeyboardLayoutService.shared
        if modifiers.isDisjoint(with: [.control, .option, .command]) {
            return layout.text(for: keyCode, shift: modifiers.contains(.shift), capsLock: capsLock)
                .map { .edit(delete: 0, insert: $0) }
        }
        guard let text = layout.text(for: keyCode, shift: false, capsLock: false),
              text.count == 1, let character = text.first else { return nil }
        return .shortcut(character, modifiers: modifiers)
    }
}
