import PhotosUI
import SwiftUI

// MARK: - Saved Receivers
/// The Deck USB receivers this iPhone has used, with the user's own names
/// and icons.
/// Several receivers in one place otherwise differ only in the last four
/// characters of "Deck USB 3F2A". That name is fixed in the hardware and stays
/// the receiver's identity everywhere else; a nickname and an icon are only for display.
final class SavedReceivers: ObservableObject {
    static let shared = SavedReceivers()
    static let storageKey = "savedUSBReceivers"
    static let iconsKey = "savedUSBReceiverIcons"
    static let maxNameLength = 40

    /// Nickname by receiver name, empty for one that wasn't given any
    @Published private(set) var nicknames: [String: String]
    /// Only for receivers whose icon the user picked
    @Published private(set) var icons: [String: CustomIcon] = [:]
    /// The same icons as stored: an emoji, or the data of a small photo
    private var storedIcons: [String: Any]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        nicknames = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
        storedIcons = defaults.dictionary(forKey: Self.iconsKey) ?? [:]
        icons = storedIcons.compactMapValues(CustomIcon.init(stored:))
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

    func setEmoji(_ emoji: String, for name: String) { setIcon(emoji, for: name) }

    /// False if the data isn't a picture
    func setPhoto(_ data: Data, for name: String) -> Bool {
        guard let small = CustomIcon.thumbnail(data) else { return false }
        setIcon(small, for: name)
        return true
    }

    /// Brings the Deck logo back
    func removeIcon(for name: String) { setIcon(nil, for: name) }

    private func setIcon(_ stored: Any?, for name: String) {
        storedIcons[name] = stored
        icons[name] = stored.flatMap(CustomIcon.init(stored:))
        defaults.set(storedIcons, forKey: Self.iconsKey)
        if stored != nil { remember(name) }
    }

    func forget(_ name: String) {
        removeIcon(for: name)
        nicknames[name] = nil
        save()
    }

    private func save() { defaults.set(nicknames, forKey: Self.storageKey) }
}

// MARK: - Custom Icon
enum CustomIcon {
    case emoji(String)
    case photo(UIImage)

    init?(stored: Any) {
        if let emoji = stored as? String {
            self = .emoji(emoji)
        } else if let data = stored as? Data, let image = UIImage(data: data) {
            self = .photo(image)
        } else {
            return nil
        }
    }

    /// The middle square of a picture, small enough to keep in the settings
    static func thumbnail(_ data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let side: CGFloat = 264
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
            .jpegData(withCompressionQuality: 0.8) { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: side, height: side))
                image.draw(in: CGRect(origin: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), size: size))
            }
    }

    /// The last emoji in what was typed, or nil if there is none
    static func lastEmoji(in text: String) -> String? {
        text.last { character in
            let scalars = character.unicodeScalars
            guard let first = scalars.first else { return false }
            // Digits count as emoji too, but only become one with a variation selector
            return first.properties.isEmojiPresentation || (first.properties.isEmoji && scalars.count > 1)
        }.map(String.init)
    }
}

