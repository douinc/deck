import Foundation
import CoreMotion
import SwiftUI
import UIKit

// MARK: - Pointer Mode
/// What moves the Mac's cursor while the pointer button is held
enum PointerMode: String, CaseIterable, Identifiable {
    case aim        // Point the phone, like a laser pointer
    case trackpad   // Slide the thumb across the screen

    static let storageKey = "pointerMode"

    var id: String { rawValue }
    var label: LocalizedStringKey { self == .aim ? "Aim" : "Trackpad" }
}

/// Moves the Mac's cursor while the pointer button is held.
///
/// - Aim: the phone's rotation drives the cursor (like a laser pointer).
/// - Trackpad: the thumb slides from the button across the screen.
/// - Quick tap: left click at the current cursor position, in either mode.
final class PointerController: ObservableObject {

    /// True while the pointer button is pressed
    @Published private(set) var isActive = false

    /// Where pointer messages go (set by the view that owns the connection)
    var send: ((PointerMessage) -> Void)?

    static let sensitivityKey = "pointerSensitivity"
    /// When on, holding the button also spotlights the cursor on the Mac
    static let spotlightKey = "pointerSpotlight"
    /// When on, the Mac pulls the cursor toward nearby buttons and links
    static let snapKey = "pointerSnap"

    // MARK: - Tuning
    private let updateInterval: TimeInterval = 1.0 / 100.0
    private let tapThreshold: TimeInterval = 0.18     // Shorter presses are clicks
    private let aimSlop: Double = 0.035               // Radians (2°) of turning that make a press a hold sooner
    private let baseGain: Double = 1800               // Points of cursor travel per radian
    private let deadzone: Double = 0.015              // rad/s, hides hand tremor
    private let smoothing: Double = 0.5               // 0 = raw, 1 = frozen

    // Trackpad mode
    private let trackpadTapThreshold: TimeInterval = 0.3   // A still press this short is a click
    private let trackpadSlop: CGFloat = 3                  // Points of travel before the cursor follows
    private let trackpadGain: Double = 1.5                 // Cursor points per point of slow thumb travel
    private let trackpadBoostSpeed: Double = 500           // Thumb speed (pt/s) that doubles the gain
    private let trackpadMaxBoost: Double = 2.5             // A fast swipe crosses the Mac's screen

    // MARK: - State
    private let motion = CMMotionManager()
    private var pressStart: Date?
    private var tracking = false
    private var spotlight = false
    private var snap = false
    private var snapStrength: SnapStrength = .medium
    private var lastSpotlightPing: TimeInterval = 0
    private var gain: Double = 1800
    private var mode: PointerMode = .aim
    private var sensitivity: Double = 1.0
    private var lastTranslation = CGSize.zero
    private var lastDragTime: Date?
    private var holdTimer: Timer?
    private var smoothedYaw: Double = 0
    private var smoothedPitch: Double = 0
    private var turnedYaw: Double = 0          // Since the press began
    private var turnedPitch: Double = 0
    private var pendingDX: Double = 0          // Travel too small to send yet
    private var pendingDY: Double = 0
    private var lastMotionTime: TimeInterval?
    private let haptics = Haptics.shared

    // MARK: - Button Events

    func pressBegan() {
        guard !isActive else { return }
        isActive = true
        pressStart = Date()
        tracking = false
        smoothedYaw = 0
        smoothedPitch = 0
        turnedYaw = 0
        turnedPitch = 0
        pendingDX = 0
        pendingDY = 0
        lastMotionTime = nil

        let defaults = UserDefaults.standard
        let stored = defaults.double(forKey: Self.sensitivityKey)
        sensitivity = stored > 0 ? stored : 1.0
        gain = baseGain * sensitivity
        // Both on unless the user turned them off
        spotlight = defaults.object(forKey: Self.spotlightKey) as? Bool ?? true
        snap = defaults.object(forKey: Self.snapKey) as? Bool ?? true
        snapStrength = SnapStrength(rawValue: defaults.string(forKey: SnapStrength.storageKey) ?? "") ?? .medium
        mode = PointerMode(rawValue: defaults.string(forKey: PointerMode.storageKey) ?? "") ?? .aim
        lastTranslation = .zero
        lastDragTime = nil

        haptics.prepare(.click)
        haptics.prepare(.engage)

        switch mode {
        case .aim:
            startMotion()
        case .trackpad:
            startHoldTimer()
        }
    }

    func pressEnded() {
        guard isActive else { return }
        isActive = false

        let held = pressStart.map { Date().timeIntervalSince($0) } ?? .infinity
        let isTap: Bool
        switch mode {
        case .aim: isTap = !tracking && held < tapThreshold
        case .trackpad: isTap = !tracking && held < trackpadTapThreshold
        }

        stopTracking()
        if isTap {
            send?(.click)
            haptics.play(.click)
        }
    }

