import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct PresentationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PresentationAttributes.self) { context in
            ActivityContentView(macName: context.attributes.macName, state: context.state)
                .activityBackgroundTint(.black.opacity(0.7))
        } dynamicIsland: { context in
            let state = context.state
            let color = state.timer.textColor(at: .now)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SlideButton(forward: false, isConnected: state.isConnected)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SlideButton(forward: true, isConnected: state.isConnected)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        if state.timer.isIdle {
                            ComputerName(name: context.attributes.macName, size: 20)
                        } else {
                            TimerClock(timer: state.timer)
                                .font(.system(size: 34, weight: .light, design: .rounded))
                                .foregroundStyle(color)
                                .multilineTextAlignment(.center)
                        }
                        ActivityCaption(state: state)
                            .font(.caption2)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if state.timer.isIdle {
                        StartButton()
                    } else {
                        HStack(spacing: 12) {
                            TimerButton(isRunning: state.timer.isRunning, diameter: 32)
                            TimerBar(timer: state.timer)
                        }
                    }
                }
            } compactLeading: {
                TimerRing(state: state)
            } compactTrailing: {
                if state.timer.isIdle {
                    Circle()
                        .fill(state.isConnected ? .green : TimerTint.over)
                        .frame(width: 8, height: 8)
                } else {
                    TimerClock(timer: state.timer)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(color)
                        .multilineTextAlignment(.trailing)
                        // A running clock asks for far more width than it needs
                        .frame(width: 48, alignment: .trailing)
                }
            } minimal: {
                TimerRing(state: state)
            }
            .keylineTint(state.timer.color(at: .now))
        }
        // Its own layout in the Apple Watch's Smart Stack
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Lock Screen and Smart Stack

private struct ActivityContentView: View {
    @Environment(\.activityFamily) private var family
    let macName: String
    let state: PresentationAttributes.ContentState

