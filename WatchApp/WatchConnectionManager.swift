import Foundation
import WatchConnectivity
import Combine

class WatchConnectionManager: NSObject, ObservableObject {

    // MARK: - Published Properties
    @Published var isReachable = false
    @Published var isConnectedToMac = false
    @Published var macName: String?

    /// The timer in what the iPhone sends
    var onTimer: ((TimerState) -> Void)?

    // MARK: - Private Properties
    private var session: WCSession?
    private var pendingCommand: String?
    private var retryTimer: Timer?
    private let maxRetries = 3
    private var retryCount = 0

    // MARK: - Initialization
    override init() {
        super.init()

        if WCSession.isSupported() {
            session = WCSession.default
            session?.delegate = self
            session?.activate()
        }
    }

    // MARK: - Send Commands
    func sendCommand(_ command: String) {
        guard let session = session, session.activationState == .activated else {
            print("⌚ WCSession not activated")
            return
        }

        let message = ["command": command]

        if session.isReachable {
            // iPhone is reachable - send immediately
            session.sendMessage(message, replyHandler: { reply in
                DispatchQueue.main.async {
                    if let connected = reply["connectedToMac"] as? Bool {
                        self.isConnectedToMac = connected
                    }
                    print("⌚ Command sent successfully: \(command)")
                }
                self.clearPendingCommand()
            }, errorHandler: { error in
                print("⌚ sendMessage failed: \(error.localizedDescription)")
                self.queueRetry(command: command)
            })
        } else {
            // iPhone not reachable - queue for retry
            print("⌚ iPhone not reachable, queuing command")
            queueRetry(command: command)
        }
    }

    /// Tells the iPhone about a start, pause or reset made here. Out of reach,
    /// it gets the latest one when it's back.
    func sendTimer(_ timer: TimerState) {
        guard let session, session.activationState == .activated, let data = timer.encoded else { return }
        let message: [String: Any] = [TimerState.messageKey: data]
        guard session.isReachable else {
            try? session.updateApplicationContext(message)
            return
        }
        session.sendMessage(message, replyHandler: { [weak self] in self?.receive($0) }, errorHandler: { error in
            print("⌚ Timer not sent: \(error.localizedDescription)")
            try? session.updateApplicationContext(message)
        })
    }

    /// Reads the iPhone's last status again, in case it came before anyone listened
    func refreshTimer() {
        guard let session, session.activationState == .activated else { return }
        receive(session.receivedApplicationContext)
    }

    private func receive(_ message: [String: Any]) {
        DispatchQueue.main.async {
            if let connected = message["connectedToMac"] as? Bool {
                self.isConnectedToMac = connected
            }
            if let name = message["macName"] as? String {
                self.macName = name
            }
            if let timer = TimerState.decode(message) {
                self.onTimer?(timer)
            }
        }
    }

    // MARK: - Retry Logic
    private func queueRetry(command: String) {
        pendingCommand = command
        retryCount = 0
        scheduleRetry()
    }

    private func scheduleRetry() {
        retryTimer?.invalidate()

        guard retryCount < maxRetries else {
            print("⌚ Max retries reached, giving up")
            clearPendingCommand()
            return
        }

        retryTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            self?.attemptRetry()
        }
    }

    private func attemptRetry() {
        guard let command = pendingCommand,
              let session = session,
              session.isReachable else {
            retryCount += 1
            scheduleRetry()
            return
        }

        let message = ["command": command]
        session.sendMessage(message, replyHandler: { reply in
            DispatchQueue.main.async {
                if let connected = reply["connectedToMac"] as? Bool {
                    self.isConnectedToMac = connected
                }
            }
            self.clearPendingCommand()
            print("⌚ Retry successful: \(command)")
        }, errorHandler: { [weak self] error in
            print("⌚ Retry failed: \(error.localizedDescription)")
            self?.retryCount += 1
            self?.scheduleRetry()
        })
    }

    private func clearPendingCommand() {
        pendingCommand = nil
        retryTimer?.invalidate()
        retryTimer = nil
        retryCount = 0
    }

    // MARK: - Convenience Methods
    func nextSlide() {
        sendCommand("next")
    }

    func previousSlide() {
        sendCommand("previous")
    }
}

// MARK: - WCSessionDelegate
extension WatchConnectionManager: WCSessionDelegate {

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        // Pick up the last status the iPhone sent, so a freshly launched watch
        // app doesn't wrongly show "not connected" until the next update.
        receive(session.receivedApplicationContext)
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
        }

        if let error = error {
            print("⌚ WCSession activation failed: \(error.localizedDescription)")
        } else {
            print("⌚ WCSession activated: \(activationState.rawValue)")
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
            print("⌚ Reachability changed: \(session.isReachable)")
        }

        // Retry pending command if we just became reachable
        if session.isReachable, pendingCommand != nil {
            attemptRetry()
        }
    }

    // Receive status updates from iPhone
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }
}
