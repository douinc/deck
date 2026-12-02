import Foundation
import CoreBluetooth

/// Bluetooth LE side-channel for networks where MultipeerConnectivity can't
/// connect (client-isolated Wi-Fi, no Wi-Fi at all).
///
/// The Mac is the peripheral: it advertises the Deck service and the iPhone
/// connects and writes the same wire strings it would send over MCSession.
/// All callbacks are delivered on the main queue.
final class BluetoothPeripheralTransport: NSObject {

    /// A wire string arrived. Call `reply` to send a keepalive ack back to the
    /// iPhone that sent it.
    var onMessage: ((_ wireString: String, _ deviceName: String, _ reply: @escaping () -> Void) -> Void)?
    /// Names of the iPhones currently connected over Bluetooth.
    var onDevicesChanged: (([String]) -> Void)?
    /// Human-readable state for the debug window.
    var onStateChanged: ((String) -> Void)?

    private struct Device {
        let central: CBCentral
        var name: String
        var lastSeen: Date
    }

    private let displayName: String
    private var manager: CBPeripheralManager?
    private var ackCharacteristic: CBMutableCharacteristic?
    private var serviceAdded = false
    private var wantsAdvertising = false
    private var devices: [UUID: Device] = [:]
    private var pruneTimer: Timer?

    /// A Bluetooth central that stops talking (iPhone app suspended, walked out
    /// of range) doesn't always unsubscribe, so drop it after ~5 missed 3s
    /// keepalives — the same threshold as the MultipeerConnectivity watchdog.
    private let staleTimeout: TimeInterval = 15.0

    init(displayName: String) {
        self.displayName = displayName
        super.init()
    }

    deinit {
        pruneTimer?.invalidate()
    }

    // MARK: - Public Methods

    /// Starts (or restarts) advertising. The first call creates the peripheral
    /// manager, which is what triggers the macOS Bluetooth permission prompt.
    func start() {
        wantsAdvertising = true
        guard let manager else {
            // Advertising begins from `peripheralManagerDidUpdateState`.
            manager = CBPeripheralManager(delegate: self, queue: nil)
            return
        }
        advertiseIfReady(restart: true)
    }

    /// Stops advertising and withdraws the service, so an iPhone that is still
    /// connected at the Bluetooth level can no longer send commands.
    func stop() {
        wantsAdvertising = false
        pruneTimer?.invalidate()
        pruneTimer = nil
        if let manager, manager.state == .poweredOn {
            manager.stopAdvertising()
            manager.removeAllServices()
        }
        serviceAdded = false
        ackCharacteristic = nil
        dropAllDevices()
        onStateChanged?("Stopped")
    }

    // MARK: - Advertising

