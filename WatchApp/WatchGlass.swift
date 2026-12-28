import SwiftUI

// MARK: - Button Color
/// The color of the Next button, chosen in Settings. Yellow is left out: it
/// says a flick was recognized.
enum ButtonColor: String, CaseIterable, Identifiable {
    case blue, green, orange, pink, purple, white

    static let storageKey = "nextButtonColor"

    var id: Self { self }

    var color: Color {
        switch self {
        case .blue: .blue
        case .green: .green
        case .orange: .orange
        case .pink: .pink
        case .purple: .purple
        case .white: .white
        }
    }

    /// Readable on top of `color`
    var symbolColor: Color { self == .white ? .black : .white }

    var name: LocalizedStringKey {
        switch self {
        case .blue: "Blue"
        case .green: "Green"
        case .orange: "Orange"
        case .pink: "Pink"
        case .purple: "Purple"
        case .white: "White"
        }
    }
}

// MARK: - Glass Button Style
/// Liquid Glass on watchOS 26. Earlier versions get a drawn lookalike: a
/// lightly shaded fill with a bright rim.
struct WatchGlassButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    /// Clear glass without one
    var tint: ButtonColor?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(shape)
            .modifier(WatchGlass(shape: shape, tint: tint?.color, symbolColor: tint?.symbolColor ?? .white,
                                 isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == WatchGlassButtonStyle<Circle> {
    static func watchGlass(tint: ButtonColor? = nil) -> Self { .init(shape: Circle(), tint: tint) }
}

extension ButtonStyle where Self == WatchGlassButtonStyle<Capsule> {
    static func watchGlassCapsule(tint: ButtonColor? = nil) -> Self { .init(shape: Capsule(), tint: tint) }
}

private struct WatchGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let shape: S
    let tint: Color?
    let symbolColor: Color
    let isPressed: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isLuminanceReduced {
            // Always On: only an outline, dark enough for a stage
            content
                .foregroundStyle(.white)
                .background((tint ?? .white).opacity(0.12), in: shape)
                .overlay(shape.strokeBorder((tint ?? .white).opacity(0.35), lineWidth: 1))
        } else if #available(watchOS 26.0, *) {
            content
                .foregroundStyle(symbolColor)
                .glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            content
                .foregroundStyle(symbolColor)
                .background { drawnGlass }
                .scaleEffect(isPressed ? 0.94 : 1)
                .brightness(isPressed ? 0.1 : 0)
                .animation(.easeOut(duration: 0.12), value: isPressed)
        }
    }

    private var drawnGlass: some View {
        let color = tint ?? .white
        return shape
            .fill(LinearGradient(colors: [color.opacity(tint == nil ? 0.18 : 1),
                                          color.opacity(tint == nil ? 0.12 : 0.85)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08),
                                                                .white.opacity(0.25)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1))
    }
}

// MARK: - Text Buttons
extension View {
    /// The system's button with a title, in glass where there is one
    @ViewBuilder
    func watchGlassTextButton(prominent: Bool = false) -> some View {
        if #available(watchOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent).tint(.blue)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent).tint(.blue)
        } else {
            buttonStyle(.bordered)
        }
    }
}
