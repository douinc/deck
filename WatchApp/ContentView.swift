import SwiftUI
import WatchKit

struct ContentView: View {
    @EnvironmentObject var connectionManager: WatchConnectionManager
    @EnvironmentObject var gestureManager: GestureManager
    @EnvironmentObject var timer: WatchTimer
    @Environment(\.isLuminanceReduced) var isLuminanceReduced
    @AppStorage("gestureMode") private var gestureMode = "doubleTap"
    @State private var showSettings = false
    @State private var crownOffset: Double = 0
    @State private var lastCrownDetent: Int = 0
    @AppStorage(ButtonColor.storageKey) private var nextButtonColor: ButtonColor = .blue
    @AppStorage("invertCrown") private var invertCrown = false
    @AppStorage("hasSeenWatchTips") private var hasSeenWatchTips = false
    @State private var showControlsAnyway = false

    private var isFlickMode: Bool { gestureMode == "flickWrist" }

    var body: some View {
        if Self.previewRemote {
            controls.onAppear {
                connectionManager.isConnectedToMac = true
                connectionManager.macName = "Studio"
                timer.preview(Self.previewTimer)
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

    /// `-previewElapsed <seconds>` and `-previewLimit <seconds>` run the timer
    private static var previewTimer: TimerState {
        let defaults = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("-previewIdle") { return TimerState() }
        var state = TimerState(accumulated: 462)
        if defaults.double(forKey: "previewLimit") > 0 {
            state = TimerState(startDate: .now, accumulated: defaults.double(forKey: "previewElapsed"),
                               limit: defaults.double(forKey: "previewLimit"))
        }
        return state
    }

    /// `-previewAlwaysOn` shows the dimmed screen, which simulators don't
    private static var previewAlwaysOn: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewAlwaysOn")
        #else
        false
        #endif
    }

    private var controls: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            GeometryReader { geometry in
                if isLuminanceReduced || Self.previewAlwaysOn {
                    WatchGlanceView(timer: timer.state, isConnected: connectionManager.isConnectedToMac,
                                    macName: connectionManager.macName,
                                    date: context.date, width: geometry.size.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isFlickMode {
                    flickModeLayout(geometry: geometry, date: context.date)
                } else {
                    doubleTapModeLayout(geometry: geometry, date: context.date)
                }
            }
        }
        // Out here, so lowering the wrist doesn't close it
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .environmentObject(gestureManager)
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
            .overlay {
                // Time left, around the button the eye goes to anyway
                if !timer.state.isIdle, let progress = timer.state.progress(at: date) {
                    Circle()
                        .trim(from: 0, to: progress >= 1 ? 1 : 1 - progress)
                        .stroke(TimerTint.color(progress: progress), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(-7)
                        .allowsHitTesting(false)
                }
            }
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

    private func timerView(date: Date) -> some View {
        VStack(spacing: 2) {
            if timer.state.isIdle {
                Label("Start", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(height: 24)
            } else {
                Text(timer.state.text(at: date))
                    .font(.system(size: 20, weight: .medium, design: .monospaced))
                    .foregroundColor(timerColor(at: date))
            }

            WatchTimerCaption(timer: timer.state, isConnected: connectionManager.isConnectedToMac, date: date)
                .font(.system(size: 10))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            timer.toggle()
        }
        .onLongPressGesture {
            timer.reset()
        }
    }

    private func timerColor(at date: Date) -> Color {
        if timer.state.limit != nil { return timer.state.textColor(at: date) }
        return timer.state.isRunning ? .green : .white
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
        .environmentObject(WatchTimer())
}
