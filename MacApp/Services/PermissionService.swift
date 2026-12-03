import Foundation
import AppKit
import Combine

/// Abstracts accessibility permission checks and requests
/// Provides reactive updates when permission status changes
final class PermissionService: ObservableObject {
    static let shared = PermissionService()

    // MARK: - Published Properties
    @Published private(set) var hasAccessibilityPermission: Bool = false

    /// Fires when permission flips from denied to granted while Deck is running.
    /// Deck must relaunch for the grant to take effect (see AppRelauncher).
    let permissionGranted = PassthroughSubject<Void, Never>()
    private var hasCompletedInitialCheck = false

    // MARK: - Private Properties
    private var pollingTimer: Timer?
    private var hasResetThisLaunch = false

    /// Set once Deck has ever been allowed on this Mac
    private static let everGrantedKey = "accessibilityEverGranted"
    /// PreferencesManager's key: finishing setup also means Deck was allowed
    private static let onboardingKey = "hasCompletedOnboarding"
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization
    init() {
        checkPermissionStatus()
    }

    deinit {
        stopPolling()
    }

    // MARK: - Public Methods

    /// Checks current accessibility permission status
    @discardableResult
    func checkPermissionStatus() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let hasPermission = AXIsProcessTrustedWithOptions(options as CFDictionary)

        let wasGranted = hasAccessibilityPermission
        if hasPermission != wasGranted {
            hasAccessibilityPermission = hasPermission
        }
        if hasPermission {
            UserDefaults.standard.set(true, forKey: Self.everGrantedKey)
        }
        // Permission already on at launch is not a "grant" — only a change
        // observed while running is, which is what avoids a relaunch loop.
        if hasCompletedInitialCheck && hasPermission && !wasGranted {
            stopPolling()
            permissionGranted.send()
        }
        hasCompletedInitialCheck = true

        return hasPermission
    }

    /// Requests accessibility permission (shows system prompt)
    func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// One-click route to being allowed, for the "Fix" and "Open System
    /// Settings" buttons.
    ///
    /// When Deck was allowed before and isn't now, the Accessibility list
    /// usually still holds the entry of an older copy (an update, a reinstall,
    /// a development build). Its switch shows on, but macOS no longer honors it
    /// for this copy, and people had to know to remove it with the minus button.
    /// So that entry is cleared first, once per launch, leaving a fresh switch
    /// to turn on.
    func fixPermission() {
        guard !checkPermissionStatus() else { return }
        if mayHaveStaleEntry && !hasResetThisLaunch {
            resetPermission()
        } else {
            requestPermission()
            openSystemPreferences()
        }
    }

    /// Removes Deck from the Accessibility list, then asks macOS to list it
    /// again (switched off) and opens the pane.
    func resetPermission() {
        hasResetThisLaunch = true
        let askAgain = { [weak self] in
            guard let self else { return }
            self.requestPermission()
            self.openSystemPreferences()
            if self.pollingTimer == nil { self.startPolling() }
        }

        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "com.dou.clicker-mac"]
        reset.standardOutput = FileHandle.nullDevice
        reset.standardError = FileHandle.nullDevice
        reset.terminationHandler = { _ in DispatchQueue.main.async(execute: askAgain) }
        do {
            try reset.run()
        } catch {
            print("tccutil failed to start: \(error.localizedDescription)")
            askAgain()
        }
    }

    private var mayHaveStaleEntry: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: Self.everGrantedKey) || defaults.bool(forKey: Self.onboardingKey)
    }

    /// Opens System Settings to Accessibility panel
    func openSystemPreferences() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    /// Polls for permission changes until permission is granted.
    func startPolling(interval: TimeInterval = 1.0) {
        stopPolling()

        pollingTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkPermissionStatus()
        }
    }

    /// Stops polling for permission changes
    func stopPolling() {
        pollingTimer?.invalidate()
        pollingTimer = nil
    }
}
