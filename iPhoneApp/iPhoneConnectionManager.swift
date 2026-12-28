import Foundation
import MultipeerConnectivity
import WatchConnectivity
import Combine

/// A Mac the iPhone can currently see, over Wi-Fi (MultipeerConnectivity),
/// Bluetooth, or both. One row per Mac name regardless of transport.
struct DiscoveredMac: Identifiable, Equatable {
    let displayName: String
    let onWiFi: Bool
    let onBluetooth: Bool
    let kind: ReceiverKind
    var id: String { displayName }
}

/// Which link carries commands to the Mac.
enum LinkTransport: String {
    case wifi = "Wi-Fi"
    case bluetooth = "Bluetooth"
}

// MARK: - iPhone Connection Manager
class iPhoneConnectionManager: NSObject, ObservableObject {
    static let shared = iPhoneConnectionManager()

    // MARK: - Published Properties
    @Published var isConnected = false
    @Published var isSearching = false
    @Published private(set) var availableMacs: [DiscoveredMac] = []
    @Published private(set) var connectedMacName: String?
    /// The link in use while connected. Wi-Fi is always tried first; Bluetooth
    /// is the fallback for networks that keep the two devices apart.
    @Published private(set) var transport: LinkTransport?
    @Published var statusMessage = "Not connected"

    // MARK: - Debug Properties
    @Published var debugLogs: [DebugLogEntry] = []
    @Published var sessionState: String = "None"
    @Published var browserState: String = "None"
    @Published private(set) var bluetoothState: String = "Not started"
    @Published var lastError: String?

    // MARK: - Discovery Diagnostics
    /// True when iOS has denied Deck Local Network access. Discovery can never
    /// succeed in that state, so the UI shows a "turn it on in Settings" card.
    @Published private(set) var localNetworkDenied = false
    /// True once we've searched for a while without finding any Mac, so the UI
    /// can proactively show troubleshooting steps instead of spinning forever.
    @Published private(set) var isSearchTakingLong = false

    // MARK: - User-Facing Connection Progress
    /// Name of the Mac we're currently trying to connect to (invite in flight).
    @Published private(set) var connectingMacName: String?
    /// Name of the Mac whose last connection attempt failed, so the UI can
    /// explain what to check instead of silently going back to "Searching".
    @Published private(set) var failedMacName: String?

    /// UserDefaults key shared with the onboarding flow. Discovery (and so the
    /// system Local Network prompt) waits until onboarding has explained it.
    static let onboardingCompletedKey = "hasCompletedOnboarding"
    private var discoveryEnabled = false

    struct DebugLogEntry: Identifiable {
        let id = UUID()
        let timestamp: Date
        let message: String
        let level: LogLevel

        enum LogLevel: String {
            case info = "ℹ️"
            case success = "✅"
            case warning = "⚠️"
            case error = "❌"
            case network = "📡"
        }
    }

    // MARK: - Multipeer Properties
    private let myPeerID: MCPeerID
    private var session: MCSession?
    private var browser: MCNearbyServiceBrowser?
    private var wifiPeers: [MCPeerID] = [] {
        didSet { refreshAvailableMacs() }
    }
    private var connectedPeer: MCPeerID?

    // MARK: - Bluetooth Fallback
    // Second transport for networks where MultipeerConnectivity can't connect
    // (client-isolated hotel/school Wi-Fi, Local Network denied, no Wi-Fi).
    // To avoid a permission prompt most people never need, scanning only
    // starts unprompted once Bluetooth has been allowed; otherwise it waits
    // until Wi-Fi discovery is clearly not working.
    private let bluetooth = BluetoothCentralTransport(deviceName: UIDevice.current.name)
    private var bluetoothMacNames: [String] = [] {
        didSet { refreshAvailableMacs() }
    }
    /// The transport of the connection attempt in flight, if any.
    private var pendingTransport: LinkTransport?
    private let bluetoothFallbackDelay: TimeInterval = 5.0
    /// Head start Wi-Fi gets when reconnecting, before Bluetooth steps in.
    private let bluetoothReconnectGrace: TimeInterval = 2.0

    // MARK: - Reconnection & Keepalive
    private var lastConnectedMacName: String?
    /// Every receiver seen over Bluetooth since launch
    private var receiverKinds: [String: ReceiverKind] = [:]
    private var reconnectTimer: Timer?
    private var keepaliveTimer: Timer?
    private let keepaliveInterval: TimeInterval = 3.0  // Send keepalive every 3 seconds
    private let reconnectDelay: TimeInterval = 1.0     // Base delay before reconnecting

    // Exponential backoff with jitter, so a flapping Mac doesn't cause a tight
    // invitation storm. Reset to 0 on every successful connection.
    private var reconnectAttempts = 0
    private let maxReconnectDelay: TimeInterval = 8.0

