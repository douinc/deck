import Foundation
import Sparkle

/// Keeps Deck up to date with Sparkle.
///
/// Updates download in the background and are installed when Deck quits. Deck
/// never restarts or opens a window on its own, because someone may be
/// presenting: the menu offers to restart instead.
final class UpdateService: NSObject, ObservableObject {
    enum Update: Equatable {
        /// Downloaded; installed on quit, or now if the user restarts.
        case ready(version: String)
        /// Needs the user, e.g. because Deck's folder isn't writable.
        case available(version: String)
    }

    @Published private(set) var update: Update?

    private var controller: SPUStandardUpdaterController?
    private var installNow: (() -> Void)?

    @MainActor func start() {
        #if !DEBUG  // A development build would replace itself with the release
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        #endif
    }

    /// The menu item for `update`.
    @MainActor func install() {
        if let installNow { installNow() } else { checkForUpdates() }
    }

    @MainActor func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

extension UpdateService: @MainActor SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installNow = immediateInstallHandler
        update = .ready(version: item.displayVersionString)
        return true
    }
}

extension UpdateService: @MainActor SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !state.userInitiated { self.update = .available(version: update.displayVersionString) }
    }

    func standardUserDriverWillFinishUpdateSession() {
        if installNow == nil { update = nil }
    }
}