    /// Stops tracking without clicking (view disappeared, app backgrounded)
    func cancel() {
        isActive = false
        stopTracking()
    }

    func didSnap() {
        guard isActive, tracking, snap else { return }
        haptics.play(.snap)
        haptics.prepare(.snap)
    }

    private func beginTracking() {
        if snap { haptics.prepare(.snap) }
        tracking = true
        lastSpotlightPing = ProcessInfo.processInfo.systemUptime
        haptics.play(.engage)
        // Every hold says which it wants, so turning the setting off reaches
        // the Mac too, and a Mac that just reconnected learns it. The strength
        // goes first; older receivers ignore it and keep Medium.
        if snap { send?(.snapStrength(snapStrength)) }
        send?(.snap(snap))
        if spotlight { send?(.spotlight(true)) }
    }

    private func stopTracking() {
        motion.stopDeviceMotionUpdates()
        holdTimer?.invalidate()
        holdTimer = nil
        pressStart = nil
        if tracking, spotlight { send?(.spotlight(false)) }
        tracking = false
    }

    // MARK: - Trackpad

    /// The thumb moved while holding the pointer button. `translation` is its
    /// total travel since the press began; ignored outside trackpad mode.
    func dragChanged(translation: CGSize, time: Date) {
        guard isActive, mode == .trackpad else { return }

        let dx = Double(translation.width - lastTranslation.width)
        let dy = Double(translation.height - lastTranslation.height)
        let elapsed = lastDragTime.map { time.timeIntervalSince($0) } ?? updateInterval
        lastTranslation = translation
        lastDragTime = time

        if !tracking {
            // A tap wobbles a little: wait for real travel, then start from
            // here so the cursor doesn't jump by the distance already covered.
            guard hypot(translation.width, translation.height) >= trackpadSlop else { return }
            beginTracking()
            return
        }

        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0 else { return }

        // Slow travel is precise; a quick swipe carries the cursor further
        let speed = distance / max(elapsed, 1.0 / 240.0)
        let boost = 1 + min(speed / trackpadBoostSpeed, trackpadMaxBoost)
        let scale = trackpadGain * sensitivity * boost
        send?(.move(dx: dx * scale, dy: dy * scale))
    }

    /// A resting thumb sends nothing, so in trackpad mode a timer does what the
    /// motion callback does in aim mode: turns a still hold into tracking, and
    /// keeps the Mac's spotlight alive between moves.
    private func startHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isActive else { return }
            if !self.tracking {
                self.beginTracking()
            } else if self.spotlight {
                self.send?(.spotlight(true))
            }
        }
    }

    // MARK: - Motion

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = updateInterval
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            self.handle(data)
        }
    }

    private func handle(_ data: CMDeviceMotion) {
        guard isActive, let start = pressStart else { return }

        let elapsed = lastMotionTime.map { min(max(data.timestamp - $0, 0.001), 0.05) } ?? updateInterval
        lastMotionTime = data.timestamp

        let w = data.rotationRate   // rad/s, device frame
        let g = data.gravity        // unit vector pointing down, device frame

        // Horizontal: rotation about the world's vertical axis, so it works
        // whether the phone is held flat like a remote or upright.
        let yawRate = w.x * g.x + w.y * g.y + w.z * g.z

        // Vertical: rotation about the horizontal axis perpendicular to the
        // phone's long edge (g × ŷ). Falls back to the device x-axis when the
        // phone points straight up/down and that axis is undefined.
        let lateral = (g.x * g.x + g.z * g.z).squareRoot()
        let pitchRate = lateral > 0.2 ? (-g.z * w.x + g.x * w.z) / lateral : w.x

        smoothedYaw = smoothedYaw * smoothing + yawRate * (1 - smoothing)
        smoothedPitch = smoothedPitch * smoothing + pitchRate * (1 - smoothing)

        if !tracking {
            // Ignore motion until the press is clearly a hold, so a tap-to-click
            // doesn't nudge the cursor off its target. A real turn says so
            // before the time is up; the cursor starts from there.
            turnedYaw += yawRate * elapsed
            turnedPitch += pitchRate * elapsed
            guard hypot(turnedYaw, turnedPitch) >= aimSlop
                    || Date().timeIntervalSince(start) >= tapThreshold else { return }
            beginTracking()
        }

        // Heartbeat twice a second: the Mac lifts the spotlight on its own if
        // these stop, so a dropped connection can't leave the screen dimmed.
        let now = ProcessInfo.processInfo.systemUptime
        if spotlight, now - lastSpotlightPing >= 0.5 {
            lastSpotlightPing = now
            send?(.spotlight(true))
        }

        let yaw = abs(smoothedYaw) > deadzone ? smoothedYaw : 0
        let pitch = abs(smoothedPitch) > deadzone ? smoothedPitch : 0

        // Turning right moves the cursor right; tilting up moves it up.
        pendingDX += yaw * elapsed * gain
        pendingDY -= pitch * elapsed * gain

        guard abs(pendingDX) >= 0.1 || abs(pendingDY) >= 0.1 else { return }
        send?(.move(dx: pendingDX, dy: pendingDY))
        pendingDX = 0
        pendingDY = 0
    }
}