    // Guards against firing overlapping invitations (the reconnect timer and
    // `foundPeer` can both try to connect to the same Mac at once, which makes
    // MultipeerConnectivity bounce the connection).
    private var isInviting = false
    private var inviteGuardTimer: Timer?
    // Client-isolated networks let the invitation hang for its full 15s before
    // failing. If the Mac is also in Bluetooth range, don't make the user wait:
    // after this head start, connect over Bluetooth instead.
    private var wifiHeadStartTimer: Timer?
    private let wifiHeadStart: TimeInterval = 5.0

    // MARK: - Connection Health Watchdog
    // Detects a half-open link where MCSession still says `.connected` but the
    // Mac's keepalive ACKs have stopped arriving, and forces a clean reconnect.
    private var watchdogTimer: Timer?
    private var lastReceivedTime = Date()
    /// Last packet that came from the receiver. `lastReceivedTime` also counts
    /// our own successful sends.
    private var lastInboundTime = Date()
    private var lastHealthCheck = Date()
    private let staleTimeout: TimeInterval = 15.0  // ~5 missed 3s keepalives

    // MARK: - Discovery Refresh
    // A browser started before the user answers the Local Network prompt (we
    // start browsing at launch, so this is exactly the first-run case), or one
    // that survived a network change / backgrounding, often never reports any
    // peers until it is restarted. While we're disconnected and see no Macs we
    // periodically recreate it.
    private let localNetworkMonitor = LocalNetworkPermissionMonitor()
    private var cancellables = Set<AnyCancellable>()
    private var discoveryTimer: Timer?
    private var lastBrowserStart = Date()
    private var searchStartedAt = Date()
    private let browserRefreshInterval: TimeInterval = 12.0
    private let searchTakingLongThreshold: TimeInterval = 10.0

    // MARK: - Haptic Feedback
    var onSnap: (() -> Void)?
    private let haptics = Haptics.shared

    private var isWaitingForLink = false

    // MARK: - Watch Connectivity
    private var watchSession: WCSession?
    /// The timer, for the watch
    var timerState: (() -> TimerState?)?
    /// A start, pause or reset made on the watch
    var onWatchTimer: ((TimerState) -> Void)?

    // MARK: - Debug Logging
    private func debugLog(_ message: String, level: DebugLogEntry.LogLevel = .info) {
        let entry = DebugLogEntry(timestamp: Date(), message: message, level: level)
        DispatchQueue.main.async {
            self.debugLogs.insert(entry, at: 0)
            // Keep only last 100 entries
            if self.debugLogs.count > 100 {
                self.debugLogs = Array(self.debugLogs.prefix(100))
            }
        }
        print("[\(level.rawValue)] \(message)")
    }

    func clearDebugLogs() {
        debugLogs.removeAll()
    }

    // MARK: - Debug Info
    var debugInfo: String {
        """
        === iPhone Connection Debug ===
        My Peer ID: \(myPeerID.displayName)
        Service Type: \(RemoteServiceConfig.serviceType)

        Session State: \(sessionState)
        Browser State: \(browserState)
        Bluetooth State: \(bluetoothState)
        Is Connected: \(isConnected)
        Is Searching: \(isSearching)

        Connected Mac: \(connectedMacName ?? "None")
        Transport: \(transport?.rawValue ?? "None")
        Last Connected: \(lastConnectedMacName ?? "None")
        Macs on Wi-Fi: \(wifiPeers.map { $0.displayName }.joined(separator: ", "))
        Macs on Bluetooth: \(bluetoothMacNames.joined(separator: ", "))

        Session Peers: \(session?.connectedPeers.map { $0.displayName }.joined(separator: ", ") ?? "None")

        Last Error: \(lastError ?? "None")
        """
    }

