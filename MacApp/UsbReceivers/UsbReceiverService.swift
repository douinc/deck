import Foundation
import IOKit

/// The Deck USB receivers plugged into this Mac, and updating their firmware.
final class UsbReceiverService: ObservableObject {
    static let shared = UsbReceiverService()

    enum Progress: Equatable {
        case updating(Double)
        case failed(ReceiverUpdater.Failure)
    }

    @Published private(set) var receivers: [UsbReceiver] = []
    /// By port
    @Published private(set) var progress: [Int: Progress] = [:]
    /// Still listed because of their `progress`, but not on USB right now
    @Published private(set) var missing: Set<Int> = []

    let firmware = ReceiverFirmware.bundled

    private var notifications: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []

    func start() {
        guard notifications == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in [kIOMatchedNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(port, event, IOServiceMatching("IOUSBHostDevice"), { context, iterator in
                // Emptying the iterator asks for the next notification
                while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
                Unmanaged<UsbReceiverService>.fromOpaque(context!).takeUnretainedValue().devicesChanged()
            }, context, &iterator)
            while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
            iterators.append(iterator)
        }
        refresh()
    }

    func needsUpdate(_ receiver: UsbReceiver) -> Bool {
        guard let firmware else { return false }
        switch receiver.firmware {
        case .running(let version): return version < firmware.version
        case .missing: return true
        }
    }

    /// Worth a menu item. A board in its bootloader may be someone's own project.
    var hasUpdate: Bool {
        receivers.contains { $0.firmware != .missing && needsUpdate($0) }
    }

    func update(_ receiver: UsbReceiver) {
        guard let firmware, !isUpdating(receiver) else { return }
        progress[receiver.id] = .updating(0)
        DispatchQueue.global(qos: .userInitiated).async {
            let updater = ReceiverUpdater(firmware: firmware) { done in
                DispatchQueue.main.async { self.progress[receiver.id] = .updating(done) }
            }
            let result = Result { try updater.update(receiver) }
            DispatchQueue.main.async {
                switch result {
                case .success: self.progress[receiver.id] = nil
                case .failure(let error): self.progress[receiver.id] = .failed(error as? ReceiverUpdater.Failure ?? .interrupted)
                }
                self.refresh()
            }
        }
    }

    func isUpdating(_ receiver: UsbReceiver) -> Bool {
        if case .updating = progress[receiver.id] { return true }
        return false
    }

    private func devicesChanged() {
        refresh()
        // The device appears before its name and serial port do
        for delay in [0.5, 2] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.refresh() } }
    }

    private func refresh() {
        var found = UsbReceiver.connected()
        let connected = Set(found.map(\.id))
        for old in receivers {
            if isUpdating(old) {
                // It restarts as something else meanwhile
                found.removeAll { $0.id == old.id }
                found.append(old)
            } else if progress[old.id] != nil {
                if !connected.contains(old.id) {
                    found.append(old)  // Say what to do until it is plugged in again
                } else if missing.contains(old.id) {
                    progress[old.id] = nil
                }
            }
        }
        found.sort { $0.id < $1.id }
        if found != receivers { receivers = found }
        let gone = Set(found.map(\.id)).subtracting(connected)
        if gone != missing { missing = gone }
    }
}
