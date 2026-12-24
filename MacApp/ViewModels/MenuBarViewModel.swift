import Foundation
import AppKit
import Combine
import MultipeerConnectivity

/// View model for the menu bar interface
/// Transforms connection manager and service states into UI-ready properties
final class MenuBarViewModel: ObservableObject {

    // MARK: - Published Properties

    @Published private(set) var statusText: String = "Not running"
    @Published private(set) var connectedDeviceNames: [String] = []
    @Published private(set) var lastCommandText: String?
    @Published private(set) var isConnected: Bool = false
    @Published private(set) var isListening: Bool = false
    @Published private(set) var hasAccessibilityPermission: Bool = false
    @Published private(set) var availableUpdate: String?
    @Published private(set) var localNetworkDenied: Bool = false

    /// The name iPhones see for this Mac, quoted in instructions.
    let macDisplayName: String = Host.current().localizedName ?? String(localized: "this Mac")

    // MARK: - Services

    let connectionManager: MacConnectionManager
    let preferences: PreferencesManager
    let permissionService: PermissionService
    let keystrokeService: KeystrokeService
    let updateChecker: UpdateChecker

    // MARK: - Private Properties

    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization

    init(
        connectionManager: MacConnectionManager,
        preferences: PreferencesManager = .shared,
        permissionService: PermissionService = .shared,
        keystrokeService: KeystrokeService = .shared,
        updateChecker: UpdateChecker
    ) {
        self.connectionManager = connectionManager
        self.preferences = preferences
        self.permissionService = permissionService
        self.keystrokeService = keystrokeService
        self.updateChecker = updateChecker

        setupBindings()
        setupCommandHandler()
    }

    // MARK: - Private Setup

    private func setupBindings() {
        // Connection status
        connectionManager.$statusMessage
            .receive(on: DispatchQueue.main)
            .assign(to: &$statusText)

        // Connected devices
        connectionManager.$connectedDeviceNames
            .receive(on: DispatchQueue.main)
            .assign(to: &$connectedDeviceNames)

        // Connection state
        connectionManager.$connectedDeviceNames
            .receive(on: DispatchQueue.main)
            .map { !$0.isEmpty }
            .assign(to: &$isConnected)

        // Listening state
        connectionManager.$isAdvertising
            .receive(on: DispatchQueue.main)
            .assign(to: &$isListening)

        // Last command
        connectionManager.$lastCommand
            .receive(on: DispatchQueue.main)
            .map { command in
                command.map(Self.friendlyName)
            }
            .assign(to: &$lastCommandText)

        // Permission state
        permissionService.$hasAccessibilityPermission
            .receive(on: DispatchQueue.main)
            .assign(to: &$hasAccessibilityPermission)

        // Local Network privacy (macOS 15+)
        connectionManager.$localNetworkDenied
            .receive(on: DispatchQueue.main)
            .assign(to: &$localNetworkDenied)

        // Available update
        updateChecker.$availableUpdate
            .receive(on: DispatchQueue.main)
            .assign(to: &$availableUpdate)
    }

    private func setupCommandHandler() {
        connectionManager.onCommandReceived = { [weak self] command in
            self?.keystrokeService.sendCommand(command)
        }
        connectionManager.onPointerReceived = { message, onSnap in
            PointerService.shared.handle(message, onSnap: onSnap)
        }
        connectionManager.onKeyboardReceived = { [weak self] message in
            self?.keystrokeService.handle(message)
        }
        // A phone that drops mid-typing can't say it stopped
        connectionManager.$connectedDeviceNames
            .receive(on: DispatchQueue.main)
            .filter { $0.isEmpty }
            .sink { [weak self] _ in self?.keystrokeService.endTyping() }
            .store(in: &cancellables)
    }

    private static func friendlyName(_ command: RemoteCommand) -> String {
        switch command {
        case .nextSlide: return String(localized: "Next slide ▶")
        case .previousSlide: return String(localized: "◀ Previous slide")
        case .startPresentation: return String(localized: "Start slideshow")
        case .endPresentation: return String(localized: "End slideshow")
        case .blackScreen: return String(localized: "Black screen")
        case .keepalive, .keepaliveAck: return "—"
        }
    }

    // MARK: - Public Methods

    func toggleListening() {
        if isListening {
            stopListening()
        } else {
            startListening()
        }
    }

    func startListening() {
        if !hasAccessibilityPermission {
            permissionService.requestPermission()
        }
        connectionManager.startAdvertising()
    }

    func stopListening() {
        connectionManager.stopAdvertising(userInitiated: true)
    }

    func requestPermissions() {
        permissionService.fixPermission()
    }

    /// For when Deck's switch is already on in System Settings but Deck still isn't allowed
    func resetPermissions() {
        permissionService.resetPermission()
    }

    /// Opens System Settings › Privacy & Security › Local Network.
    func openLocalNetworkSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!
        NSWorkspace.shared.open(url)
    }

    // MARK: - Debug Methods

    func testPrevious() {
        keystrokeService.previousSlide()
    }

    func testNext() {
        keystrokeService.nextSlide()
    }

    func restartApp() {
        AppRelauncher.relaunch()
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }
}
