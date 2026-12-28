import SwiftUI

// MARK: - Glance View
/// Always On: with the wrist down nobody can press a button, so the time takes
/// the whole screen, large enough to read from a distance.
struct WatchGlanceView: View {
    let timer: TimerState
    let isConnected: Bool
    /// The computer the iPhone controls, if known
    let macName: String?
    let date: Date
    let width: CGFloat

    var body: some View {
        VStack(spacing: 6) {
            if timer.isIdle {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: width * 0.17, weight: .medium))
                    .foregroundStyle(isConnected ? .white : .secondary)
                if isConnected, let macName {
                    Text(verbatim: macName)
                        .font(.system(size: width * 0.13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                Text(timer.text(at: date))
                    .font(.system(size: width * 0.3, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(timer.textColor(at: date))
            }

            if !timer.isIdle, let progress = timer.progress(at: date) {
                Capsule()
                    .fill(.white.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(TimerTint.color(progress: progress))
                            .frame(width: width * 0.8 * min(progress, 1))
                    }
                    .frame(width: width * 0.8, height: 5)
                    .padding(.bottom, 4)
            }

            WatchTimerCaption(timer: timer, isConnected: isConnected, date: date)
                .font(.system(size: 15, weight: .medium))
        }
    }
}

// MARK: - Timer Caption
/// The line under the time: a lost connection first, then when the talk ends
struct WatchTimerCaption: View {
    let timer: TimerState
    let isConnected: Bool
    let date: Date

    var body: some View {
        HStack(spacing: 4) {
            if !isConnected || timer.limit == nil {
                Circle()
                    .fill(isConnected ? Color.green : Color.red)
                    .frame(width: 6, height: 6)
            }
            text
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundColor(.secondary)
    }

    @ViewBuilder
    private var text: some View {
        if !isConnected {
            Text("Disconnected")
        } else if let limit = timer.limit {
            let minutes = Int(limit) / 60
            if timer.isOver(at: date) {
                Text("Over \(minutes) min")
            } else if let end = timer.endDate {
                Text("Ends \(Text(end, style: .time))")
            } else if timer.accumulated > 0 {
                Text("Paused · \(minutes) min")
            } else {
                Text("\(minutes) min limit")
            }
        } else {
            Text("Connected")
        }
    }
}
