import Foundation

// MARK: - Timer State
/// The presentation timer as the iPhone, its Live Activity and the watch share
/// it. Everything is measured from dates, so each of them can show the right
/// time without hearing from the others. The latest change wins.
struct TimerState: Codable, Hashable {
    /// When the current run began, nil while stopped
    var startDate: Date?
    /// Seconds on the clock before the current run
    var accumulated: TimeInterval = 0
    /// Presentation length in seconds, nil for no limit
    var limit: TimeInterval?
    /// Haptic Alerts in the iPhone's settings
    var alerts = true
    /// When a person last changed the timer
    var changedAt: Date = .distantPast

    /// Key in WatchConnectivity messages and contexts
    static let messageKey = "timer"

    var isRunning: Bool { startDate != nil }

    /// Nothing on the clock yet, so 00:00 would tell nobody anything
    var isIdle: Bool { !isRunning && accumulated == 0 }

    func elapsed(at date: Date) -> TimeInterval {
        guard let startDate else { return accumulated }
        return accumulated + max(0, date.timeIntervalSince(startDate))
    }

    func progress(at date: Date) -> Double? {
        guard let limit, limit > 0 else { return nil }
        return elapsed(at: date) / limit
    }

    func isOver(at date: Date) -> Bool { (progress(at: date) ?? 0) >= 1 }

    /// When the clock would have read zero, had it never been paused
    var zeroDate: Date? { startDate?.addingTimeInterval(-accumulated) }

    /// When a running timer reaches its limit
    var endDate: Date? {
        guard let limit else { return nil }
        return zeroDate?.addingTimeInterval(limit)
    }

    /// Time left with a limit, then the overrun with a plus; without one, the time so far
    func text(at date: Date) -> String {
        let elapsed = Int(elapsed(at: date))
        guard let limit else { return Self.format(elapsed) }
        let left = Int(limit) - elapsed
        return (left < 0 ? "+" : "") + Self.format(abs(left))
    }

    private static func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: Start, pause, reset

    mutating func toggle(at date: Date) {
        accumulated = elapsed(at: date)
        startDate = isRunning ? nil : date
        changedAt = date
    }

    mutating func reset(at date: Date) {
        startDate = nil
        accumulated = 0
        changedAt = date
    }

    // MARK: Between devices

    /// WatchConnectivity keeps the last message for days. A timer from an
    /// earlier talk must not come back.
    func isRecent(at date: Date) -> Bool { date.timeIntervalSince(changedAt) < 4 * 3600 }

    var encoded: Data? { try? JSONEncoder().encode(self) }

    static func decode(_ message: [String: Any]) -> TimerState? {
        (message[messageKey] as? Data).flatMap { try? JSONDecoder().decode(TimerState.self, from: $0) }
    }
}

// MARK: - Timer Alert
/// The moments worth a buzz. Shared so the wrist and the phone agree.
enum TimerAlert: Equatable {
    case halfway, timeUp, overtime

    /// Seconds between reminders after time is up
    static let overtimeInterval: TimeInterval = 30

    /// The alert passed between two readings of the clock, the latest if there
    /// were several (a device can sleep past one).
    static func passed(from previous: TimeInterval, to now: TimeInterval, limit: TimeInterval) -> TimerAlert? {
        func passed(_ mark: TimeInterval) -> Bool { previous < mark && now >= mark }
        if now > limit, previous >= limit {
            let latest = limit + ((now - limit) / overtimeInterval).rounded(.down) * overtimeInterval
            return latest > limit && passed(latest) ? .overtime : nil
        }
        if passed(limit) { return .timeUp }
        if passed(limit / 2) { return .halfway }
        return nil
    }
}
