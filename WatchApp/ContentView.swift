import SwiftUI
import WatchKit

struct ContentView: View {
    @EnvironmentObject var connectionManager: WatchConnectionManager
    @EnvironmentObject var gestureManager: GestureManager
    @Environment(\.isLuminanceReduced) var isLuminanceReduced
    @AppStorage("gestureMode") private var gestureMode = "doubleTap"
    @State private var timerStartDate: Date?
    @State private var accumulatedTime: TimeInterval = 0
    @State private var timerRunning = false
    @State private var showSettings = false
    @State private var crownOffset: Double = 0
    @State private var lastCrownDetent: Int = 0
    @AppStorage(ButtonColor.storageKey) private var nextButtonColor: ButtonColor = .blue
    @AppStorage("invertCrown") private var invertCrown = false
    @AppStorage("hasSeenWatchTips") private var hasSeenWatchTips = false
    @State private var showControlsAnyway = false

    private var isFlickMode: Bool { gestureMode == "flickWrist" }

    private func elapsedTime(at date: Date) -> TimeInterval {
        if timerRunning, let start = timerStartDate {
            return accumulatedTime + date.timeIntervalSince(start)
        }
        return accumulatedTime
    }

    private func formattedTime(at date: Date) -> String {
        let total = Int(elapsedTime(at: date))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var body: some View {
        if Self.previewRemote {
            controls.onAppear {
                connectionManager.isConnectedToMac = true
                accumulatedTime = 462
            }
        } else if !hasSeenWatchTips {
            WatchTipsView { hasSeenWatchTips = true }
        } else if !connectionManager.isConnectedToMac && !showControlsAnyway {
            WatchConnectGuideView { showControlsAnyway = true }
        } else {
            controls
        }
    }

    /// Debug builds can open the controls as if connected (`-previewRemote`),
    /// for `marketing/capture.py`
    private static var previewRemote: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewRemote")
        #else
        false
        #endif
    }