    private func advertiseIfReady(restart: Bool = false) {
        guard wantsAdvertising, let manager, manager.state == .poweredOn else { return }

        guard serviceAdded else {
            let command = CBMutableCharacteristic(
                type: BluetoothServiceConfig.commandUUID,
                properties: [.write, .writeWithoutResponse],
                value: nil,
                permissions: [.writeable]
            )
            let ack = CBMutableCharacteristic(
                type: BluetoothServiceConfig.ackUUID,
                properties: [.notify],
                value: nil,
                permissions: [.readable]
            )
            let name = CBMutableCharacteristic(
                type: BluetoothServiceConfig.nameUUID,
                properties: [.read],
                value: Data(displayName.utf8),
                permissions: [.readable]
            )
            let service = CBMutableService(type: BluetoothServiceConfig.serviceUUID, primary: true)
            service.characteristics = [command, ack, name]
            ackCharacteristic = ack
            // Advertising continues from `didAdd service`.
            manager.add(service)
            return
        }

        if manager.isAdvertising {
            // A restart (e.g. after wake) refreshes a possibly stale advertisement.
            guard restart else { return }
            manager.stopAdvertising()
        }
        manager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [BluetoothServiceConfig.serviceUUID],
            CBAdvertisementDataLocalNameKey: RemoteServiceConfig.displayName
        ])
    }

    // MARK: - Devices

    private func touch(_ central: CBCentral) {
        if devices[central.identifier] != nil {
            devices[central.identifier]?.lastSeen = Date()
            return
        }
        devices[central.identifier] = Device(central: central, name: "iPhone", lastSeen: Date())
        // Pointer moves arrive at up to 60 Hz; ask for the shortest interval.
        manager?.setDesiredConnectionLatency(.low, for: central)
        startPruneTimer()
        publishDevices()
    }

    private func remove(_ central: CBCentral) {
        guard devices.removeValue(forKey: central.identifier) != nil else { return }
        publishDevices()
    }

    private func dropAllDevices() {
        guard !devices.isEmpty else { return }
        devices.removeAll()
        publishDevices()
    }

    private func publishDevices() {
        onDevicesChanged?(devices.values.map(\.name).sorted())
    }

    private func startPruneTimer() {
        guard pruneTimer == nil else { return }
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.pruneStaleDevices()
        }
    }

    private func pruneStaleDevices() {
        let cutoff = Date().addingTimeInterval(-staleTimeout)
        let stale = devices.filter { $0.value.lastSeen < cutoff }.map(\.key)
        guard !stale.isEmpty else { return }
        stale.forEach { devices.removeValue(forKey: $0) }
        publishDevices()
    }

    private func sendAck(to central: CBCentral) {
        guard let manager, let ackCharacteristic,
              let data = RemoteCommand.keepaliveAck.rawValue.data(using: .utf8) else { return }
        // Returns false when the transmit queue is full; a missed ack is fine,
        // the write response already told the iPhone the keepalive landed.
        _ = manager.updateValue(data, for: ackCharacteristic, onSubscribedCentrals: [central])
    }
}

// MARK: - CBPeripheralManagerDelegate
extension BluetoothPeripheralTransport: CBPeripheralManagerDelegate {

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            onStateChanged?("On")
            advertiseIfReady()
        case .poweredOff:
            resetAfterPowerLoss()
            onStateChanged?("Bluetooth is off")
        case .unauthorized:
            resetAfterPowerLoss()
            onStateChanged?("Not allowed (System Settings › Privacy & Security › Bluetooth)")
        case .unsupported:
            onStateChanged?("Not supported on this Mac")
        case .resetting, .unknown:
            resetAfterPowerLoss()
            onStateChanged?("Starting…")
        @unknown default:
            onStateChanged?("Unknown")
        }
    }

    /// The system clears published services whenever Bluetooth goes away, so
    /// they have to be added again once it comes back.
    private func resetAfterPowerLoss() {
        serviceAdded = false
        ackCharacteristic = nil
        dropAllDevices()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            onStateChanged?("Service error: \(error.localizedDescription)")
            return
        }
        serviceAdded = true
        advertiseIfReady()
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            onStateChanged?("Advertising error: \(error.localizedDescription)")
        } else {
            onStateChanged?("Advertising")
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard wantsAdvertising, characteristic.uuid == BluetoothServiceConfig.ackUUID else { return }
        touch(central)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard characteristic.uuid == BluetoothServiceConfig.ackUUID else { return }
        remove(central)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        guard wantsAdvertising else {
            peripheral.respond(to: first, withResult: .writeNotPermitted)
            return
        }

        for request in requests where request.characteristic.uuid == BluetoothServiceConfig.commandUUID {
            guard let data = request.value, let string = String(data: data, encoding: .utf8) else { continue }
            let central = request.central
            touch(central)

            if string.hasPrefix(BluetoothServiceConfig.helloPrefix) {
                let name = String(string.dropFirst(BluetoothServiceConfig.helloPrefix.count))
                if !name.isEmpty, devices[central.identifier]?.name != name {
                    devices[central.identifier]?.name = name
                    publishDevices()
                }
                continue
            }

            let deviceName = devices[central.identifier]?.name ?? "iPhone"
            onMessage?(string, deviceName) { [weak self] in
                self?.sendAck(to: central)
            }
        }

        // One response covers the whole batch. It is ignored for writes that
        // were sent without response.
        peripheral.respond(to: first, withResult: .success)
    }
}
