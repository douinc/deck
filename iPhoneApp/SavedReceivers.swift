import SwiftUI

// MARK: - Saved Receivers
/// The Deck USB receivers this iPhone has used, with the user's own names.
/// Several receivers in one place otherwise differ only in the last four
/// characters of "Deck USB 3F2A". That name is fixed in the hardware and stays
/// the receiver's identity everywhere else; a nickname is only for display.
final class SavedReceivers: ObservableObject {
    static let shared = SavedReceivers()
    static let storageKey = "savedUSBReceivers"
    static let maxNameLength = 40

    /// Nickname by receiver name, empty for one that wasn't given any
    @Published private(set) var nicknames: [String: String]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        nicknames = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
    }

    /// What to call the receiver on screen
    func title(for name: String) -> String {
        guard let nickname = nicknames[name], !nickname.isEmpty else { return name }
        return nickname
    }

    /// Keeps a receiver in the list, once it was connected
    func remember(_ name: String) {
        guard nicknames[name] == nil else { return }
        nicknames[name] = ""
        save()
    }

    /// An empty nickname brings the receiver's own name back
    func setNickname(_ nickname: String, for name: String) {
        nicknames[name] = String(nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        save()
    }

    func forget(_ name: String) {
        nicknames[name] = nil
        save()
    }

    private func save() { defaults.set(nicknames, forKey: Self.storageKey) }
}

// MARK: - Receivers View
/// Names the Deck USB receivers and forgets old ones. Shows the saved ones and
/// any other in range, so a receiver can be named before it is ever used.
struct ReceiversView: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject private var saved = SavedReceivers.shared
    @State private var renaming: String?
    @State private var draft = ""

    private var nearby: Set<String> {
        Set(connectionManager.availableMacs.filter { $0.kind == .usb }.map(\.displayName))
    }

    private var names: [String] {
        Set(saved.nicknames.keys).union(nearby).sorted {
            let order = saved.title(for: $0).localizedStandardCompare(saved.title(for: $1))
            return order == .orderedSame ? $0 < $1 : order == .orderedAscending
        }
    }

    var body: some View {
        List {
            Section {
                if names.isEmpty {
                    Text("Receivers appear here once they are plugged in nearby or you have connected to them.")
                        .foregroundStyle(.secondary)
                }
                ForEach(names, id: \.self) { name in
                    Button {
                        draft = saved.nicknames[name] ?? ""
                        renaming = name
                    } label: {
                        row(name)
                    }
                    .tint(.primary)
                    .swipeActions {
                        if saved.nicknames[name] != nil {
                            Button("Forget", role: .destructive) { saved.forget(name) }
                        }
                    }
                }
            } footer: {
                Text("Tap a receiver to name it. Names stay on this phone. To tell receivers apart, connect to one: its light turns green.")
            }
        }
        .navigationTitle("USB Receivers")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Receiver Name", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { name in
            TextField(name, text: $draft)
            Button("Cancel", role: .cancel) { }
            Button("Save") { saved.setNickname(draft, for: name) }
        } message: { name in
            Text(verbatim: name)
        }
    }

    private func row(_ name: String) -> some View {
        HStack(spacing: 12) {
            ReceiverIcon(kind: .usb, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: saved.title(for: name))
                if saved.title(for: name) != name {
                    Text(verbatim: name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer()
            // Deck stops looking around while connected, so only the connected
            // receiver has a state then
            if connectionManager.connectedMacName == name {
                Text("Connected").foregroundStyle(.green)
            } else if !connectionManager.isConnected, nearby.contains(name) {
                Text("Nearby").foregroundStyle(.secondary)
            }
        }
        .font(.body)
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}