// MARK: - Scroll Controller
/// Scrolls the Mac while the scroll button is held and the thumb slides away
/// from it. Content follows the thumb, as it does on the phone itself.
///
/// A double tap locks scrolling on: the whole screen then feeds the same press
/// and drag events, until another double tap or a still long press unlocks it.
final class ScrollController: ObservableObject {

    /// True while the scroll button (or the locked screen) is pressed
    @Published private(set) var isActive = false
    /// True while the whole screen scrolls
    @Published private(set) var isLocked = false
    /// True while a still press on the locked screen counts toward unlocking
    @Published private(set) var isUnlocking = false

    /// How long a still press takes to unlock
    static let unlockHold: TimeInterval = 0.7

    /// Where scroll messages go (set by the view that owns the connection)
    var send: ((PointerMessage) -> Void)?

    // MARK: - Tuning
    private let slop: CGFloat = 5            // Points of travel before scrolling starts
    private let gain: Double = 2.0           // Content points per point of slow thumb travel
    private let boostSpeed: Double = 500     // Thumb speed (pt/s) that doubles the gain
    private let maxBoost: Double = 3.0       // A flick covers a long page
    private let axisLock: Double = 0.5       // Travel this far off-axis is treated as wobble
    private let tapThreshold: TimeInterval = 0.25      // A still press this short is a tap
    private let doubleTapInterval: TimeInterval = 0.4  // From the end of one tap to the end of the next

    // MARK: - State
    private var engaged = false
    private var lastTranslation = CGSize.zero
    private var lastDragTime: Date?
    private var pressStart: Date?
    private var lastTap: Date?
    private var unlockTimer: Timer?
    private let haptics = Haptics.shared

    func pressBegan() {
        guard !isActive else { return }
        isActive = true
        engaged = false
        pressStart = Date()
        lastTranslation = .zero
        lastDragTime = nil
        haptics.prepare(.engage)

        if isLocked {
            haptics.prepare(.click)
            isUnlocking = true
            unlockTimer = Timer.scheduledTimer(withTimeInterval: Self.unlockHold, repeats: false) { [weak self] _ in
                guard let self, self.isActive, !self.engaged else { return }
                self.unlock()
            }
        }
    }

    func pressEnded() {
        guard isActive else { return }
        let now = Date()
        let isTap = !engaged && pressStart.map { now.timeIntervalSince($0) < tapThreshold } ?? false
        let previousTap = lastTap
        cancel()

        guard isTap else { return }
        if let previousTap, now.timeIntervalSince(previousTap) < doubleTapInterval {
            if isLocked { unlock() } else { lock() }
        } else {
            lastTap = now
        }
    }

    /// Ends the press without counting it as a tap (app interrupted)
    func cancel() {
        isActive = false
        lastTap = nil
        endUnlocking()
    }

    // MARK: - Lock

    func lock() {
        guard !isLocked else { return }
        cancel()
        isLocked = true
        haptics.play(.command)
    }

    /// `quietly` skips the haptic, for when the remote is going away
    func unlock(quietly: Bool = false) {
        cancel()
        guard isLocked else { return }
        isLocked = false
        if !quietly { haptics.play(.click) }
    }

    private func endUnlocking() {
        unlockTimer?.invalidate()
        unlockTimer = nil
        if isUnlocking { isUnlocking = false }
    }

    /// `translation` is the thumb's total travel since the press began
    func dragChanged(translation: CGSize, time: Date) {
        guard isActive else { return }

        var dx = Double(translation.width - lastTranslation.width)
        var dy = Double(translation.height - lastTranslation.height)
        let elapsed = lastDragTime.map { time.timeIntervalSince($0) } ?? 1.0 / 60.0
        lastTranslation = translation
        lastDragTime = time

        if !engaged {
            guard hypot(translation.width, translation.height) >= slop else { return }
            engaged = true
            endUnlocking()
            haptics.play(.engage)
            return
        }

        // A thumb never travels dead straight: keep a vertical scroll vertical
        if abs(dx) < abs(dy) * axisLock { dx = 0 }
        if abs(dy) < abs(dx) * axisLock { dy = 0 }

        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0 else { return }

        let speed = distance / max(elapsed, 1.0 / 240.0)
        let scale = gain * (1 + min(speed / boostSpeed, maxBoost))
        send?(.scroll(dx: dx * scale, dy: dy * scale))
    }
}