    private var controls: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            GeometryReader { geometry in
                if isFlickMode {
                    flickModeLayout(geometry: geometry, date: context.date)
                } else {
                    doubleTapModeLayout(geometry: geometry, date: context.date)
                }
            }
        }
        .focusable()
        .digitalCrownRotation(
            $crownOffset,
            from: -10000.0,
            through: 10000.0,
            sensitivity: .medium,
            isContinuous: true
        )
        .onChange(of: crownOffset) { _, newValue in
            let detent = Int(newValue.rounded())
            guard detent != lastCrownDetent else { return }
            let isForward = invertCrown ? (detent < lastCrownDetent) : (detent > lastCrownDetent)
            WKInterfaceDevice.current().play(.click)
            if isForward {
                connectionManager.nextSlide()
            } else {
                connectionManager.previousSlide()
            }
            lastCrownDetent = detent
        }
    }

    // MARK: - Double Tap Mode Layout

    @ViewBuilder
    private func doubleTapModeLayout(geometry: GeometryProxy, date: Date) -> some View {
        VStack(spacing: 2) {
            Button(action: {
                WKInterfaceDevice.current().play(.directionUp)
                connectionManager.nextSlide()
            }) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 32, weight: .bold))
                    .frame(width: geometry.size.width * 0.45, height: geometry.size.width * 0.45)
            }
            .buttonStyle(.watchGlass(tint: nextButtonColor))
            .modifier(PrimaryGestureShortcut())

            Spacer()

            // Bottom row: Previous, Timer, Settings
            HStack(spacing: 8) {
                // Previous slide — small circular button
                Button(action: {
                    WKInterfaceDevice.current().play(.directionDown)
                    connectionManager.previousSlide()
                }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.watchGlass())

                Spacer()

                timerView(date: date)

                Spacer()

                settingsButton
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView()
                        .environmentObject(gestureManager)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    // MARK: - Flick Mode Layout

    @ViewBuilder
    private func flickModeLayout(geometry: GeometryProxy, date: Date) -> some View {
        VStack(spacing: 6) {
            flickSlideButton(.previous, systemImage: "chevron.left", height: geometry.size.height * 0.30) {
                WKInterfaceDevice.current().play(.directionDown)
                connectionManager.previousSlide()
            }
            .disabled(gestureManager.noGoingBack)
            .opacity(gestureManager.noGoingBack ? 0.3 : 1.0)

            // Timer + gesture toggle + settings row
            HStack(spacing: 4) {
                // Gesture toggle — tap or hardware double-tap to toggle
                Button {
                    gestureManager.toggle()
                    WKInterfaceDevice.current().play(gestureManager.isEnabled ? .stop : .start)
                } label: {
                    ZStack {
                        Image(systemName: gestureManager.isEnabled ? "hand.wave.fill" : "hand.wave")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(gestureManager.isEnabled ? .yellow : .secondary)

                        if gestureManager.isLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.orange)
                                .offset(x: 8, y: -8)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .background(
                        gestureManager.isLocked
                            ? Color.orange.opacity(0.3 * gestureManager.lockProgress)
                            : Color.yellow.opacity(gestureManager.isEnabled ? 0.2 : 0),
                        in: Circle()
                    )
                    .animation(.easeOut(duration: 0.2), value: gestureManager.isEnabled)
                    .animation(.linear(duration: 0.05), value: gestureManager.lockProgress)
                }
                .buttonStyle(.watchGlass())
                .modifier(PrimaryGestureShortcut())

                Spacer()

                timerView(date: date)

                Spacer()

                settingsButton
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack {
                    SettingsView()
                        .environmentObject(gestureManager)
                }
            }

            flickSlideButton(.next, systemImage: "chevron.right", height: geometry.size.height * 0.30) {
                WKInterfaceDevice.current().play(.directionUp)
                connectionManager.nextSlide()
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    /// Lights up yellow when a flick triggers it, fading as the gesture lock runs out
    private func flickSlideButton(_ gesture: GestureManager.DetectedGesture, systemImage: String, height: CGFloat,
                                  action: @escaping () -> Void) -> some View {
        let isTriggered = gestureManager.lastGesture == gesture
        let strength = gestureManager.gestureLockEnabled ? gestureManager.lockProgress : 1.0
        return Button(action: action) {
            ZStack {
                Image(systemName: systemImage)
                    .font(.system(size: 32, weight: .bold))

                if isTriggered {
                    Image(systemName: gestureManager.isLocked ? "lock.fill" : "hand.wave.fill")
                        .font(.system(size: 16))
                        .opacity(strength)
                        .offset(x: 40, y: -10)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Color.yellow.opacity(isTriggered ? 0.5 * strength : 0), in: Capsule())
            .animation(.easeOut(duration: 0.2), value: gestureManager.lastGesture)
            .animation(.linear(duration: 0.05), value: gestureManager.lockProgress)
        }
        .buttonStyle(.watchGlassCapsule(tint: gesture == .next ? nextButtonColor : nil))
    }

    // MARK: - Shared Components

    @ViewBuilder
    private func timerView(date: Date) -> some View {
        VStack(spacing: 2) {
            Text(formattedTime(at: date))
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .foregroundColor(timerRunning ? .green : .white)

            HStack(spacing: 4) {
                Circle()
                    .fill(connectionManager.isConnectedToMac ? Color.green : Color.red)
                    .frame(width: 6, height: 6)
                Text(connectionManager.isConnectedToMac ? "Connected" : "Disconnected")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .opacity(isLuminanceReduced ? 0.6 : 1.0)
        .onTapGesture {
            toggleTimer()
        }
        .onLongPressGesture {
            resetTimer()
        }
    }

    private var settingsButton: some View {
        Button {
            showSettings = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
                .frame(width: isFlickMode ? 30 : 36, height: isFlickMode ? 30 : 36)
        }
        .buttonStyle(.watchGlass())
    }

    // MARK: - Timer

    private func resetTimer() {
        timerStartDate = nil
        accumulatedTime = 0
        timerRunning = false
        WKInterfaceDevice.current().play(.notification)
    }

    private func toggleTimer() {
        if timerRunning {
            accumulatedTime = elapsedTime(at: Date())
            timerStartDate = nil
            timerRunning = false
            WKInterfaceDevice.current().play(.stop)
        } else {
            timerStartDate = Date()
            timerRunning = true
            WKInterfaceDevice.current().play(.start)
        }
    }
}

/// Applies `.handGestureShortcut(.primaryAction)` on watchOS 11+, which maps
/// the hardware double-tap gesture to this button. On watchOS 10 the button
/// remains tap-only; the modifier is a no-op.
private struct PrimaryGestureShortcut: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 11.0, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(WatchConnectionManager())
        .environmentObject(GestureManager())
}
