import Foundation
import SwiftUI
import CoreHaptics

// MARK: - Timer Configuration
struct TimerConfig: Equatable {
    var vibrationInterval: TimeInterval  // Seconds between vibrations
    var totalDuration: TimeInterval?     // Optional: total presentation time (for halfway/end alerts)
    var isEnabled: Bool = true
    
    static let presets: [(name: String, interval: TimeInterval)] = [
        (String(localized: "30 sec"), 30),
        (minutes(1), 60),
        (minutes(2), 120),
        (minutes(5), 300),
        (minutes(10), 600),
    ]
    
    static let durationPresets: [(name: String, duration: TimeInterval?)] = [
        (String(localized: "No limit"), nil),
        (minutes(5), 300),
        (minutes(10), 600),
        (minutes(15), 900),
        (minutes(20), 1200),
        (minutes(30), 1800),
        (minutes(45), 2700),
        (minutes(60), 3600),
        (minutes(90), 5400),
    ]

    private static func minutes(_ count: Int) -> String { String(localized: "\(count) min") }
}

// MARK: - Presentation Timer
class PresentationTimer: ObservableObject {
    static let shared = PresentationTimer()

    /// Told about every change, to pass it on to the Live Activity and the watch
    var onChange: ((TimerState) -> Void)?
    
    // MARK: - Published Properties
    @Published var elapsedTime: TimeInterval = 0
    @Published var isRunning = false
    @Published var config = TimerConfig(vibrationInterval: 60, totalDuration: nil) {
        didSet { if config != oldValue && !isAdopting { changed() } }
    }
    @Published var lastVibratedAt: TimeInterval = 0
    
    // MARK: - Private Properties
    private var timer: Timer?
    private var hapticEngine: CHHapticEngine?
    private let impactGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private let notificationGenerator = UINotificationFeedbackGenerator()
    
    // MARK: - Computed Properties
    var formattedTime: String {
        let minutes = Int(elapsedTime) / 60
        let seconds = Int(elapsedTime) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
    
    var remainingTime: TimeInterval? {
        guard let total = config.totalDuration else { return nil }
        return max(0, total - elapsedTime)
    }
    
    var formattedRemainingTime: String? {
        guard let remaining = remainingTime else { return nil }
        let minutes = Int(remaining) / 60
        let seconds = Int(remaining) % 60
        return String(format: "-%02d:%02d", minutes, seconds)
    }
    
    var progress: Double? {
        guard let total = config.totalDuration, total > 0 else { return nil }
        return min(1.0, elapsedTime / total)
    }
    
    // MARK: - Initialization
    init() {
        setupHaptics()
        impactGenerator.prepare()
        notificationGenerator.prepare()
    }
    
    // MARK: - Haptic Setup
    private func setupHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        
        do {
            hapticEngine = try CHHapticEngine()
            try hapticEngine?.start()
            
            // Handle engine reset
            hapticEngine?.resetHandler = { [weak self] in
                do {
                    try self?.hapticEngine?.start()
                } catch {
                    print("Failed to restart haptic engine: \(error)")
                }
            }
        } catch {
            print("Failed to create haptic engine: \(error)")
        }
    }
    
    // MARK: - Timer Controls
    /// The date when the current timer run started, and the time already on the
    /// clock then. Elapsed time is measured from these rather than by counting
    /// ticks, so it stays right over a long session and after the screen slept.
    private var timerStartDate: Date?
    private var elapsedAtStart: TimeInterval = 0
    /// When a person last changed the timer, here or on the watch
    private var changedAt = Date.distantPast
    private var isAdopting = false

    func start() {
        guard !isRunning else { return }

        isRunning = true
        lastVibratedAt = elapsedTime
        timerStartDate = Date()
        elapsedAtStart = elapsedTime
        startTicking()
        changed()
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }

        // Keep timer running in background
        RunLoop.current.add(timer!, forMode: .common)
    }

    func pause() {
        elapsedTime = measuredTime
        isRunning = false
        timerStartDate = nil
        timer?.invalidate()
        timer = nil
        changed()
    }

    func reset() {
        pause()
        elapsedTime = 0
        lastVibratedAt = 0
        changed()
    }

    private var measuredTime: TimeInterval {
        guard let timerStartDate else { return elapsedTime }
        // Never backwards, even if the phone's clock is set back mid-talk
        return max(elapsedTime, elapsedAtStart + Date().timeIntervalSince(timerStartDate).rounded(.down))
    }

    // MARK: - Live Activity and Watch

    var state: TimerState {
        TimerState(startDate: timerStartDate,
                   // Paired with startDate: what was on the clock when this run began
                   accumulated: timerStartDate == nil ? elapsedTime : elapsedAtStart,
                   limit: config.totalDuration, alerts: config.isEnabled, changedAt: changedAt)
    }

    private func changed() {
        changedAt = Date()
        onChange?(state)
    }

    /// Takes over a start, pause or reset made on the watch, or tells the watch
    /// about a newer one made here.
    func receive(_ remote: TimerState) {
        if remote.changedAt == changedAt { return }
        guard remote.changedAt > changedAt, remote.isRecent(at: Date()) else {
            onChange?(state)
            return
        }
        // The limit and the alerts are set here. Only a freshly opened app
        // takes them from the watch, which still knows the talk in progress.
        if changedAt == .distantPast {
            isAdopting = true
            config.totalDuration = remote.limit
            isAdopting = false
        }
        changedAt = remote.changedAt
        timerStartDate = remote.startDate
        elapsedAtStart = remote.accumulated
        elapsedTime = remote.elapsed(at: Date()).rounded(.down)
        lastVibratedAt = elapsedTime
        isRunning = remote.isRunning
        if isRunning {
            startTicking()
        } else {
            timer?.invalidate()
            timer = nil
        }
        onChange?(state)
    }
    
    func toggle() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }
    
    // MARK: - Tick Handler
    private func tick() {
        let previous = elapsedTime
        let now = measuredTime
        guard now > previous else { return }
        elapsedTime = now

        // The Live Activity changes color at these marks, when Deck is awake for them
        if let total = config.totalDuration,
           [0.75, 0.9, 1].contains(where: { previous < total * $0 && now >= total * $0 }) {
            LiveActivityManager.shared.update(state)
        }

        guard config.isEnabled else { return }

        // Check for interval vibration
        let intervals = ((now - lastVibratedAt) / config.vibrationInterval).rounded(.down)
        if intervals >= 1 {
            triggerIntervalVibration()
            lastVibratedAt += intervals * config.vibrationInterval
        }

        // Check for special milestones
        if let total = config.totalDuration {
            switch TimerAlert.passed(from: previous, to: now, limit: total) {
            case .halfway: triggerHalfwayVibration()
            case .timeUp: triggerEndVibration()
            case .overtime: triggerOvertimeVibration()
            case nil: break
            }
        }
    }

    // MARK: - Vibration Patterns
    
    /// Single pulse for regular interval
    func triggerIntervalVibration() {
        playHapticPattern(intensity: 0.7, sharpness: 0.5, count: 1)
        print("⏱️ Interval vibration at \(formattedTime)")
    }
    
    /// Triple pulse for halfway point
    private func triggerHalfwayVibration() {
        playHapticPattern(intensity: 0.8, sharpness: 0.6, count: 3, interval: 0.15)
        print("⏱️ Halfway vibration at \(formattedTime)")
    }
    
    /// Long continuous vibration for end
    private func triggerEndVibration() {
        playLongVibration(duration: 1.0)
        notificationGenerator.notificationOccurred(.warning)
        print("⏱️ End vibration at \(formattedTime)")
    }
    
    /// Double pulse for overtime
    private func triggerOvertimeVibration() {
        playHapticPattern(intensity: 1.0, sharpness: 1.0, count: 2, interval: 0.1)
        print("⏱️ Overtime vibration at \(formattedTime)")
    }
    
    // MARK: - Haptic Playback
    
    private func playHapticPattern(intensity: Float, sharpness: Float, count: Int, interval: TimeInterval = 0.2) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = hapticEngine else {
            // Fallback to basic haptics
            for i in 0..<count {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * interval) {
                    self.impactGenerator.impactOccurred(intensity: CGFloat(intensity))
                }
            }
            return
        }
        
        var events: [CHHapticEvent] = []
        
        for i in 0..<count {
            let time = TimeInterval(i) * interval
            let event = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
                ],
                relativeTime: time
            )
            events.append(event)
        }
        
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            print("Failed to play haptic pattern: \(error)")
            impactGenerator.impactOccurred()
        }
    }
    
    private func playLongVibration(duration: TimeInterval) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = hapticEngine else {
            notificationGenerator.notificationOccurred(.error)
            return
        }
        
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
            ],
            relativeTime: 0,
            duration: duration
        )
        
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            print("Failed to play long vibration: \(error)")
            notificationGenerator.notificationOccurred(.error)
        }
    }
    
    // MARK: - Manual Test
    func testVibration() {
        triggerIntervalVibration()
    }
}
