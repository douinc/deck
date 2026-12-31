import SwiftUI

/// The card beside the dock: which computer has the keyboard, and the way back.
struct ControlStatusView: View {
    @ObservedObject var service: RemoteControlService
    let hovered: RemoteComputer?

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .dockGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .fixedSize()
            .padding(ComputerDockController.cardMargin)
    }

    @ViewBuilder
    private var content: some View {
        if let computer = service.activeComputer, service.isLive {
            live(computer)
        } else if let computer = service.activeComputer {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Connecting to \(computer.name)…").font(.headline)
            }
        } else if let notice = service.notice {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                noticeText(notice)
                    .frame(width: 270, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
        } else if let hovered {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: hovered.name).font(.headline)
                    if service.nearby[hovered.receiver] == nil {
                        Text("Not nearby").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let index = service.computers.firstIndex(of: hovered), index < 9 {
                    KeyCap(text: "⌃⌥\(index + 1)")
                }
            }
        }
    }

    private func live(_ computer: RemoteComputer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ComputerIcon(computer: computer, size: 30)
                Text("Controlling \(computer.name)").font(.headline)
                Spacer(minLength: 16)
                HStack(spacing: 4) {
                    modifier("⌃", .control)
                    modifier("⌥", .option)
                    modifier("⇧", .shift)
                    modifier("⌘", .command)
                }
                ConfirmationDot(count: service.confirmed, color: computer.tint.color)
            }
            HStack(spacing: 8) {
                ReturnTaps(count: service.returnTaps, color: computer.tint.color)
                Text("Tap shift 5 times to return to your Mac")
                    .font(.subheadline.weight(.medium))
            }
        }
    }

    private func modifier(_ symbol: String, _ modifier: KeyboardMessage.Modifiers) -> some View {
        Text(verbatim: symbol)
            .font(.system(size: 13, weight: .semibold))
            .opacity(service.modifiers.contains(modifier) ? 1 : 0.2)
    }

    private func noticeText(_ notice: RemoteControlService.Notice) -> Text {
        switch notice {
        case .lost(let name): return Text("Lost \(name). You're back on your Mac.")
        case .noAnswer(let name): return Text("\(name) didn't answer. Try again.")
        case .notNearby(let name): return Text("\(name) isn't nearby.")
        case .pluggedInHere: return Text("A Deck USB receiver is plugged into this Mac. Plug it into the other computer.")
        case .needsPermission: return Text("Allow Deck in Accessibility settings to control another computer.")
        case .bluetoothOff: return Text("Turn on Bluetooth to control another computer.")
        }
    }
}

private struct KeyCap: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// A Shift key and a dot for each tap, filled as they are made.
private struct ReturnTaps: View {
    let count: Int
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            KeyCap(text: "⇧")
            HStack(spacing: 4) {
                ForEach(0..<RemoteInputCapture.tapsToReturn, id: \.self) { index in
                    Circle()
                        .fill(index < count ? AnyShapeStyle(color) : AnyShapeStyle(.primary.opacity(0.18)))
                        .frame(width: 8, height: 8)
                        .scaleEffect(index < count ? 1.2 : 1)
                }
            }
            .animation(.snappy(duration: 0.15), value: count)
        }
    }
}

/// Lights up each time the receiver confirms a key or click.
private struct ConfirmationDot: View {
    let count: Int
    let color: Color

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 9, height: 9)
            .phaseAnimator([false, true], trigger: count) { dot, lit in
                dot.opacity(lit ? 1 : 0.35).scaleEffect(lit ? 1.4 : 1)
            } animation: { lit in
                lit ? .easeOut(duration: 0.05) : .easeOut(duration: 0.3)
            }
    }
}

/// A frame of light around the whole screen while its keyboard is elsewhere.
struct ScreenGlowView: View {
    let color: Color

    var body: some View {
        ZStack {
            Rectangle().strokeBorder(color, lineWidth: 14).blur(radius: 14)
            Rectangle().strokeBorder(color.opacity(0.9), lineWidth: 3)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
