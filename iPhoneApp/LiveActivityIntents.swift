import AppIntents

// MARK: - Live Activity Buttons
/// The buttons on the Lock Screen and in the Dynamic Island. This file is in
/// the app and in the widget extension, but the system performs a
/// `LiveActivityIntent` in the app, which sets `handler` when it launches.
enum LiveActivityAction {
    case next, previous, toggleTimer

    @MainActor static var handler: ((LiveActivityAction) async -> Void)?
}

struct NextSlideIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Next slide"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveActivityAction.handler?(.next)
        return .result()
    }
}

struct PreviousSlideIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Previous"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveActivityAction.handler?(.previous)
        return .result()
    }
}

struct ToggleTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Timer"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveActivityAction.handler?(.toggleTimer)
        return .result()
    }
}
