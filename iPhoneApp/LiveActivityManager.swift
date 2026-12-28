import ActivityKit
import Foundation

/// Keeps the Live Activity in step with the timer and the connection.
class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<PresentationAttributes>?
    private var timer = TimerState()
    private var isConnected = false
    /// Updates run one after another, so an older state can't arrive last
    private var lastUpdate: Task<Void, Never>?

    private init() {
        // Left over from a run of the app that was closed; nothing updates them
        for old in Activity<PresentationAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: - Connection

    /// Shows the activity, or brings back the one still there after a short drop
    func connected(to macName: String) {
        isConnected = true
        if let activity, activity.activityState == .active || activity.activityState == .stale,
           activity.attributes.macName == macName {
            push()
            return
        }

        end()
        isConnected = true
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("🔴 Live Activities not enabled")
            return
        }
        do {
            activity = try Activity.request(
                attributes: PresentationAttributes(macName: macName),
                content: content,
                pushType: nil
            )
            print("🟢 Live Activity started")
        } catch {
            print("❌ Failed to start Live Activity: \(error)")
        }
    }

    /// The link dropped on its own. The activity stays: the timer goes on, and
    /// iOS drops the link whenever a locked phone puts Deck to sleep.
    func connectionLost() {
        guard isConnected else { return }
        isConnected = false
        push()
    }

    /// The app is open and still not connected: only a running timer is worth keeping
    func endIfIdle() {
        if !isConnected && !timer.isRunning { end() }
    }

    func end() {
        isConnected = false
        guard let activity else { return }
        self.activity = nil
        let previous = lastUpdate
        lastUpdate = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
            print("🔴 Live Activity ended")
        }
    }

    // MARK: - Timer

    func update(_ timer: TimerState) {
        self.timer = timer
        push()
    }

    private var content: ActivityContent<PresentationAttributes.ContentState> {
        // Deck is usually asleep when time runs out. Going stale makes iOS draw
        // the activity once more then, which turns it to overtime.
        let end = timer.endDate.flatMap { $0 > Date() ? $0 : nil }
        return .init(state: .init(timer: timer, isConnected: isConnected), staleDate: end)
    }

    private func push() {
        guard let activity else { return }
        let content = content
        let previous = lastUpdate
        lastUpdate = Task {
            await previous?.value
            await activity.update(content)
        }
    }
}