// MARK: - Receivers View
/// Names the Deck USB receivers, gives them icons and forgets old ones. Shows the saved ones and
/// any other in range, so a receiver can be named before it is ever used.
struct ReceiversView: View {
    @ObservedObject var connectionManager: iPhoneConnectionManager
    @ObservedObject private var saved = SavedReceivers.shared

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
                    NavigationLink {
                        ReceiverEditor(name: name)
                    } label: {
                        row(name)
                    }
                    .swipeActions {
                        if saved.nicknames[name] != nil {
                            Button("Forget", role: .destructive) { saved.forget(name) }
                        }
                    }
                }
            } footer: {
                Text("Tap a receiver to change its name or icon. Both stay on this phone. To tell receivers apart, connect to one: its light turns green.")
            }
        }
        .navigationTitle("USB Receivers")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ name: String) -> some View {
        HStack(spacing: 12) {
            ReceiverIcon(kind: .usb, size: 32, name: name)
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

// MARK: - Receiver Editor
/// Name and icon of one receiver. Changes are saved as they are made.
private struct ReceiverEditor: View {
    let name: String
    @ObservedObject private var saved = SavedReceivers.shared
    @Environment(\.dismiss) private var dismiss
    @State private var nickname: String
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoFailed = false

    private static let suggestions = ["🎤", "🎓", "🏫", "🏢", "🏠", "💻", "📽️", "🎬", "⭐️", "❤️", "🚀"]

    init(name: String) {
        self.name = name
        _nickname = State(initialValue: SavedReceivers.shared.nicknames[name] ?? "")
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    ReceiverIcon(kind: .usb, size: 88, name: name)
                    Text(verbatim: name)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)

            Section("Receiver Name") {
                TextField(name, text: $nickname)
                    .submitLabel(.done)
                    .onChange(of: nickname) { _, new in saved.setNickname(new, for: name) }
            }

            Section("Icon") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 10) {
                    choice(isSelected: saved.icons[name] == nil) {
                        saved.removeIcon(for: name)
                    } label: {
                        ReceiverIcon(kind: .usb, size: 30)
                    }
                    .accessibilityLabel(Text("Deck logo"))
                    ForEach(emojis, id: \.self) { emoji in
                        choice(isSelected: selectedEmoji == emoji) {
                            saved.setEmoji(emoji, for: name)
                        } label: {
                            Text(verbatim: emoji).font(.system(size: 26))
                        }
                    }
                    Image(systemName: "plus.circle")
                        .font(.system(size: 26))
                        .foregroundStyle(.blue)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                        .overlay {
                            EmojiKeyboardField(label: String(localized: "More emoji")) { saved.setEmoji($0, for: name) }
                        }
                }
                .padding(.vertical, 4)
                // Runs outside the app, so it needs no access to the photo library
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label("Choose Photo", systemImage: "photo")
                }
            }

            if saved.nicknames[name] != nil {
                Section {
                    Button("Forget", role: .destructive) {
                        saved.forget(name)
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: saved.title(for: name)))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: pickedPhoto) {
            guard let pickedPhoto else { return }
            let data = try? await pickedPhoto.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { return }
            photoFailed = !(data.map { saved.setPhoto($0, for: name) } ?? false)
            self.pickedPhoto = nil
        }
        .alert("This photo couldn’t be opened.", isPresented: $photoFailed) { }
    }

    /// The suggestions, and the chosen emoji if it isn't one of them
    private var emojis: [String] {
        guard let selectedEmoji, !Self.suggestions.contains(selectedEmoji) else { return Self.suggestions }
        return Self.suggestions + [selectedEmoji]
    }

    private var selectedEmoji: String? {
        if case .emoji(let emoji) = saved.icons[name] { return emoji }
        return nil
    }

    private func choice(isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button {
            action()
        } label: {
            label()
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(isSelected ? 0.18 : 0), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.blue, lineWidth: isSelected ? 2 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Emoji Keyboard Field
/// An invisible text field that opens the emoji keyboard when tapped, and
/// closes it once an emoji is picked. If the user removed that keyboard, their
/// usual one opens, which can only pick what counts as an emoji.
private struct EmojiKeyboardField: UIViewRepresentable {
    let label: String
    let onPick: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.delegate = context.coordinator
        field.tintColor = .clear
        field.textColor = .clear
        field.autocorrectionType = .no
        field.accessibilityLabel = label
        field.accessibilityTraits = .button
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) { context.coordinator.onPick = onPick }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var onPick: (String) -> Void

        init(onPick: @escaping (String) -> Void) { self.onPick = onPick }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if let emoji = CustomIcon.lastEmoji(in: string) {
                onPick(emoji)
                field.resignFirstResponder()
            }
            return false
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return false
        }
    }

    private final class Field: UITextField {
        // Without an identifier, iOS doesn't ask for the input mode
        override var textInputContextIdentifier: String? { "" }
        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
        }
    }
}
