import AppKit
import Combine
import IOKit

/// Controls another computer with this Mac's keyboard and trackpad, through
/// any Deck receiver in Bluetooth range: a USB receiver, or a Mac or Windows PC
/// running Deck. The Mac takes the phone's place in `wiki/Protocol.md`.
final class RemoteControlService: ObservableObject {
    static let shared = RemoteControlService()

    enum Phase: Equatable {
        case idle
        case connecting(String)
        case live(String)
    }

    /// Something to tell the user after control ended or couldn't start
    enum Notice: Equatable {
        case lost(String)
        case noAnswer(String)
        case notNearby(String)
        case pluggedInHere
        case needsPermission
        case bluetoothOff
    }

    // MARK: - Published state

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Keys.enabled)
            isEnabled ? turnOn() : turnOff()
        }
    }
    @Published private(set) var computers: [RemoteComputer] {
        didSet { save() }
    }
    @Published private(set) var nearby: [String: ReceiverKind] = [:]
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var modifiers: KeyboardMessage.Modifiers = []
    /// Shift taps made so far toward returning to the Mac
    @Published private(set) var returnTaps = 0
    /// Counts key presses and clicks the receiver has confirmed
    @Published private(set) var confirmed = 0
    @Published private(set) var notice: Notice?

    // MARK: - Private state

    private enum Keys {
        static let enabled = "computerDockEnabled"
        static let computers = "computerDockComputers"
    }

    let capture = RemoteInputCapture()
    /// Gives the dock the keyboard focus, so keys never land in another app
    var focusDock: (() -> Void)?

    private let defaults: UserDefaults
    private let ownName = Host.current().localizedName ?? "Mac"
    private lazy var transport = makeTransport()
    private let shortcuts = ShortcutKeys()
    /// The receiver the transport is connected to. Kept after control ends,
    /// so returning to the same computer is instant.
    private var linked: String?
    private var previousApp: NSRunningApplication?
    private var keepaliveTimer: Timer?
    private var noticeTimer: Timer?
    private var lastAlive = Date()
    private var lastUsed = Date()
    private var awaitingConfirmation = false
    private var bluetoothReady = true
    private var cancellables = Set<AnyCancellable>()

    private let staleTimeout: TimeInterval = 15
    private let idleTimeout: TimeInterval = 300

    var activeComputer: RemoteComputer? {
        switch phase {
        case .idle: return nil
        case .connecting(let receiver), .live(let receiver): return computers.first { $0.receiver == receiver }
        }
    }

    var isLive: Bool {
        if case .live = phase { return true }
        return false
    }

    /// Receivers in range that aren't in the dock yet
    var available: [String] { nearby.keys.filter { name in !computers.contains { $0.receiver == name } }.sorted() }

    // MARK: - Initialization

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Keys.enabled)
        computers = defaults.data(forKey: Keys.computers)
            .flatMap { try? JSONDecoder().decode([RemoteComputer].self, from: $0) } ?? []
    }

    /// Called once at launch.
    func start() {
        capture.onInput = { [weak self] in self?.handle($0) }
        shortcuts.onPress = { [weak self] in self?.shortcutPressed($0) }
        observeSystem()
        if isEnabled { turnOn() }
    }

    private func turnOn() {
        shortcuts.register(computers.count)
        transport.startScanning()
    }

    private func turnOff() {
        release()
        shortcuts.register(0)
        unlink()
        transport.stopScanning()
        show(nil)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(computers), forKey: Keys.computers)
        if isEnabled { shortcuts.register(computers.count) }
    }

    /// The Mac going away must never leave its keyboard with another computer.
    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        let leaving = [
            workspace.publisher(for: NSWorkspace.willSleepNotification),
            workspace.publisher(for: NSWorkspace.screensDidSleepNotification),
            workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification),
            DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))
        ]
        Publishers.MergeMany(leaving)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.release()
                self?.unlink()
            }
            .store(in: &cancellables)
    }

    // MARK: - The dock's computers

    func add(_ receiver: String) {
        guard let kind = nearby[receiver], !computers.contains(where: { $0.receiver == receiver }) else { return }
        let tints = RemoteComputer.Tint.allCases
        computers.append(RemoteComputer(receiver: receiver, kind: kind, tint: tints[computers.count % tints.count]))
    }

    func update(_ computer: RemoteComputer) {
        guard let index = computers.firstIndex(where: { $0.id == computer.id }) else { return }
        computers[index] = computer
    }

    func remove(_ computer: RemoteComputer) {
        if activeComputer == computer { release() }
        if linked == computer.receiver { unlink() }
        computers.removeAll { $0.id == computer.id }
    }

    // MARK: - Taking and giving back control

    /// Starts controlling a computer, or returns to the Mac if it is the active one.
    func toggle(_ computer: RemoteComputer) {
        switch phase {
        case .live(computer.receiver):
            release()
        case .connecting(computer.receiver):
            release()
            unlink()
        default:
            connect(to: computer)
        }
    }

    private func shortcutPressed(_ index: Int) {
        guard computers.indices.contains(index) else { return }
        toggle(computers[index])
    }

    private func connect(to computer: RemoteComputer) {
        let receiver = computer.receiver
        // Its own key presses would come back in and be sent again, forever
        if nearby[receiver] == .usb || receiver.hasPrefix("Deck USB "), Self.receiverIsPluggedInHere() {
            return fail(.pluggedInHere)
        }
        guard AXIsProcessTrusted() else {
            PermissionService.shared.fixPermission()
            return fail(.needsPermission)
        }
        guard bluetoothReady else { return fail(.bluetoothOff) }

        show(nil)
        if linked == receiver, transport.isSessionReady {
            stopCapture()
            takeControl(of: receiver)
            return
        }
        // From another computer: keep the focus, so keys typed before the new
        // one answers go nowhere
        stopCapture()
        unlink()
        guard transport.connect(toMacNamed: receiver) else { return fail(.notNearby(computer.name)) }
        phase = .connecting(receiver)
    }

    private func takeControl(of receiver: String) {
        if !NSApp.isActive { previousApp = NSWorkspace.shared.frontmostApplication }
        guard capture.start() else {
            PermissionService.shared.fixPermission()
            return fail(.needsPermission)
        }
        lastUsed = Date()
        awaitingConfirmation = false
        modifiers = []
        phase = .live(receiver)
        transport.stopScanning()   // Leaves the radio to the link
        transport.send(KeyboardMessage.session(true).wireString)
        NSApp.activate(ignoringOtherApps: true)
        focusDock?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.capture.hideCursor() }
    }

    private func stopCapture() {
        guard capture.isActive else { return }
        capture.stop()
        transport.send(KeyboardMessage.session(false).wireString)
        returnTaps = 0
        modifiers = []
        lastUsed = Date()
        if isEnabled { transport.startScanning() }
    }

    /// Gives the keyboard and trackpad back to the Mac and the app that had them.
    func release() {
        guard phase != .idle else { return }
        stopCapture()
        phase = .idle
        if let app = previousApp, !app.isTerminated {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
        previousApp = nil
    }

    private func fail(_ reason: Notice) {
        release()
        show(reason)
        NSSound.beep()
    }

    private func show(_ notice: Notice?) {
        noticeTimer?.invalidate()
        noticeTimer = nil
        self.notice = notice
        guard notice != nil else { return }
        noticeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            self?.notice = nil
        }
    }

    // MARK: - Input

    private func handle(_ input: RemoteInputCapture.Input) {
        switch input {
        case .key(let message):
            for part in message.split(maxBytes: transport.maximumMessageLength) { sendConfirmed(part.wireString) }
        case .click(let message):
            sendConfirmed(message.wireString)
        case .move(let dx, let dy):
            transport.sendMove(dx: dx, dy: dy)
        case .scroll(let dx, let dy):
            transport.sendScroll(dx: dx, dy: dy)
        case .modifiers(let held):
            if modifiers != held { modifiers = held }
        case .returnTaps(let count):
            returnTaps = count
        case .release:
            release()
        case .shortcut(let index):
            shortcutPressed(index)
        }
    }

    private func sendConfirmed(_ wireString: String) {
        if transport.send(wireString) { awaitingConfirmation = true }
    }

    // MARK: - Link

    private func makeTransport() -> BluetoothCentralTransport {
        let transport = BluetoothCentralTransport(deviceName: ownName)
        transport.onMacsChanged = { [weak self] receivers in
            guard let self else { return }
            self.nearby = receivers.filter { $0.key != self.ownName }
        }
        transport.onStateChanged = { [weak self] in self?.bluetoothReady = $0 == "On" }
        transport.onAlive = { [weak self] in
            guard let self else { return }
            self.lastAlive = Date()
            if self.awaitingConfirmation {
                self.awaitingConfirmation = false
                self.confirmed += 1
            }
        }
        transport.onConnected = { [weak self] receiver in self?.connected(receiver) }
        transport.onConnectionEnded = { [weak self] receiver, _ in self?.connectionEnded(receiver) }
        return transport
    }

    private func connected(_ receiver: String) {
        linked = receiver
        lastAlive = Date()
        startKeepalive()
        guard phase == .connecting(receiver) else { return }
        takeControl(of: receiver)
    }

    private func connectionEnded(_ receiver: String) {
        linked = nil
        stopKeepalive()
        let name = computers.first { $0.receiver == receiver }?.name ?? receiver
        switch phase {
        case .live(receiver): fail(.lost(name))
        case .connecting(receiver): fail(.noAnswer(name))
        default: break
        }
    }

    private func unlink() {
        linked = nil
        stopKeepalive()
        transport.disconnect(notify: false)
    }

    private func startKeepalive() {
        stopKeepalive()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.keepalive() }
        RunLoop.main.add(timer, forMode: .common)
        keepaliveTimer = timer
    }

    private func stopKeepalive() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
    }

    private func keepalive() {
        if Date().timeIntervalSince(lastAlive) > staleTimeout {
            transport.disconnect(notify: true)
        } else if phase == .idle, Date().timeIntervalSince(lastUsed) > idleTimeout {
            unlink()   // Free the receiver for others
        } else {
            transport.send(RemoteCommand.keepalive.rawValue)
        }
    }

    /// True if any Deck USB receiver is in one of this Mac's own ports. It
    /// can't be matched to a Bluetooth name, so one here blocks them all.
    private static func receiverIsPluggedInHere() -> Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(iterator) }
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            let name = IORegistryEntryCreateCFProperty(device, "USB Product Name" as CFString, nil, 0)?.takeRetainedValue()
            if name as? String == "Deck USB Receiver" { return true }
        }
        return false
    }
}
