import SwiftUI

// MARK: - Timer Tint
/// Soft tints rather than system signal colors: readable in a dark room
/// without glaring at the presenter. Shared by the arc, the readout, the Live
/// Activity and the watch.
enum TimerTint {
    static let onTrack = Color(red: 0.56, green: 0.93, blue: 0.80)   // Mint
    static let wrapUp = Color(red: 1.0, green: 0.82, blue: 0.48)     // Amber
    static let urgent = Color(red: 1.0, green: 0.62, blue: 0.36)     // Orange
    static let over = Color(red: 1.0, green: 0.42, blue: 0.40)       // Coral

    static func color(progress: Double) -> Color {
        if progress >= 1.0 { return over }
        if progress >= 0.9 { return urgent }
        if progress >= 0.75 { return wrapUp }
        return onTrack
    }
}

extension TimerState {
    /// White without a limit, else the color of how far along the talk is
    func color(at date: Date) -> Color {
        progress(at: date).map(TimerTint.color(progress:)) ?? .white
    }

    /// The time itself stays white until there is a reason to look, as in the remote
    func textColor(at date: Date) -> Color {
        (progress(at: date) ?? 0) >= 0.9 ? color(at: date) : .white
    }
}
