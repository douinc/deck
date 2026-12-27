import SwiftUI

@main
struct DeckWatchApp: App {
    @StateObject private var connectionManager = WatchConnectionManager()
    @StateObject private var sessionManager = ExtendedSessionManager()
    @StateObject private var gestureManager = GestureManager()
    @StateObject private var timer = WatchTimer()
    @AppStorage("gestureMode") private var gestureMode = "doubleTap"
    @Environment(\.scenePhase) var scenePhase

    private var isFlickMode: Bool { gestureMode == "flickWrist" }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(connectionManager)
                .environmentObject(sessionManager)
                .environmentObject(gestureManager)
                .environmentObject(timer)
                .onAppear {
                    sessionManager.start()
                    wireGestureCallbacks()
                    wireTimer()
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        sessionManager.start()
                        if isFlickMode && gestureManager.autoToggleWithWrist {
                            gestureManager.start()
                        }
                    case .inactive:
                        if isFlickMode && gestureManager.autoToggleWithWrist {
                            gestureManager.stop()
                        }
                    case .background:
                        break
                    @unknown default:
                        break
                    }
                }
        }
    }

    private func wireTimer() {
        timer.send = { [weak connectionManager] in connectionManager?.sendTimer($0) }
        connectionManager.onTimer = { [weak timer] in timer?.receive($0) }
        connectionManager.refreshTimer()
    }

    private func wireGestureCallbacks() {
        gestureManager.onNextSlide = { [weak connectionManager] in
            connectionManager?.nextSlide()
        }
        gestureManager.onPreviousSlide = { [weak connectionManager] in
            connectionManager?.previousSlide()
        }
    }
}
