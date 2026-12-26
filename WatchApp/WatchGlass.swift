import SwiftUI

// MARK: - Glass Button Style
/// Liquid Glass on watchOS 26. Earlier versions get a drawn lookalike: a
/// shaded fill, a highlight along the top and a bright rim.
struct WatchGlassButtonStyle<S: InsettableShape>: ButtonStyle {
    let shape: S
    /// Clear glass without one
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(shape)
            .modifier(WatchGlass(shape: shape, tint: tint, isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == WatchGlassButtonStyle<Circle> {
    static func watchGlass(tint: Color? = nil) -> Self { .init(shape: Circle(), tint: tint) }
}

extension ButtonStyle where Self == WatchGlassButtonStyle<Capsule> {
    static func watchGlassCapsule(tint: Color? = nil) -> Self { .init(shape: Capsule(), tint: tint) }
}

private struct WatchGlass<S: InsettableShape>: ViewModifier {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    let shape: S
    let tint: Color?
    let isPressed: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isLuminanceReduced {
            // Always On: only an outline, dark enough for a stage
            content
                .background((tint ?? .white).opacity(0.12), in: shape)
                .overlay(shape.strokeBorder((tint ?? .white).opacity(0.35), lineWidth: 1))
        } else if #available(watchOS 26.0, *) {
            content.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            content
                .background { drawnGlass }
                .scaleEffect(isPressed ? 0.94 : 1)
                .brightness(isPressed ? 0.1 : 0)
                .animation(.easeOut(duration: 0.12), value: isPressed)
        }
    }

    private var drawnGlass: some View {
        let color = tint ?? .white
        return shape
            .fill(LinearGradient(colors: [color.opacity(tint == nil ? 0.24 : 0.95),
                                          color.opacity(tint == nil ? 0.1 : 0.55)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.28), .clear],
                                               startPoint: .top, endPoint: .center)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08),
                                                                .white.opacity(0.25)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        lineWidth: 1))
    }
}

// MARK: - Glow
/// Soft light behind the slide buttons. Glass shows what is behind it, and on
/// a black screen there is nothing to show.
struct WatchGlow: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        GeometryReader { geometry in
            RadialGradient(colors: [.blue.opacity(0.45), .indigo.opacity(0.16), .clear],
                           center: .center, startRadius: 0, endRadius: geometry.size.width * 0.6)
        }
        .opacity(isLuminanceReduced ? 0 : 1)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
