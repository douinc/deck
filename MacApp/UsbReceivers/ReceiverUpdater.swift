import Foundation

/// Writes firmware to a receiver over its USB serial port. Blocks; run it off
/// the main thread.
struct ReceiverUpdater {
    enum Failure: Error {
        /// Nothing was written: the receiver still works as before.
        case notStarted
        /// The receiver now waits for firmware. Trying again fixes it.
        case interrupted
    }

    let firmware: ReceiverFirmware
    /// 0 to 1
    let onProgress: (Double) -> Void

    func update(_ receiver: UsbReceiver) throws {
        if receiver.firmware != .missing {
            // Opening the port at 1200 baud and closing it restarts the board into its bootloader
            guard let path = receiver.serialPort, let port = SerialPort(path: path, speed: 1200) else { throw Failure.notStarted }
            Thread.sleep(forTimeInterval: 0.1)
            port.close()
        }
        guard let bootloader = wait(seconds: 10, for: receiver.id, until: { $0.firmware == .missing && $0.serialPort != nil }),
              let path = bootloader.serialPort else { throw Failure.notStarted }
        Thread.sleep(forTimeInterval: 0.5)  // The port exists a little before it can be used
        guard let port = SerialPort(path: path, speed: speed_t(B115200)) else { throw Failure.interrupted }
        defer { port.close() }

        try write(to: port)
        port.close()
        guard wait(seconds: 15, for: receiver.id, until: { $0.firmware == .running(firmware.version) }) != nil
        else { throw Failure.interrupted }
    }

    private func write(to port: SerialPort) throws {
        let image = firmware.image
        var sequence: UInt8 = 0
        func send(_ payload: Data) throws {
            sequence = (sequence + 1) % 8
            let frame = DfuPacket.frame(payload, sequence: sequence)
            for _ in 0..<3 {
                guard port.write(frame) else { break }
                if port.readAcknowledgement(of: sequence, seconds: 1) { return }
            }
            throw Failure.interrupted
        }

        // The bootloader doesn't answer while it erases and writes flash, so
        // give it the longest time the chip takes (see adafruit-nrfutil)
        try send(DfuPacket.start(imageSize: image.count))
        Thread.sleep(forTimeInterval: max(0.5, Double(image.count / 4096 + 1) * 0.0897))
        try send(DfuPacket.initialize(image: image))
        for (index, offset) in stride(from: 0, to: image.count, by: DfuPacket.dataSize).enumerated() {
            try send(DfuPacket.data(image[offset..<min(offset + DfuPacket.dataSize, image.count)]))
            if index % 8 == 0 { Thread.sleep(forTimeInterval: 0.1024) }
            onProgress(Double(offset) / Double(image.count))
        }
        Thread.sleep(forTimeInterval: 0.1024)
        try send(DfuPacket.stop)
        onProgress(1)
    }

    private func wait(seconds: Double, for id: Int, until ready: (UsbReceiver) -> Bool) -> UsbReceiver? {
        let end = Date() + seconds
        repeat {
            if let receiver = UsbReceiver.connected().first(where: { $0.id == id }), ready(receiver) { return receiver }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        return nil
    }
}

private final class SerialPort {
    private var file: Int32

    init?(path: String, speed: speed_t) {
        file = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard file >= 0 else { return nil }
        var settings = termios()
        guard ioctl(file, TIOCEXCL) == 0, tcgetattr(file, &settings) == 0 else { close(); return nil }
        cfmakeraw(&settings)
        settings.c_cflag |= tcflag_t(CLOCAL | CREAD | HUPCL)
        cfsetspeed(&settings, speed)
        guard tcsetattr(file, TCSANOW, &settings) == 0 else { close(); return nil }
    }

    deinit { close() }

    func close() {
        if file >= 0 { Darwin.close(file) }
        file = -1
    }

    func write(_ data: Data) -> Bool {
        var rest = data[...]
        let end = Date() + 2
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
            if count > 0 {
                rest = rest.dropFirst(count)
            } else if errno == EAGAIN, Date() < end {
                var wait = pollfd(fd: file, events: Int16(POLLOUT), revents: 0)
                poll(&wait, 1, 100)
            } else {
                return false
            }
        }
        return true
    }

    func readAcknowledgement(of sequence: UInt8, seconds: Double) -> Bool {
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 64)
        let end = Date() + seconds
        while Date() < end {
            var wait = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
            guard poll(&wait, 1, 50) > 0 else { continue }
            let count = Darwin.read(file, &buffer, buffer.count)
            if count > 0 { received += buffer[..<count] } else if count == 0 || errno != EAGAIN { return false }
            if let next = DfuPacket.acknowledged(received) { return next == (sequence + 1) % 8 }
        }
        return false
    }
}
