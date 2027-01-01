#if !os(watchOS)
import Foundation
import CoreBluetooth

/// The remote's side of the Bluetooth LE link. The iPhone uses it when
/// MultipeerConnectivity can't reach the Mac (client-isolated Wi-Fi, Local
/// Network access denied, no Wi-Fi at all) and for every other receiver. The
/// Mac uses it to control another computer (`RemoteControlService`).
///
/// The remote is the central: it scans for the Deck service the Mac
/// advertises, reads the Mac's full name, and — once asked to connect — writes
/// the same wire strings it would send over MCSession.
/// All callbacks are delivered on the main queue.
final class BluetoothCentralTransport: NSObject {

    // MARK: - Callbacks

    /// The receivers currently visible over Bluetooth, by name.
    var onMacsChanged: (([String: ReceiverKind]) -> Void)?
    /// A requested connection is ready to carry commands.
    var onConnected: ((_ macName: String) -> Void)?
    /// A connection attempt failed (`wasConnected == false`) or an established
    /// link dropped. Not called for `disconnect(notify: false)`.
    var onConnectionEnded: ((_ macName: String, _ wasConnected: Bool) -> Void)?
    /// The Mac acknowledged something, proving the link works in both directions.
    var onAlive: (() -> Void)?
    var onSnap: (() -> Void)?
    /// The receiver answered a `release`: it understands drags.
    var onCanDrag: (() -> Void)?
    /// Human-readable state for the diagnostics screen.
    var onStateChanged: ((String) -> Void)?

    // MARK: - Authorization

    /// True once the user has allowed Bluetooth, so scanning won't prompt.
    static var isAuthorized: Bool { CBCentralManager.authorization == .allowedAlways }

    // MARK: - State

    private enum Purpose {
        case idle        // Just seen in a scan
        case resolving   // Briefly connected to read the Mac's full name
        case session     // The user's connection
    }

    private final class Entry {
        let peripheral: CBPeripheral
        var name: String?
        /// The advertisement carries a local name (it may arrive a packet late)
        var advertisesName = false
        var lastSeen = Date()
        var purpose: Purpose = .idle
        var command: CBCharacteristic?
        var ack: CBCharacteristic?
        var isReady = false
        var nextResolveAt = Date.distantPast

        init(peripheral: CBPeripheral) {
            self.peripheral = peripheral
        }
    }

    private let deviceName: String
    private var central: CBCentralManager?
    private var entries: [UUID: Entry] = [:]
    private var published: [String: ReceiverKind] = [:]
    private var wantsScan = false
    private var isScanning = false
    /// Names already read from a Mac, so one that drops out of range and comes
    /// back is listed again without another connect-to-read round trip.
    private var knownNames: [UUID: String] = [:]
    private var sessionID: UUID?
    private var connectTimer: Timer?
    private var pruneTimer: Timer?

    // Pointer deltas waiting for room in the transmit queue. Bluetooth can't
    // carry 100 writes a second, so moves are summed until the link is ready.
    private var pendingDX: Double = 0
    private var pendingDY: Double = 0
    private var pendingScrollDX: Double = 0
    private var pendingScrollDY: Double = 0

    private let connectTimeout: TimeInterval = 10.0
    private let resolveTimeout: TimeInterval = 8.0
    private let lostAfter: TimeInterval = 10.0

    /// True while a connection is up and able to carry commands.
    var isSessionReady: Bool {
        guard let sessionID, let entry = entries[sessionID] else { return false }
        return entry.isReady
    }

    init(deviceName: String) {
        self.deviceName = deviceName
        super.init()
    }

    deinit {
        connectTimer?.invalidate()
        pruneTimer?.invalidate()
    }

    // MARK: - Scanning