    var body: some View {
        switch family {
        case .small:
            VStack(alignment: .leading, spacing: 4) {
                if state.timer.isIdle {
                    ComputerName(name: macName, size: 20)
                } else {
                    clock(size: 32)
                }
                ActivityCaption(state: state)
                    .font(.caption2)
                TimerBar(timer: state.timer)
            }
            .padding(10)
        default:
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    if !state.timer.isIdle {
                        TimerButton(isRunning: state.timer.isRunning, diameter: 44)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if state.timer.isIdle {
                            ComputerName(name: macName, size: 22)
                        } else {
                            clock(size: 40)
                        }
                        ActivityCaption(state: state, macName: macName)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SlideButton(forward: false, isConnected: state.isConnected)
                    SlideButton(forward: true, isConnected: state.isConnected)
                }
                if state.timer.isIdle {
                    StartButton()
                } else {
                    TimerBar(timer: state.timer)
                }
            }
            .padding(16)
        }
    }

    private func clock(size: CGFloat) -> some View {
        TimerClock(timer: state.timer)
            .font(.system(size: size, weight: .light, design: .rounded))
            .foregroundStyle(state.timer.textColor(at: .now))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Parts

/// Time left, or the time so far without a limit. iOS counts it by itself;
/// Deck is usually asleep.
private struct TimerClock: View {
    let timer: TimerState

    var body: some View {
        clock
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private var clock: Text {
        guard let zero = timer.zeroDate else { return Text(verbatim: timer.text(at: .now)) }
        let day: TimeInterval = 24 * 3600
        guard let end = timer.endDate else {
            return Text(timerInterval: zero...zero.addingTimeInterval(day), countsDown: false, showsHours: false)
        }
        if end > .now {
            return Text(timerInterval: zero...end, countsDown: true, showsHours: false)
        }
        return Text(verbatim: "+")
            + Text(timerInterval: end...end.addingTimeInterval(day), countsDown: false, showsHours: false)
    }
}

/// When the talk ends, or what else matters more
private struct ActivityCaption: View {
    let state: PresentationAttributes.ContentState
    var macName: String?

    var body: some View {
        Group {
            if !state.isConnected {
                Text("Disconnected").foregroundStyle(TimerTint.over)
            } else if state.timer.isIdle && state.timer.limit == nil {
                Text("Connected")
            } else if let limit = state.timer.limit {
                let minutes = Int(limit) / 60
                if state.timer.isOver(at: .now) {
                    Text("Over \(minutes) min")
                } else if let end = state.timer.endDate {
                    Text("Ends \(Text(end, style: .time))")
                } else if state.timer.accumulated > 0 {
                    Text("Paused · \(minutes) min")
                } else {
                    Text("\(minutes) min limit")
                }
            } else if !state.timer.isRunning && state.timer.accumulated > 0 {
                Text("Paused")
            } else if let macName {
                Text(verbatim: macName)
            } else {
                Text("No limit")
            }
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// What the remote controls, in place of a clock that hasn't started
private struct ComputerName: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Text(verbatim: name)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// How much of the time is used. Nothing without a limit or before the start.
private struct TimerBar: View {
    let timer: TimerState

    var body: some View {
        if !timer.isIdle, let progress = timer.progress(at: .now) {
            Group {
                if let zero = timer.zeroDate, let end = timer.endDate, end > .now {
                    ProgressView(timerInterval: zero...end, countsDown: false) { } currentValueLabel: { }
                } else {
                    ProgressView(value: min(progress, 1))
                }
            }
            .progressViewStyle(.linear)
            .tint(timer.color(at: .now))
        }
    }
}

/// The same in the Dynamic Island, where there is only room for a ring
private struct TimerRing: View {
    let state: PresentationAttributes.ContentState

    var body: some View {
        let timer = state.timer
        Group {
            if !state.isConnected {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(TimerTint.over)
            } else if timer.isIdle {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
            } else if let progress = timer.progress(at: .now) {
                if let zero = timer.zeroDate, let end = timer.endDate, end > .now {
                    ProgressView(timerInterval: zero...end, countsDown: true) { } currentValueLabel: { }
                        .progressViewStyle(.circular)
                } else {
                    ProgressView(value: timer.isOver(at: .now) ? 1 : 1 - progress)
                        .progressViewStyle(.circular)
                }
            } else {
                Image(systemName: timer.isRunning ? "timer" : "pause.fill")
                    .foregroundStyle(TimerTint.onTrack)
            }
        }
        .tint(timer.color(at: .now))
        .frame(width: 22, height: 22)
    }
}

/// A button's round background. In Always On the first tap only wakes the
/// screen, so there the button keeps its place but is just a faint symbol.
private struct ActivityButtonCircle: ViewModifier {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let diameter: CGFloat
    var isProminent = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isLuminanceReduced ? .white.opacity(0.3) : isProminent ? .black : .white)
            .frame(width: diameter, height: diameter)
            .background(.white.opacity(isLuminanceReduced ? 0 : isProminent ? 0.94 : 0.16), in: Circle())
    }
}

private struct SlideButton: View {
    let forward: Bool
    let isConnected: Bool

    var body: some View {
        Group {
            if forward {
                Button(intent: NextSlideIntent()) { label("chevron.right") }
                    .accessibilityLabel(Text("Next"))
            } else {
                Button(intent: PreviousSlideIntent()) { label("chevron.left") }
                    .accessibilityLabel(Text("Previous"))
            }
        }
        .buttonStyle(.plain)
        // Still works: pressing it reconnects first
        .opacity(isConnected ? 1 : 0.5)
    }

    private func label(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .semibold))
            .modifier(ActivityButtonCircle(diameter: 52, isProminent: forward))
    }
}

private struct StartButton: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        Button(intent: ToggleTimerIntent()) {
            Label("Start timer", systemImage: "play.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isLuminanceReduced ? .white.opacity(0.3) : TimerTint.onTrack)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(TimerTint.onTrack.opacity(isLuminanceReduced ? 0 : 0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct TimerButton: View {
    let isRunning: Bool
    let diameter: CGFloat

    var body: some View {
        Button(intent: ToggleTimerIntent()) {
            Image(systemName: isRunning ? "pause.fill" : "play.fill")
                .font(.system(size: diameter * 0.36, weight: .semibold))
                .modifier(ActivityButtonCircle(diameter: diameter))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRunning ? Text("Pause timer") : Text("Start timer"))
    }
}
