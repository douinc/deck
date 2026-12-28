import Foundation
import WatchKit

/// The iPhone's timer on the wrist. Either side can start, pause and reset it.
/// Without the iPhone in reach the watch keeps time alone and tells it later.
class WatchTimer: ObservableObject {
    @Published private(set) var state = TimerState()

    /// Passes a change made here on to the iPhone
    var send: ((TimerState) -> Void)?

    private var ticker: Timer?
    private var lastElapsed: TimeInterval = 0

    func toggle() {
        state.toggle(at: Date())
        WKInterfaceDevice.current().play(state.isRunning ? .start : .stop)
        stateChanged()
        send?(state)
    }

    func reset() {
        state.reset(at: Date())
        WKInterfaceDevice.current().play(.notification)
        stateChanged()
        send?(state)
    }

    /// Takes over what the iPhone says, unless the change made here is newer
    func receive(_ remote: TimerState) {
        let now = Date()
        if state.changedAt > remote.changedAt, state.isRecent(at: now) {
            send?(state)
            return
        }
        guard remote != state, remote.isRecent(at: now) || !remote.isRunning else { return }
        state = remote
        stateChanged()
    }

    /// Stages a state for `marketing/capture.py` and layout work
    func preview(_ state: TimerState) {
        self.state = state
        stateChanged()
    }

    // MARK: - Alerts

    private func stateChanged() {
        lastElapsed = state.elapsed(at: Date())
        ticker?.invalidate()
        ticker = nil
        guard state.isRunning, state.limit != nil, state.alerts else { return }
        let ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
    }

    private func tick() {
        guard let limit = state.limit else { return }
        let previous = lastElapsed
        lastElapsed = state.elapsed(at: Date())
        switch TimerAlert.passed(from: previous, to: lastElapsed, limit: limit) {
        case .halfway: WKInterfaceDevice.current().play(.notification)
        case .timeUp: WKInterfaceDevice.current().play(.failure)
        case .overtime: WKInterfaceDevice.current().play(.retry)
        case nil: break
        }
    }
}