    // MARK: - Initialization
    override init() {
        self.myPeerID = RemoteServiceConfig.persistentPeerID(displayName: UIDevice.current.name)
        super.init()
        debugLog("Initializing with peer ID: \(myPeerID.displayName)", level: .info)
        setupSession()
        setupWatchConnectivity()
        haptics.prepare(.command)
        setupLocalNetworkMonitor()
        setupBluetooth()
        if UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey) {
            beginDiscovery()
        }
    }

    /// Starts looking for Macs. Called at launch for returning users, or at the
    /// end of onboarding so the Local Network prompt appears right after we've
    /// explained why Deck needs it.
    func beginDiscovery() {
        guard !discoveryEnabled else { return }
        discoveryEnabled = true
        searchStartedAt = Date()
        startBrowsing()
        startBluetoothScan(allowPrompt: false)
        startDiscoveryTimer()
    }

    /// Clears a failed attempt and tries the same Mac again (or goes back to
    /// searching if it's no longer visible).
    func retryFailedConnection() {
        let name = failedMacName
        failedMacName = nil
        if let name, let mac = availableMacs.first(where: { $0.displayName == name }) {
            connectTo(mac)
        } else {
            startBluetoothScan(allowPrompt: true)
            restartBrowser(reason: "user retry")
        }
    }

    /// Abandons an in-flight connection attempt and returns to the Mac list.
    func cancelConnecting() {
        disconnect()
        connectingMacName = nil
        failedMacName = nil
    }

    private func setupLocalNetworkMonitor() {
        localNetworkMonitor.$isDenied
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] denied in
                guard let self = self else { return }
                self.localNetworkDenied = denied
                if denied {
                    self.debugLog("Local Network access is denied — cannot discover Macs", level: .error)
                    self.lastError = "Local Network access denied"
                    // Wi-Fi discovery can't work now; Bluetooth still can.
                    self.startBluetoothScan(allowPrompt: true)
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Bluetooth Fallback

    private func setupBluetooth() {
        bluetooth.onStateChanged = { [weak self] state in
            guard let self = self, self.bluetoothState != state else { return }
            self.bluetoothState = state
            self.debugLog("BLUETOOTH: \(state)", level: .network)
        }
        bluetooth.onMacsChanged = { [weak self] macs in
            guard let self = self else { return }
            let names = macs.keys.sorted()
            self.receiverKinds.merge(macs) { _, new in new }
            self.debugLog("BLUETOOTH: Macs in range: \(names.isEmpty ? "none" : names.joined(separator: ", "))", level: .network)
            self.bluetoothMacNames = names
            self.refreshAvailableMacs()   // A kind can change while the names don't
            // The Mac that just refused a Wi-Fi connection is reachable over
            // Bluetooth after all: connect without making the user tap again.
            if let failed = self.failedMacName, names.contains(failed),
               !self.isConnected, !self.isInviting {
                self.connectOverBluetooth(failed)
                return
            }
            self.reconnectOverBluetoothIfNeeded()
        }
        bluetooth.onConnected = { [weak self] name in
            guard let self = self else { return }
            // Wi-Fi won the race while this was connecting: keep Wi-Fi.
            if self.isConnected && self.transport == .wifi {
                self.bluetooth.disconnect(notify: false)
                return
            }
            self.debugLog("BLUETOOTH: Connected to \(name)", level: .success)
            self.handleLinkUp(name: name, transport: .bluetooth, peer: nil)
        }
        bluetooth.onConnectionEnded = { [weak self] name, wasConnected in
            guard let self = self else { return }
            let wasPending = self.pendingTransport == .bluetooth
            guard wasPending || self.transport == .bluetooth else { return }
            self.debugLog("BLUETOOTH: \(wasConnected ? "Lost connection to" : "Couldn't connect to") \(name)", level: .warning)

            self.isInviting = false
            self.pendingTransport = nil
            if wasPending && !self.isConnected {
                self.connectingMacName = nil
                // First-time connection failed: surface it with guidance.
                if self.lastConnectedMacName == nil {
                    self.failedMacName = name
                }
            }
            if self.transport == .bluetooth || self.lastConnectedMacName == name {
                self.handleLinkLost()
            }
        }
        bluetooth.onSnap = { [weak self] in
            guard let self, self.transport == .bluetooth else { return }
            self.onSnap?()
        }
        bluetooth.onAlive = { [weak self] in
            self?.lastReceivedTime = Date()
            self?.lastInboundTime = Date()
        }
    }

    /// Starts scanning for Macs over Bluetooth while we're looking for one.
    /// - Parameter allowPrompt: false to scan only if Bluetooth is already
    ///   allowed, so the permission alert appears only when it's needed.
    private func startBluetoothScan(allowPrompt: Bool) {
        guard discoveryEnabled, !isConnected else { return }
        guard allowPrompt || BluetoothCentralTransport.isAuthorized else { return }
        bluetooth.startScanning()
    }

    /// What the named receiver runs on, also after it went out of range.
    func kind(of name: String) -> ReceiverKind {
        availableMacs.first { $0.displayName == name }?.kind ?? receiverKinds[name] ?? .mac
    }

    /// One row per Mac: those reachable over Wi-Fi first (in discovery order),
    /// then any that only Bluetooth can see.
    private func refreshAvailableMacs() {
        var macs = wifiPeers.map { peer in
            DiscoveredMac(displayName: peer.displayName, onWiFi: true,
                          onBluetooth: bluetoothMacNames.contains(peer.displayName), kind: .mac)
        }
        for name in bluetoothMacNames where !macs.contains(where: { $0.displayName == name }) {
            macs.append(DiscoveredMac(displayName: name, onWiFi: false, onBluetooth: true,
                                      kind: receiverKinds[name] ?? .mac))
        }
        if macs != availableMacs {
            availableMacs = macs
        }
    }

    /// The Mac we were connected to showed up over Bluetooth while we're
    /// disconnected. Give Wi-Fi a moment to find it first, then reconnect
    /// over whichever transport can see it.
    private func reconnectOverBluetoothIfNeeded() {
        guard !isConnected, let name = lastConnectedMacName, bluetoothMacNames.contains(name) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + bluetoothReconnectGrace) { [weak self] in
            guard let self = self, !self.isConnected, !self.isInviting,
                  self.lastConnectedMacName == name else { return }
            self.debugLog("Found previous Mac '\(name)' over Bluetooth, auto-reconnecting...", level: .network)
            self.connect(toMacNamed: name)
        }
    }

    // MARK: - Discovery Refresh
    private func startDiscoveryTimer() {
        discoveryTimer?.invalidate()
        discoveryTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.checkDiscoveryProgress()
        }
    }

    private func checkDiscoveryProgress() {
        guard !isConnected else {
            searchStartedAt = Date()
            if isSearchTakingLong { isSearchTakingLong = false }
            return
        }
        guard availableMacs.isEmpty else {
            searchStartedAt = Date()
            if isSearchTakingLong { isSearchTakingLong = false }
            return
        }

        let now = Date()
        // Wi-Fi hasn't found anything: bring in Bluetooth (may ask permission).
        if now.timeIntervalSince(searchStartedAt) > bluetoothFallbackDelay {
            startBluetoothScan(allowPrompt: true)
        }
        if !isSearchTakingLong && now.timeIntervalSince(searchStartedAt) > searchTakingLongThreshold {
            isSearchTakingLong = true
            debugLog("No Mac found after \(Int(searchTakingLongThreshold))s of searching", level: .warning)
        }
        if !isInviting && now.timeIntervalSince(lastBrowserStart) > browserRefreshInterval {
            restartBrowser(reason: "no Macs found")
        }
    }

    /// Tears down and recreates the Bonjour browser (and re-probes Local
    /// Network access). Peers found by the old browser may be stale, so the
    /// list is cleared; live Macs reappear within a second or two.
    private func restartBrowser(reason: String) {
        debugLog("Restarting browser (\(reason))", level: .network)
        stopBrowsing()
        wifiPeers.removeAll()
        startBrowsing()
    }

    /// Call when the app returns to the foreground. This is also how we recover
    /// on first launch: the Local Network permission alert makes the scene
    /// inactive, and dismissing it makes it active again.
    func handleAppBecameActive() {
        // A Bluetooth link usually survives a short trip to the background,
        // but no keepalives ran meanwhile. Probe it instead of letting the
        // watchdog declare it stale the instant we're back.
        if isConnected && transport == .bluetooth {
            lastReceivedTime = Date()
            sendKeepalive()
        }
        if !isConnected { LiveActivityManager.shared.endIfIdle() }
        guard discoveryEnabled, !isConnected, !isInviting else { return }
        restartBrowser(reason: "app became active")
        startBluetoothScan(allowPrompt: false)
    }

    private func setupWatchConnectivity() {
        if WCSession.isSupported() {
            watchSession = WCSession.default
            watchSession?.delegate = self
            watchSession?.activate()
            print("📱 WatchConnectivity activated")
        }
    }

    /// Tells the watch the connection and the timer. The context reaches a
    /// sleeping watch later; the message reaches an open one at once.
    func updateWatch() {
        guard let watchSession = watchSession,
              watchSession.activationState == .activated,
              watchSession.isPaired,
              watchSession.isWatchAppInstalled else { return }

        do {
            var context: [String: Any] = ["connectedToMac": isConnected]
            if let connectedMacName { context["macName"] = SavedReceivers.shared.title(for: connectedMacName) }
            if let timer = timerState?()?.encoded { context[TimerState.messageKey] = timer }
            try watchSession.updateApplicationContext(context)
            if watchSession.isReachable {
                watchSession.sendMessage(context, replyHandler: nil, errorHandler: nil)
            }
            print("📱 Sent connection status to watch: \(isConnected)")
        } catch {
            print("📱 Failed to update watch context: \(error.localizedDescription)")
        }
    }
    
    private func setupSession() {
        debugLog("Setting up session with encryption: optional", level: .network)
        // Detach any prior session so a discarded one can't deliver late callbacks.
        session?.delegate = nil
        session = MCSession(
            peer: myPeerID,
            securityIdentity: nil,
            encryptionPreference: .optional  // Changed from .required - more reliable on real networks
        )
        session?.delegate = self
        sessionState = "Created (encryption: optional)"
        debugLog("Session created successfully", level: .success)
    }
    
    // MARK: - Public Methods
    func startBrowsing() {
        debugLog("Starting browser for service: \(RemoteServiceConfig.serviceType)", level: .network)
        // Never run two browsers at once (e.g. disconnect() restarting browsing
        // while one is already active) — both would deliver duplicate callbacks.
        browser?.delegate = nil
        browser?.stopBrowsingForPeers()
        browser = MCNearbyServiceBrowser(
            peer: myPeerID,
            serviceType: RemoteServiceConfig.serviceType
        )
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        lastBrowserStart = Date()
        localNetworkMonitor.start()

        isSearching = true
        browserState = "Browsing for: \(RemoteServiceConfig.serviceType)"
        // Don't clobber "Reconnecting to …" while auto-reconnect is pending.
        if !isConnected && lastConnectedMacName == nil {
            statusMessage = "Searching for Mac..."
        }
        debugLog("Browser started successfully", level: .success)
    }

    func stopBrowsing() {
        debugLog("Stopping browser", level: .network)
        browser?.delegate = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        isSearching = false
        browserState = "Stopped"
    }

    // MARK: - Keepalive
    private func startKeepalive() {
        stopKeepalive()
        keepaliveTimer = Timer.scheduledTimer(withTimeInterval: keepaliveInterval, repeats: true) { [weak self] _ in
            self?.sendKeepalive()
        }
        print("💓 Started keepalive timer")
    }

    private func stopKeepalive() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
    }

    // MARK: - Connection Health Watchdog
    private func startWatchdog() {
        stopWatchdog()
        lastReceivedTime = Date()
        lastHealthCheck = Date()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.checkConnectionHealth()
        }
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    private func checkConnectionHealth() {
        guard isConnected else { return }
        let sinceLastCheck = Date().timeIntervalSince(lastHealthCheck)
        lastHealthCheck = Date()
        if sinceLastCheck > staleTimeout {
            // The app was asleep, so of course nothing arrived. Ask first.
            lastReceivedTime = Date()
            sendKeepalive()
            return
        }
        let elapsed = Date().timeIntervalSince(lastReceivedTime)
        if elapsed > staleTimeout {
            debugLog("Watchdog: no reply for \(Int(elapsed))s, forcing reconnect", level: .warning)
            if transport == .bluetooth {
                // Reported through `onConnectionEnded`, which schedules a reconnect.
                bluetooth.disconnect(notify: true)
            } else {
                // Disconnecting fires `.notConnected`, which schedules a reconnect.
                session?.disconnect()
            }
        }
    }

    private func sendKeepalive() {
        if transport == .bluetooth {
            // Liveness comes from the Mac's write response / ack (`onAlive`).
            bluetooth.send(RemoteCommand.keepalive.rawValue)
            return
        }
        guard let session = session, !session.connectedPeers.isEmpty else { return }
        guard let data = RemoteCommand.keepalive.rawValue.data(using: .utf8) else { return }

        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
            // A successful reliable send proves our side of the link is up, so it
            // counts as liveness too. This decouples the watchdog from the Mac's
            // keepalive ACK: a healthy connection is never torn down just because
            // an ACK was slow or the Mac build doesn't reply. A genuinely dead
            // link still recovers — the send eventually throws or MCSession flips
            // to `.notConnected`, and the Mac's own receive watchdog reconnects.
            lastReceivedTime = Date()
            print("💓 Sent keepalive")
        } catch {
            print("⚠️ Keepalive failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Auto Reconnect
    private func scheduleReconnect() {
        reconnectTimer?.invalidate()
        // Exponential backoff (1, 2, 4, 8…s capped) plus a little jitter.
        let backoff = min(reconnectDelay * pow(2.0, Double(reconnectAttempts)), maxReconnectDelay)
        let delay = backoff + Double.random(in: 0...0.5)
        reconnectAttempts += 1
        debugLog("Scheduling reconnect in \(String(format: "%.1f", delay))s (attempt \(reconnectAttempts))", level: .info)
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.attemptReconnect()
        }
    }

    private func attemptReconnect() {
        guard !isConnected else { return }

        // Recreate session for fresh connection
        setupSession()

        // Restart browsing if not already
        if browser == nil {
            startBrowsing()
        }

        // Try to reconnect to the last known Mac
        if let macName = lastConnectedMacName,
           availableMacs.contains(where: { $0.displayName == macName }) {
            print("🔄 Attempting to reconnect to \(macName)")
            statusMessage = "Reconnecting to \(macName)..."
            connect(toMacNamed: macName)
        } else {
            print("🔄 Waiting for Mac to reappear...")
            statusMessage = "Reconnecting..."
        }
    }
    
    /// Connects to a Mac from `availableMacs`.
    func connectTo(_ mac: DiscoveredMac) {
        failedMacName = nil
        connect(toMacNamed: mac.displayName)
    }

    /// Wi-Fi first: it's faster and smoother for the pointer. Bluetooth is used
    /// when only it can see the Mac (or, later, if the Wi-Fi invitation fails).
    private func connect(toMacNamed name: String) {
        guard !isConnected, !isInviting else { return }
        if let peer = wifiPeers.first(where: { $0.displayName == name }) {
            invite(peer)
        } else if bluetoothMacNames.contains(name) {
            connectOverBluetooth(name)
        }
    }

    private func connectOverBluetooth(_ name: String) {
        guard !isConnected, !isInviting else { return }
        guard bluetooth.connect(toMacNamed: name) else {
            debugLog("Cannot connect over Bluetooth: '\(name)' is not in range", level: .error)
            return
        }
        // The transport runs its own timeout and reports through
        // `onConnectionEnded`, so no guard timer is needed here.
        isInviting = true
        pendingTransport = .bluetooth
        inviteGuardTimer?.invalidate()
        inviteGuardTimer = nil
        wifiHeadStartTimer?.invalidate()
        wifiHeadStartTimer = nil
        failedMacName = nil
        connectingMacName = name
        debugLog("Connecting to \(name) over Bluetooth", level: .network)
        statusMessage = "Connecting to \(name)..."
        sessionState = "Connecting to \(name) over Bluetooth..."
    }

    private func invite(_ peer: MCPeerID) {
        guard let browser = browser else {
            debugLog("Cannot connect: browser is nil", level: .error)
            lastError = "Browser not initialized"
            return
        }
        guard let session = session else {
            debugLog("Cannot connect: session is nil", level: .error)
            lastError = "Session not initialized"
            return
        }
        guard !isConnected else { return }
        // Skip if an invitation is already in flight — avoids overlapping invites
        // from the reconnect timer and browser(foundPeer:) racing each other.
        guard !isInviting else {
            debugLog("Skipping duplicate invite to \(peer.displayName) (already inviting)", level: .info)
            return
        }

        isInviting = true
        pendingTransport = .wifi
        inviteGuardTimer?.invalidate()
        // Backstop just past the invite timeout, in case the invitation fails
        // silently without a `.notConnected` callback to clear the flag.
        inviteGuardTimer = Timer.scheduledTimer(withTimeInterval: 16.0, repeats: false) { [weak self] _ in
            guard let self = self, self.pendingTransport == .wifi else { return }
            self.isInviting = false
            self.pendingTransport = nil
            // The invite died without a callback: fall back to Bluetooth, or
            // tell the user instead of leaving them on "Connecting…" forever.
            if !self.isConnected, let name = self.connectingMacName {
                self.connectingMacName = nil
                self.wifiConnectFailed(name)
            }
        }

        let name = peer.displayName
        wifiHeadStartTimer?.invalidate()
        wifiHeadStartTimer = Timer.scheduledTimer(withTimeInterval: wifiHeadStart, repeats: false) { [weak self] _ in
            guard let self = self, self.pendingTransport == .wifi, !self.isConnected,
                  self.connectingMacName == name, self.bluetoothMacNames.contains(name) else { return }
            self.debugLog("Wi-Fi is slow to connect to \(name), switching to Bluetooth", level: .warning)
            self.isInviting = false
            self.connectOverBluetooth(name)
            if self.pendingTransport != .bluetooth {
                // Bluetooth couldn't start; keep waiting on the invitation.
                self.isInviting = true
            }
        }

        failedMacName = nil
        connectingMacName = peer.displayName
        debugLog("Inviting peer: \(peer.displayName) (timeout: 15s)", level: .network)
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 15)
        statusMessage = "Connecting to \(peer.displayName)..."
        sessionState = "Inviting \(peer.displayName)..."
    }
    
    /// A Wi-Fi invitation to `name` failed before any link was established.
    /// Client-isolated networks let Bonjour find the Mac but block the
    /// connection itself, so try Bluetooth before giving up.
    private func wifiConnectFailed(_ name: String) {
        if bluetoothMacNames.contains(name) {
            debugLog("Wi-Fi connection to \(name) failed, falling back to Bluetooth", level: .warning)
            connectOverBluetooth(name)
            if pendingTransport == .bluetooth { return }
        }
        // First-time connection failed: surface it with guidance.
        // (Auto-reconnects to a known Mac keep retrying quietly.)
        if lastConnectedMacName == nil {
            failedMacName = name
        }
        // Make sure Bluetooth is looking too, so "Try Again" has a second route.
        startBluetoothScan(allowPrompt: true)
    }

    /// Common setup once either transport has a working link to the Mac.
    private func handleLinkUp(name: String, transport: LinkTransport, peer: MCPeerID?) {
        // True when Wi-Fi takes over from a Bluetooth link that was already up.
        let wasConnected = isConnected
        sessionState = "Connected to \(name) (\(transport.rawValue))"
        connectedPeer = peer
        connectedMacName = name
        self.transport = transport
        isConnected = true
        lastConnectedMacName = name
        if kind(of: name) == .usb { SavedReceivers.shared.remember(name) }
        statusMessage = transport == .bluetooth ? "Connected to \(name) over Bluetooth" : "Connected to \(name)"
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        reconnectAttempts = 0
        isInviting = false
        pendingTransport = nil
        inviteGuardTimer?.invalidate()
        inviteGuardTimer = nil
        wifiHeadStartTimer?.invalidate()
        wifiHeadStartTimer = nil
        connectingMacName = nil
        failedMacName = nil
        startKeepalive()
        startWatchdog()
        updateWatch()
        isSearching = false
        lastError = nil
        bluetooth.stopScanning()
        if !wasConnected {
            LiveActivityManager.shared.connected(to: SavedReceivers.shared.title(for: name))
        }
    }

    /// Common teardown after a link (or a reconnect attempt) ends on its own.
    private func handleLinkLost() {
        connectedPeer = nil
        connectedMacName = nil
        transport = nil
        isConnected = false
        stopKeepalive()
        stopWatchdog()
        updateWatch()
        LiveActivityManager.shared.connectionLost()
        startBluetoothScan(allowPrompt: false)
        // A Bluetooth fallback attempt may already be in flight; let it finish.
        guard pendingTransport == nil else { return }
        if lastConnectedMacName != nil {
            statusMessage = "Connection lost, reconnecting..."
            debugLog("Scheduling reconnect attempt...", level: .info)
            scheduleReconnect()
        } else {
            statusMessage = "Disconnected"
        }
    }

    func disconnect() {
        // Clear last connected Mac to prevent auto-reconnect
        lastConnectedMacName = nil
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        reconnectAttempts = 0
        inviteGuardTimer?.invalidate()
        inviteGuardTimer = nil
        wifiHeadStartTimer?.invalidate()
        wifiHeadStartTimer = nil
        isInviting = false
        pendingTransport = nil
        connectingMacName = nil
        stopKeepalive()
        stopWatchdog()
        session?.disconnect()
        bluetooth.disconnect(notify: false)
        connectedPeer = nil
        connectedMacName = nil
        transport = nil
        isConnected = false
        statusMessage = "Disconnected"
        updateWatch()
        LiveActivityManager.shared.end()
        startBrowsing()
        startBluetoothScan(allowPrompt: false)
    }
    
    // MARK: - Send Commands

    /// Sends one wire string reliably over whichever transport is connected.
    @discardableResult
    private func transmit(_ wireString: String) -> Bool {
        if transport == .bluetooth {
            return bluetooth.send(wireString)
        }
        guard let session = session, !session.connectedPeers.isEmpty,
              let data = wireString.data(using: .utf8) else { return false }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
            return true
        } catch {
            print("❌ Failed to send \(wireString): \(error.localizedDescription)")
            return false
        }
    }

    func sendCommand(_ command: RemoteCommand) {
        if transmit(command.rawValue) {
            haptics.play(.command)
            print("📤 Sent command: \(command.rawValue)")
        } else {
            print("⚠️ Not connected to any Mac")
        }
    }
    
    /// Sends a slide command from the Live Activity. A locked phone puts Deck to
    /// sleep, which can end the link, so this checks it and reconnects first. A
    /// press that can't get through soon is dropped: a slide changing long
    /// after the press would only confuse.
    @MainActor
    func sendFromLockScreen(_ command: RemoteCommand) async {
        guard !isWaitingForLink else { return }
        isWaitingForLink = true
        defer { isWaitingForLink = false }

        if isConnected && Date().timeIntervalSince(lastInboundTime) > keepaliveInterval * 2 {
            lastReceivedTime = Date()
            let asked = Date()
            sendKeepalive()
            // Not every receiver version answers; if the link is up, send anyway
            await wait(upTo: 1) { self.lastInboundTime > asked || !self.isConnected }
        }
        if !isConnected {
            guard lastConnectedMacName != nil else { return }
            if !isInviting { attemptReconnect() }
            await wait(upTo: 6) { self.isConnected }
        }
        if isConnected { sendCommand(command) }
    }

    @MainActor
    private func wait(upTo seconds: TimeInterval, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Sends a pointer message. Everything goes reliable, including the
    /// high-frequency moves: with `.unreliable` the cursor stayed frozen on
    /// Personal Hotspot and client-isolated (public/guest) networks while
    /// clicks and slide commands, which were sent reliably, still worked.
    /// Moves are ~15 bytes at up to 100 Hz, so the reliable channel copes fine.
    ///
    /// Bluetooth can't carry that many packets a second, so there the moves are
    /// summed and sent as fast as the link accepts them.
    func sendPointer(_ message: PointerMessage) {
        if transport == .bluetooth {
            if case .move(let dx, let dy) = message {
                bluetooth.sendMove(dx: dx, dy: dy)
                return
            }
            if case .scroll(let dx, let dy) = message {
                bluetooth.sendScroll(dx: dx, dy: dy)
                return
            }
        }
        transmit(message.wireString)
    }

    /// Sends typed text or a key press. Bluetooth writes must fit one packet,
    /// so a long edit (a dictated sentence) is split there.
    func sendKeyboard(_ message: KeyboardMessage) {
        let limit = transport == .bluetooth ? bluetooth.maximumMessageLength : Int.max
        for part in message.split(maxBytes: limit) {
            transmit(part.wireString)
        }
    }

    /// Left click at the Mac's cursor, with the same haptic as a slide command
    func click() {
        if transmit(PointerMessage.click.wireString) {
            haptics.play(.command)
        }
    }

    /// Right click at the Mac's cursor, with the same haptic as a slide command
    func rightClick() {
        if transmit(PointerMessage.rightClick.wireString) {
            haptics.play(.command)
        }
    }

    // Convenience methods
    func nextSlide() {
        sendCommand(.nextSlide)
    }
    
    func previousSlide() {
        sendCommand(.previousSlide)
    }
}

