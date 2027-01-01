import Foundation
import IOKit

/// A Deck USB receiver in one of this Mac's ports.
struct UsbReceiver: Identifiable, Equatable {
    enum Firmware: Equatable {
        case running(FirmwareVersion)
        /// The bootloader waits for firmware: an update was interrupted, or
        /// the reset button was pressed twice.
        case missing
    }

    /// The port. It stays the same when an update restarts the receiver.
    let id: Int
    /// `Deck USB XXXX`, as in the remotes. Unknown before firmware 1.1.0.
    let name: String?
    let firmware: Firmware
    let serialPort: String?

    /// Seeed's XIAO nRF52840: its bootloader, and boards running a program
    private static let vendor = 0x2886
    private static let bootloaders = [0x0044, 0x0045]

    static func connected() -> [UsbReceiver] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var receivers: [UsbReceiver] = []
        while case let device = IOIteratorNext(iterator), device != 0 {
            defer { IOObjectRelease(device) }
            if let receiver = UsbReceiver(device: device) { receivers.append(receiver) }
        }
        return receivers.sorted { $0.id < $1.id }
    }

    private init?(device: io_service_t) {
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(device, key as CFString, nil, 0)?.takeRetainedValue()
        }
        guard property("idVendor") as? Int == Self.vendor, let port = property("locationID") as? Int else { return nil }
        if property("USB Product Name") as? String == "Deck USB Receiver" {
            firmware = .running(FirmwareVersion(usb: property("bcdDevice") as? Int ?? 0x0100))
        } else if let product = property("idProduct") as? Int, Self.bootloaders.contains(product) {
            firmware = .missing
        } else {
            return nil  // Someone's XIAO with another program
        }
        id = port
        serialPort = IORegistryEntrySearchCFProperty(device, kIOServicePlane, "IOCalloutDevice" as CFString, nil,
                                                     IOOptionBits(kIORegistryIterateRecursively)) as? String
        name = Self.interfaceNames(of: device).first { $0.hasPrefix("Deck USB ") }
    }

    private static func interfaceNames(of device: io_service_t) -> [String] {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names: [String] = []
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            if let name = IORegistryEntryCreateCFProperty(child, "kUSBString" as CFString, nil, 0)?.takeRetainedValue() as? String {
                names.append(name)
            }
        }
        return names
    }
}
