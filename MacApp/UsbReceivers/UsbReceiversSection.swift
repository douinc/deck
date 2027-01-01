import SwiftUI

/// Settings → USB Receivers
struct UsbReceiversSection: View {
    @ObservedObject var service: UsbReceiverService

    var body: some View {
        Section("USB Receivers") {
            if service.receivers.isEmpty {
                Text("Plug a Deck USB receiver into this Mac to see its firmware version and update it.")
                    .foregroundStyle(.secondary)
            }
            ForEach(service.receivers) { receiver in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(verbatim: receiver.name ?? "Deck USB")
                            detail(receiver).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        action(receiver)
                    }
                    switch service.progress[receiver.id] {
                    case .updating(let done):
                        ProgressView(value: done)
                        Text("Updating… Keep the receiver plugged in.").font(.caption).foregroundStyle(.secondary)
                    case .failed(.notStarted):
                        problem("The update didn't start, and the receiver works as before. Unplug it, plug it in and try again.")
                    case .failed(.interrupted):
                        problem("The update didn't finish. Try again. If that doesn't help, unplug the receiver and plug it in first.")
                    case nil:
                        EmptyView()
                    }
                }
            }
        }
    }

    private func problem(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ receiver: UsbReceiver) -> Text {
        switch receiver.firmware {
        case .running(let version): Text("Firmware \(version.description)")
        case .missing: Text("Waiting for firmware")
        }
    }

    @ViewBuilder
    private func action(_ receiver: UsbReceiver) -> some View {
        if service.isUpdating(receiver) || service.missing.contains(receiver.id) {
            EmptyView()
        } else if let firmware = service.firmware, service.needsUpdate(receiver) {
            Button(receiver.firmware == .missing ? "Install \(firmware.version.description)" : "Update to \(firmware.version.description)") {
                service.update(receiver)
            }
        } else {
            Label("Up to date", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }
}