// MARK: - MCSessionDelegate
extension iPhoneConnectionManager: MCSessionDelegate {
    
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            switch state {
            case .connected:
                self.debugLog("SESSION STATE: Connected to \(peerID.displayName)", level: .success)
                // Wi-Fi is the better link: drop any Bluetooth connection or
                // attempt that was standing in for it.
                if self.transport == .bluetooth || self.pendingTransport == .bluetooth {
                    self.bluetooth.disconnect(notify: false)
                }
                self.handleLinkUp(name: peerID.displayName, transport: .wifi, peer: peerID)

            case .connecting:
                self.debugLog("SESSION STATE: Connecting to \(peerID.displayName)", level: .network)
                self.sessionState = "Connecting to \(peerID.displayName)..."
                self.statusMessage = "Connecting..."

            case .notConnected:
                self.debugLog("SESSION STATE: Not connected (was: \(peerID.displayName))", level: .warning)
                // A late callback from the Wi-Fi session must not disturb a
                // Bluetooth link, or a Bluetooth attempt that's in flight.
                guard self.transport != .bluetooth, self.pendingTransport != .bluetooth else { return }

                self.sessionState = "Not connected"
                let name = peerID.displayName
                let wasInvitingThisMac = self.connectingMacName == name
                let lostLink = self.connectedPeer == peerID || self.lastConnectedMacName == name
                self.isInviting = false
                self.pendingTransport = nil
                self.inviteGuardTimer?.invalidate()
                self.inviteGuardTimer = nil
                self.wifiHeadStartTimer?.invalidate()
                self.wifiHeadStartTimer = nil
                if wasInvitingThisMac && !self.isConnected {
                    self.connectingMacName = nil
                    self.wifiConnectFailed(name)
                }
                if lostLink {
                    self.handleLinkLost()
                }

            @unknown default:
                self.debugLog("SESSION STATE: Unknown state for \(peerID.displayName)", level: .warning)
            }
        }
    }
    
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        // Any inbound packet (notably the Mac's keepalive ACK) proves the link
        // is still alive — feed the watchdog so it doesn't tear down a healthy
        // but quiet connection.
        DispatchQueue.main.async {
            guard self.session === session, self.transport == .wifi else { return }
            self.lastReceivedTime = Date()
            self.lastInboundTime = Date()
            if data == Data(PointerMessage.snapped.utf8) { self.onSnap?() }
        }
    }
    
    // Required delegate methods
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: - MCNearbyServiceBrowserDelegate
extension iPhoneConnectionManager: MCNearbyServiceBrowserDelegate {
    
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        debugLog("BROWSER: Found peer '\(peerID.displayName)' info: \(info ?? [:])", level: .success)
        DispatchQueue.main.async {
            // Ignore late callbacks from a browser we've since replaced.
            guard browser === self.browser else { return }
            if let index = self.wifiPeers.firstIndex(where: { $0.displayName == peerID.displayName }) {
                // Same Mac re-advertised (e.g. after relaunch). Keep only the
                // newest peer so the list never shows a stale duplicate that
                // would time out when tapped.
                self.wifiPeers[index] = peerID
            } else {
                self.wifiPeers.append(peerID)
                self.debugLog("Added '\(peerID.displayName)' to available Macs (total: \(self.availableMacs.count))", level: .info)
            }
            // Auto-reconnect to last known Mac if we're disconnected
            if !self.isConnected,
               let lastMacName = self.lastConnectedMacName,
               peerID.displayName == lastMacName {
                self.debugLog("Found previous Mac '\(lastMacName)', auto-reconnecting...", level: .network)
                self.invite(peerID)
            }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        debugLog("BROWSER: Lost peer '\(peerID.displayName)'", level: .warning)
        DispatchQueue.main.async {
            guard browser === self.browser else { return }
            self.wifiPeers.removeAll { $0 == peerID }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        debugLog("BROWSER ERROR: \(error.localizedDescription)", level: .error)
        DispatchQueue.main.async {
            self.isSearching = false
            self.browserState = "Error: \(error.localizedDescription)"
            self.lastError = error.localizedDescription
            self.statusMessage = "Error: \(error.localizedDescription)"
        }
    }
}

// MARK: - WCSessionDelegate (Watch Connectivity)
extension iPhoneConnectionManager: WCSessionDelegate {

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if let error = error {
            print("📱 WCSession activation failed: \(error.localizedDescription)")
        } else {
            print("📱 WCSession activated: \(activationState.rawValue)")
            DispatchQueue.main.async {
                self.updateWatch()
            }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {
        print("📱 WCSession became inactive")
    }

    func sessionDidDeactivate(_ session: WCSession) {
        print("📱 WCSession deactivated, reactivating...")
        session.activate()
    }

    // Handle messages from Apple Watch
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if let timer = TimerState.decode(message) {
            DispatchQueue.main.async { self.onWatchTimer?(timer) }
        }
        guard let command = message["command"] as? String else {
            if message[TimerState.messageKey] != nil {
                replyHandler(["success": true, "connectedToMac": isConnected])
                return
            }
            replyHandler(["error": "Invalid command", "connectedToMac": isConnected])
            return
        }

        print("📱 Received command from watch: \(command)")

        // Relay command to Mac
        if let remoteCommand = RemoteCommand(rawValue: command) {
            DispatchQueue.main.async {
                self.sendCommand(remoteCommand)
            }
        }

        // Reply with current connection status
        replyHandler(["success": true, "connectedToMac": isConnected])
    }

    // The watch's timer, if it changed while the iPhone was out of reach
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let timer = TimerState.decode(applicationContext) else { return }
        DispatchQueue.main.async { self.onWatchTimer?(timer) }
    }
}