    /// Starts looking for Macs. The first call creates the central manager,
    /// which is what triggers the iOS Bluetooth permission prompt.
    func startScanning() {
        wantsScan = true
        guard central != nil else {
            // Scanning begins from `centralManagerDidUpdateState`.
            central = CBCentralManager(
                delegate: self,
                queue: nil,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
            return
        }
        scanIfReady()
    }

    func stopScanning() {
        wantsScan = false
        isScanning = false
        pruneTimer?.invalidate()
        pruneTimer = nil
        if let central, central.state == .poweredOn {
            central.stopScan()
        }
    }

    private func scanIfReady() {
        guard wantsScan, !isScanning, let central, central.state == .poweredOn else { return }
        isScanning = true
        // Entries weren't refreshed while the scan was off; don't let the
        // first prune pass throw them all away.
        let now = Date()
        entries.values.forEach { $0.lastSeen = now }
        // Duplicates are how we notice a Mac has gone away (it stops showing up).
        central.scanForPeripherals(
            withServices: [BluetoothServiceConfig.serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        if pruneTimer == nil {
            pruneTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                self?.pruneLostMacs()
            }
        }
    }

    private func pruneLostMacs() {
        let cutoff = Date().addingTimeInterval(-lostAfter)
        let lost = entries.filter { $0.value.purpose == .idle && $0.value.lastSeen < cutoff }.map(\.key)
        guard !lost.isEmpty else { return }
        lost.forEach { entries.removeValue(forKey: $0) }
        publishMacs()
    }

    private func publishMacs() {
        var macs: [String: ReceiverKind] = [:]
        for entry in entries.values {
            guard let name = entry.name else { continue }
            let kind = ReceiverKind.overBluetooth(name: name, advertisesName: entry.advertisesName)
            // Two entries with one name are one Mac whose address changed
            if macs[name] == nil || kind == .mac { macs[name] = kind }
        }
        guard macs != published else { return }
        published = macs
        onMacsChanged?(macs)
    }

    // MARK: - Connecting

    /// Connects to a Mac previously reported through `onMacsChanged`.
    /// - Returns: false if that Mac isn't visible or Bluetooth is unavailable.
    @discardableResult
    func connect(toMacNamed name: String) -> Bool {
        guard let central, central.state == .poweredOn, sessionID == nil,
              let entry = entries.values.first(where: { $0.name == name }) else { return false }

        sessionID = entry.peripheral.identifier
        entry.purpose = .session
        entry.isReady = false
        resetPendingMove()

        connectTimer?.invalidate()
        connectTimer = Timer.scheduledTimer(withTimeInterval: connectTimeout, repeats: false) { [weak self] _ in
            // CoreBluetooth connection attempts never time out on their own.
            self?.disconnect(notify: true)
        }

        central.connect(entry.peripheral, options: nil)
        return true
    }

    /// Ends the current connection or connection attempt.
    /// - Parameter notify: true to report it through `onConnectionEnded` (a
    ///   failure the caller should react to), false for a deliberate hang-up.
    func disconnect(notify: Bool) {
        guard let sessionID, let entry = entries[sessionID] else { return }
        let name = entry.name ?? "Mac"
        let wasConnected = entry.isReady
        // Reset first, so the disconnect callback that follows is a no-op.
        endSession(entry)
        central?.cancelPeripheralConnection(entry.peripheral)
        if notify {
            onConnectionEnded?(name, wasConnected)
        }
    }

    private func endSession(_ entry: Entry) {
        connectTimer?.invalidate()
        connectTimer = nil
        sessionID = nil
        entry.purpose = .idle
        entry.isReady = false
        entry.command = nil
        entry.ack = nil
        entry.lastSeen = Date()
        resetPendingMove()
    }

    /// Any way a peripheral connection can end: failed to connect, dropped,
    /// or a GATT step failed.
    private func linkDown(_ entry: Entry) {
        switch entry.purpose {
        case .session:
            let name = entry.name ?? "Mac"
            let wasConnected = entry.isReady
            endSession(entry)
            onConnectionEnded?(name, wasConnected)
        case .resolving:
            entry.purpose = .idle
            entry.command = nil
            entry.ack = nil
            entry.lastSeen = Date()
            // Don't hammer a Mac that isn't answering.
            entry.nextResolveAt = Date().addingTimeInterval(5.0)
        case .idle:
            entry.command = nil
            entry.ack = nil
        }
    }

    /// A GATT step failed while connected: hang up and report it.
    private func fail(_ entry: Entry) {
        let peripheral = entry.peripheral
        linkDown(entry)
        central?.cancelPeripheralConnection(peripheral)
    }

    // MARK: - Sending

    /// Sends a wire string that must arrive (commands, clicks, keepalives).
    @discardableResult
    func send(_ wireString: String) -> Bool {
        guard let sessionID, let entry = entries[sessionID], entry.isReady,
              let command = entry.command,
              let data = wireString.data(using: .utf8) else { return false }
        // Motion comes first, so a click or a drop lands where the cursor ended up
        flushMove(force: true)
        entry.peripheral.writeValue(data, for: command, type: .withResponse)
        return true
    }

    /// The longest wire string one packet can carry. The Mac doesn't
    /// reassemble long writes, so anything bigger has to be split by the sender.
    var maximumMessageLength: Int {
        guard let sessionID, let entry = entries[sessionID], entry.isReady else { return 20 }
        return entry.peripheral.maximumWriteValueLength(for: .withoutResponse)
    }

    /// Queues relative pointer motion. Deltas are summed and sent as fast as
    /// the link accepts them, so the cursor keeps up without building a backlog.
    func sendMove(dx: Double, dy: Double) {
        pendingDX += dx
        pendingDY += dy
        flushMove()
    }

    /// Queues scrolling, summed the same way as pointer motion.
    func sendScroll(dx: Double, dy: Double) {
        pendingScrollDX += dx
        pendingScrollDY += dy
        flushMove()
    }

    /// - Parameter force: send even if the transmit queue is full, with response.
    private func flushMove(force: Bool = false) {
        guard let sessionID, let entry = entries[sessionID], entry.isReady,
              let command = entry.command else { return }
        let limit = entry.peripheral.maximumWriteValueLength(for: .withoutResponse)

        if pendingDX != 0 || pendingDY != 0, force || entry.peripheral.canSendWriteWithoutResponse {
            let type: CBCharacteristicWriteType = entry.peripheral.canSendWriteWithoutResponse ? .withoutResponse : .withResponse
            var wire = PointerMessage.move(dx: pendingDX, dy: pendingDY).wireString
            if wire.utf8.count > limit {
                // Smallest possible MTU: whole points still fit.
                wire = String(format: "ptr:m:%.0f,%.0f", pendingDX, pendingDY)
            }
            pendingDX = 0
            pendingDY = 0
            if let data = wire.data(using: .utf8), data.count <= limit {
                entry.peripheral.writeValue(data, for: command, type: type)
            }
        }

        if pendingScrollDX != 0 || pendingScrollDY != 0, force || entry.peripheral.canSendWriteWithoutResponse {
            let type: CBCharacteristicWriteType = entry.peripheral.canSendWriteWithoutResponse ? .withoutResponse : .withResponse
            var wire = PointerMessage.scroll(dx: pendingScrollDX, dy: pendingScrollDY).wireString
            if wire.utf8.count > limit {
                wire = String(format: "ptr:sc:%.0f,%.0f", pendingScrollDX, pendingScrollDY)
            }
            pendingScrollDX = 0
            pendingScrollDY = 0
            if let data = wire.data(using: .utf8), data.count <= limit {
                entry.peripheral.writeValue(data, for: command, type: type)
            }
        }
    }

    private func resetPendingMove() {
        pendingDX = 0
        pendingDY = 0
        pendingScrollDX = 0
        pendingScrollDY = 0
    }

    private func sendHello(_ entry: Entry) {
        guard let command = entry.command else { return }
        // Must fit one packet: the Mac doesn't reassemble long writes.
        let limit = entry.peripheral.maximumWriteValueLength(for: .withoutResponse)
        var hello = BluetoothServiceConfig.helloPrefix + deviceName
        while hello.utf8.count > limit, hello.count > BluetoothServiceConfig.helloPrefix.count {
            hello.removeLast()
        }
        guard let data = hello.data(using: .utf8) else { return }
        entry.peripheral.writeValue(data, for: command, type: .withResponse)
    }
}

// MARK: - CBCentralManagerDelegate
extension BluetoothCentralTransport: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            onStateChanged?("On")
            scanIfReady()
        case .poweredOff:
            resetAfterPowerLoss()
            onStateChanged?("Bluetooth is off")
        case .unauthorized:
            resetAfterPowerLoss()
            onStateChanged?("Not allowed (Settings › Deck › Bluetooth)")
        case .unsupported:
            onStateChanged?("Not supported on this device")
        case .resetting, .unknown:
            resetAfterPowerLoss()
            onStateChanged?("Starting…")
        @unknown default:
            onStateChanged?("Unknown")
        }
    }

    /// Every peripheral object is invalid once Bluetooth goes away.
    private func resetAfterPowerLoss() {
        isScanning = false
        if let sessionID, let entry = entries[sessionID] {
            linkDown(entry)
        }
        entries.removeAll()
        publishMacs()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let entry: Entry
        if let existing = entries[peripheral.identifier] {
            entry = existing
        } else {
            entry = Entry(peripheral: peripheral)   // Keeps the peripheral alive
            entry.name = knownNames[peripheral.identifier]
            entries[peripheral.identifier] = entry
            if entry.name != nil { publishMacs() }
        }
        entry.lastSeen = Date()
        if !entry.advertisesName, advertisementData[CBAdvertisementDataLocalNameKey] != nil {
            entry.advertisesName = true
            publishMacs()
        }

        // The advertisement only fits a few characters of name, so connect
        // briefly to read the full one before listing this Mac.
        guard entry.name == nil, entry.purpose == .idle, Date() >= entry.nextResolveAt else { return }
        entry.purpose = .resolving
        central.connect(peripheral, options: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + resolveTimeout) { [weak self, weak entry] in
            guard let self, let entry, entry.purpose == .resolving, entry.name == nil else { return }
            self.fail(entry)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let entry = entries[peripheral.identifier], entry.purpose != .idle else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.delegate = self
        peripheral.discoverServices([BluetoothServiceConfig.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard let entry = entries[peripheral.identifier] else { return }
        linkDown(entry)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard let entry = entries[peripheral.identifier] else { return }
        linkDown(entry)
    }
}

// MARK: - CBPeripheralDelegate
extension BluetoothCentralTransport: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let entry = entries[peripheral.identifier], entry.purpose != .idle else { return }
        guard error == nil,
              let service = peripheral.services?.first(where: { $0.uuid == BluetoothServiceConfig.serviceUUID }) else {
            fail(entry)
            return
        }
        peripheral.discoverCharacteristics(
            [BluetoothServiceConfig.commandUUID, BluetoothServiceConfig.ackUUID, BluetoothServiceConfig.nameUUID],
            for: service
        )
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let entry = entries[peripheral.identifier], entry.purpose != .idle else { return }
        let characteristics = service.characteristics ?? []
        entry.command = characteristics.first { $0.uuid == BluetoothServiceConfig.commandUUID }
        entry.ack = characteristics.first { $0.uuid == BluetoothServiceConfig.ackUUID }
        let name = characteristics.first { $0.uuid == BluetoothServiceConfig.nameUUID }

        guard error == nil, entry.command != nil, entry.ack != nil else {
            fail(entry)
            return
        }

        if entry.name == nil, let name {
            peripheral.readValue(for: name)   // Continues in didUpdateValueFor
        } else {
            continueAfterName(entry)
        }
    }

    private func continueAfterName(_ entry: Entry) {
        switch entry.purpose {
        case .session:
            guard let ack = entry.ack else {
                fail(entry)
                return
            }
            entry.peripheral.setNotifyValue(true, for: ack)
        case .resolving:
            // Got what we came for; free the link until the user picks this Mac.
            entry.purpose = .idle
            entry.command = nil
            entry.ack = nil
            central?.cancelPeripheralConnection(entry.peripheral)
        case .idle:
            break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let entry = entries[peripheral.identifier] else { return }

        if characteristic.uuid == BluetoothServiceConfig.ackUUID {
            guard error == nil, peripheral.identifier == sessionID else { return }
            onAlive?()
            if characteristic.value == Data(PointerMessage.snapped.utf8) { onSnap?() }
            if characteristic.value == Data(PointerMessage.canDrag.utf8) { onCanDrag?() }
            return
        }

        guard characteristic.uuid == BluetoothServiceConfig.nameUUID else { return }
        if entry.name == nil {
            guard error == nil, let data = characteristic.value,
                  let name = String(data: data, encoding: .utf8), !name.isEmpty else {
                fail(entry)
                return
            }
            entry.name = name
            knownNames[peripheral.identifier] = name
            publishMacs()
        }
        continueAfterName(entry)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BluetoothServiceConfig.ackUUID,
              let entry = entries[peripheral.identifier], entry.purpose == .session, !entry.isReady else { return }
        guard error == nil, characteristic.isNotifying else {
            fail(entry)
            return
        }
        connectTimer?.invalidate()
        connectTimer = nil
        entry.isReady = true
        sendHello(entry)
        onConnected?(entry.name ?? "Mac")
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        // A write response means the Mac received it.
        guard error == nil, peripheral.identifier == sessionID else { return }
        onAlive?()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral.identifier == sessionID else { return }
        flushMove()
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // The Mac withdrew the Deck service ("Stop Listening" or quit).
        guard invalidatedServices.contains(where: { $0.uuid == BluetoothServiceConfig.serviceUUID }),
              let entry = entries[peripheral.identifier], entry.purpose == .session else { return }
        fail(entry)
    }
}
#endif
