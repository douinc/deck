import SwiftUI
import UIKit

/// Types on the Mac from the iPhone's own keyboard, so the keypad, dictation
/// and every input language work as they do anywhere else on the phone.
///
/// A hidden text field collects what the keyboard produces. Each change is
/// compared with what the Mac already has and sent as "backspace N, then type
/// this", which covers plain typing, Hangul composing in place, and dictation
/// revising its own words.
final class KeyboardController: ObservableObject {

    /// True while the keyboard is up
    @Published private(set) var isActive = false

    /// Modifiers held for the next key only
    @Published private(set) var armed: KeyboardMessage.Modifiers = []

    /// Text typed since the Mac's caret last moved. Only this much can be
    /// revised from the phone; it is also shown back to the presenter.
    @Published private(set) var draft = ""

    /// True while the message box is open: text is written on the phone
    /// first and reaches the Mac only when sent
    @Published private(set) var isComposing = false

    /// What is in the message box
    @Published fileprivate(set) var message = ""

    /// Where keyboard messages go (set by the view that owns the connection)
    var send: ((KeyboardMessage) -> Void)?

    fileprivate weak var field: UITextField?
    fileprivate weak var composeField: UITextField?

    private let haptics = Haptics.shared

    // MARK: - Session

    func open() {
        guard !isActive else { return }
        resetDraft()
        armed = []
        isComposing = false
        isActive = true
        haptics.prepare(.key)
        send?(.session(true))
    }

    func close() {
        guard isActive else { return }
        isActive = false
        isComposing = false
        armed = []
        message = ""
        resetDraft()
        send?(.session(false))
    }

    // MARK: - Keys

    /// A key from the bar above the keyboard. The arrow pad keeps the armed
    /// modifiers for as long as it is held, so ⇧ can select a run of text.
    func press(_ key: KeyboardMessage.Key, keepModifiers: Bool = false, isRepeat: Bool = false) {
        send?(.key(key, modifiers: armed))
        if !keepModifiers { armed = [] }
        resetDraft()
        haptics.play(isRepeat ? .tick : .key)
    }

    func toggle(_ modifier: KeyboardMessage.Modifiers) {
        armed.formSymmetricDifference(modifier)
        // Start clean so the next character arrives on its own rather than
        // merged into a syllable that is still composing.
        if !armed.isEmpty { resetDraft() }
        haptics.play(.key)
    }

    func releaseModifiers() {
        armed = []
    }

    /// The Mac's caret may be somewhere else now (a click, for one), so what
    /// was typed before can no longer be revised from here.
    func caretMoved() {
        resetDraft()
    }

    private func resetDraft() {
        draft = ""
        field?.text = ""
    }

    // MARK: - Message box

    /// Switches between typing straight onto the Mac and the message box.
    /// An unsent message is kept for the next time the box opens.
    func toggleCompose() {
        guard isActive else { return }
        isComposing.toggle()
        armed = []
        resetDraft()
        // Take the keyboard straight back so it never drops in between.
        // Going the other way, the message box takes it as it appears.
        if !isComposing { field?.becomeFirstResponder() }
        haptics.play(.key)
    }

    /// Types the message on the Mac in one go. With nothing written, it is Return.
    func sendMessage() {
        guard isActive else { return }
        if message.isEmpty {
            returnPressed()
        } else {
            send?(.edit(delete: 0, insert: message))
            message = ""
            composeField?.text = ""
        }
        haptics.play(.key)
    }

    // MARK: - Text field events

    fileprivate func textChanged(to text: String) {
        guard isActive, !isComposing, text != draft else { return }

        if !armed.isEmpty {
            if shortcutTyped(text) {
                resetDraft()
                return
            }
            armed = []
        }

        let shared = zip(draft, text).prefix { $0 == $1 }.count
        let delete = draft.count - shared
        let insert = String(text.dropFirst(shared))
        draft = text
        send?(.edit(delete: delete, insert: insert))
    }

    /// One character typed with modifiers armed is a shortcut, not text.
    /// Returns true when it was sent as one.
    fileprivate func shortcutTyped(_ text: String) -> Bool {
        guard isActive, !armed.isEmpty, text.count == 1, let character = text.first else { return false }
        send?(.shortcut(Self.latinKey(for: character), modifiers: armed))
        armed = []
        haptics.play(.key)
        return true
    }

    /// Backspace. Returns true when it was dealt with here, false to let the
    /// text field delete a character and report the change as usual.
    fileprivate func deletePressed() -> Bool {
        guard isActive else { return true }
        if !armed.isEmpty {
            send?(.key(.delete, modifiers: armed))
            armed = []
            resetDraft()
            haptics.play(.key)
            return true
        }
        if draft.isEmpty {
            // Nothing of ours left to remove: delete on the Mac regardless
            send?(.edit(delete: 1, insert: ""))
            return true
        }
        return false
    }

    fileprivate func returnPressed() {
        // Plain typing is left to the iPhone's own Keyboard Feedback setting
        if !armed.isEmpty { haptics.play(.key) }
        send?(.key(.return, modifiers: armed))
        armed = []
        resetDraft()
    }

    // MARK: - Shortcuts

    /// Shortcuts are named by Latin letters. With the Korean keyboard up,
    /// the key at C's position types ㅊ, so map 2-Set jamo back to their keys.
    private static func latinKey(for character: Character) -> Character {
        jamoKeys[character] ?? Character(String(character).lowercased())
    }

    private static let jamoKeys: [Character: Character] = [
        "ㅂ": "q", "ㅈ": "w", "ㄷ": "e", "ㄱ": "r", "ㅅ": "t", "ㅛ": "y", "ㅕ": "u", "ㅑ": "i", "ㅐ": "o", "ㅔ": "p",
        "ㅃ": "q", "ㅉ": "w", "ㄸ": "e", "ㄲ": "r", "ㅆ": "t", "ㅒ": "o", "ㅖ": "p",
        "ㅁ": "a", "ㄴ": "s", "ㅇ": "d", "ㄹ": "f", "ㅎ": "g", "ㅗ": "h", "ㅓ": "j", "ㅏ": "k", "ㅣ": "l",
        "ㅋ": "z", "ㅌ": "x", "ㅊ": "c", "ㅍ": "v", "ㅠ": "b", "ㅜ": "n", "ㅡ": "m"
    ]
}

// MARK: - Key Capture Field
/// The invisible text field that owns the system keyboard
struct KeyCaptureField: UIViewRepresentable {
    @ObservedObject var keyboard: KeyboardController

    func makeCoordinator() -> Coordinator {
        Coordinator(keyboard: keyboard)
    }

    func makeUIView(context: Context) -> CaptureTextField {
        let field = CaptureTextField()
        field.keyboard = keyboard
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)

        // Text lands on another machine, where silent rewrites would surprise:
        // send what was typed, and let the Mac app do its own correcting.
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.inlinePredictionType = .no
        field.keyboardAppearance = .dark
        field.textColor = .clear
        field.tintColor = .clear

        keyboard.field = field
        return field
    }

    func updateUIView(_ field: CaptureTextField, context: Context) {
        // The message box owns the keyboard while it is open
        guard (keyboard.isActive && !keyboard.isComposing) != field.isFirstResponder else { return }
        DispatchQueue.main.async {
            if keyboard.isActive {
                if !keyboard.isComposing { field.becomeFirstResponder() }
            } else {
                field.resignFirstResponder()
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        private let keyboard: KeyboardController

        init(keyboard: KeyboardController) {
            self.keyboard = keyboard
        }

        @objc func changed(_ field: UITextField) {
            // Japanese and Chinese input compose in marked text: wait for the commit
            guard field.markedTextRange == nil else { return }
            keyboard.textChanged(to: field.text ?? "")
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            keyboard.returnPressed()
            return false
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            // The system took the keyboard away, unless it only went to the message box
            guard !keyboard.isComposing else { return }
            keyboard.close()
        }
    }
}

final class CaptureTextField: UITextField {
    weak var keyboard: KeyboardController?

    override func deleteBackward() {
        if keyboard?.deletePressed() == true { return }
        super.deleteBackward()
        // Report it here too; a second report of the same text is ignored
        if markedTextRange == nil {
            keyboard?.textChanged(to: text ?? "")
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Opened before the field was on screen
        if window != nil, keyboard?.isActive == true {
            becomeFirstResponder()
        }
    }

    // Nothing to see or select in here
    override func caretRect(for position: UITextPosition) -> CGRect { .zero }
    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
}

// MARK: - Compose Field
/// The message box's text field. Unlike the capture field it is an ordinary,
/// visible one: caret, selection, paste and autocorrection all work, because
/// nothing reaches the Mac until the message is sent.
struct ComposeField: UIViewRepresentable {
    @ObservedObject var keyboard: KeyboardController

    func makeCoordinator() -> Coordinator {
        Coordinator(keyboard: keyboard)
    }

    func makeUIView(context: Context) -> ComposeTextField {
        let field = ComposeTextField()
        field.keyboard = keyboard
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)

        field.text = keyboard.message
        field.font = .systemFont(ofSize: 17)
        field.textColor = .white
        field.tintColor = .white
        field.keyboardAppearance = .dark
        field.returnKeyType = .send
        field.enablesReturnKeyAutomatically = false   // Return on an empty box is Return on the Mac
        field.attributedPlaceholder = NSAttributedString(
            string: String(localized: "Message your computer"),
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.4)]
        )
        field.accessibilityLabel = String(localized: "Message")

        keyboard.composeField = field
        return field
    }

    func updateUIView(_ field: ComposeTextField, context: Context) { }

    /// Fill the width on offer rather than growing with the text
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ComposeTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: 34)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        private let keyboard: KeyboardController

        init(keyboard: KeyboardController) {
            self.keyboard = keyboard
        }

        @objc func changed(_ field: UITextField) {
            keyboard.message = field.text ?? ""
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                       replacementString string: String) -> Bool {
            // With ⌘ or another modifier armed, the next character is a shortcut
            !keyboard.shortcutTyped(string)
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            keyboard.sendMessage()
            return false
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            // Still composing means the system took the keyboard away
            if keyboard.isComposing { keyboard.close() }
        }
    }
}

final class ComposeTextField: UITextField {
    weak var keyboard: KeyboardController?

    override func deleteBackward() {
        // Nothing left in the box: backspace on the Mac instead
        if (text ?? "").isEmpty {
            _ = keyboard?.deletePressed()
            return
        }
        super.deleteBackward()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Takes the keyboard over from the capture field without it dropping
        if window != nil, keyboard?.isComposing == true {
            becomeFirstResponder()
        }
    }
}

// MARK: - Key Panel
/// Sits on top of the system keyboard, so pointing, clicking and typing all
/// happen without putting the keyboard away.
///
/// The top row shows what is being typed, or the message box, with the pointer
/// beside it. Under it is a bar of three glass groups: ⌘ and the message box
/// toggle, a strip of keys an iPhone keyboard doesn't have that scrolls
/// sideways, and the arrow pad with the key that hides the keyboard. The
/// pointer and the arrow pad go under the holding thumb, like on the arcs.
struct KeyPanel: View {
    @ObservedObject var keyboard: KeyboardController
    @ObservedObject var pointer: PointerController
    let hand: Handedness

    /// Which keys the strip shows, in order (see `StripKey`)
    @AppStorage(StripKey.storageKey) private var stripKeys = StripKey.defaultStored

    static let barHeight: CGFloat = 46

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                if hand == .left { pointerButton }
                messageCard
                if hand == .right { pointerButton }
            }

            HStack(spacing: 8) {
                if hand == .right {
                    actionGroup
                    keyStrip
                    arrowGroup
                } else {
                    arrowGroup
                    keyStrip
                    actionGroup
                }
            }
        }
        // A near miss between the groups must not fall through to the remote
        // underneath, where a tap puts the keyboard away
        .contentShape(Rectangle())
        .onTapGesture { }
        .animation(.easeOut(duration: 0.12), value: keyboard.armed)
        .animation(.spring(duration: 0.3), value: keyboard.isComposing)
    }

    // MARK: Top row

    private var messageCard: some View {
        VStack(spacing: 0) {
            if keyboard.isComposing {
                grabber
                HStack(spacing: 8) {
                    ComposeField(keyboard: keyboard)
                    sendButton
                }
            } else {
                echo
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, keyboard.isComposing ? 6 : 16)
        .padding(.bottom, keyboard.isComposing ? 6 : 0)
        .frame(maxWidth: .infinity, minHeight: Self.barHeight)
        .keyGlass(RoundedRectangle(cornerRadius: 23, style: .continuous))
    }

    /// Pull down to go back to typing straight onto the Mac
    private var grabber: some View {
        Capsule()
            .fill(.white.opacity(0.3))
            .frame(width: 36, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: 16)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onEnded { if $0.translation.height > 16 { keyboard.toggleCompose() } }
            )
            .accessibilityHidden(true)
    }

    private var sendButton: some View {
        let isEmpty = keyboard.message.isEmpty
        return Button {
            keyboard.sendMessage()
        } label: {
            Image(systemName: isEmpty ? "return" : "arrow.up")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEmpty ? Color.white.opacity(0.6) : Color.black)
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white.opacity(isEmpty ? 0.12 : 0.94)))
                .contentShape(Circle())
        }
        .buttonStyle(ArcPressStyle())
        .accessibilityLabel(isEmpty ? "Return" : "Send to computer")
    }

    private var echo: some View {
        HStack(spacing: 3) {
            if !keyboard.armed.isEmpty {
                Text("\(keyboard.armed.symbols) + next key")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else if keyboard.draft.isEmpty {
                Text("Type or dictate")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else {
                Text(keyboard.draft)
                    .font(.system(size: 22, weight: .light, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.head)

                // Caret
                Capsule()
                    .fill(.white.opacity(0.6))
                    .frame(width: 1.5, height: 22)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.barHeight, alignment: hand == .right ? .leading : .trailing)
        .accessibilityElement(children: .combine)
    }

    private var pointerButton: some View {
        PointerButton(pointer: pointer, diameter: Self.barHeight)
    }

    // MARK: Bar

    private var actionGroup: some View {
        HStack(spacing: 0) {
            BarKey(label: "Command", lit: keyboard.armed.contains(.command)) {
                keyboard.toggle(.command)
            } content: {
                Image(systemName: "command")
            }
            .accessibilityHint("Sends the next key as a Command shortcut.")

            BarKey(label: String(localized: "Message box"), lit: keyboard.isComposing) {
                keyboard.toggleCompose()
            } content: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityHint("Write on the phone first, then send it to the computer in one go.")
        }
        .padding(.horizontal, 4)
        .keyGlass(Capsule())
    }

    @ViewBuilder
    private var keyStrip: some View {
        let keys = StripKey.decode(stripKeys)
        if keys.isEmpty {
            // Every key taken out: keep the other two groups at the ends
            Spacer(minLength: 0)
        } else {
            stripScroller(keys)
        }
    }

    private func stripScroller(_ keys: [StripKey]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(keys) { key in
                    BarKey(label: key.label, lit: key.modifier.map { keyboard.armed.contains($0) } ?? false) {
                        if let modifier = key.modifier {
                            keyboard.toggle(modifier)
                        } else if let pressed = key.key {
                            keyboard.press(pressed)
                        }
                    } content: {
                        key.face
                    }
                }
            }
            .padding(.horizontal, 8)
        }
        // Keys fade out at both ends, which is the hint that there are more
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.1),
                    .init(color: .black, location: 0.9),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .frame(height: Self.barHeight)
        .keyGlass(Capsule())
    }

    private var arrowGroup: some View {
        HStack(spacing: 0) {
            if hand == .left { dismissKey }
            ArrowPad(keyboard: keyboard)
            if hand == .right { dismissKey }
        }
        .padding(.horizontal, 4)
        .keyGlass(Capsule())
        // The pad grows while held: keep it above its neighbours
        .zIndex(1)
    }

    private var dismissKey: some View {
        BarKey(label: String(localized: "Hide keyboard")) {
            Haptics.shared.play(.key)
            keyboard.close()
        } content: {
            Image(systemName: "keyboard.chevron.compact.down")
        }
    }
}

// MARK: - Strip Keys
/// A key the presenter can put in the scrolling strip of the keyboard bar.
/// The choice and order are saved as a comma-separated list of raw values.
enum StripKey: String, CaseIterable, Identifiable {
    case escape, tab, control, option, shift, forwardDelete, home, end, pageUp, pageDown

    static let storageKey = "keyboardStripKeys"
    static let defaultStored = encode(allCases)

    var id: String { rawValue }

    /// As printed on the keyboard, so not translated
    var label: String {
        switch self {
        case .escape: return "Escape"
        case .tab: return "Tab"
        case .control: return "Control"
        case .option: return "Option"
        case .shift: return "Shift"
        case .forwardDelete: return "Forward Delete"
        case .home: return "Home"
        case .end: return "End"
        case .pageUp: return "Page Up"
        case .pageDown: return "Page Down"
        }
    }

    /// Held for the next key rather than sent on its own
    var modifier: KeyboardMessage.Modifiers? {
        switch self {
        case .control: return .control
        case .option: return .option
        case .shift: return .shift
        default: return nil
        }
    }

    var key: KeyboardMessage.Key? {
        switch self {
        case .escape: return .escape
        case .tab: return .tab
        case .forwardDelete: return .forwardDelete
        case .home: return .home
        case .end: return .end
        case .pageUp: return .pageUp
        case .pageDown: return .pageDown
        case .control, .option, .shift: return nil
        }
    }

    @ViewBuilder var face: some View {
        switch self {
        case .escape: Text("esc")
        case .tab: Image(systemName: "arrow.right.to.line")
        case .control: Image(systemName: "control")
        case .option: Image(systemName: "option")
        case .shift: Image(systemName: "shift")
        case .forwardDelete: Image(systemName: "delete.forward")
        case .home: Text("home")
        case .end: Text("end")
        case .pageUp: Text("pgup")
        case .pageDown: Text("pgdn")
        }
    }

    static func decode(_ stored: String) -> [StripKey] {
        var seen = Set<StripKey>()
        return stored.split(separator: ",")
            .compactMap { StripKey(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
    }

    static func encode(_ keys: [StripKey]) -> String {
        keys.map(\.rawValue).joined(separator: ",")
    }
}

/// Settings screen for the strip: pick the keys and drag them into order
struct StripKeyEditor: View {
    @AppStorage(StripKey.storageKey) private var stored = StripKey.defaultStored

    private var keys: [StripKey] { StripKey.decode(stored) }
    private var unused: [StripKey] { StripKey.allCases.filter { !keys.contains($0) } }

    var body: some View {
        List {
            Section {
                if keys.isEmpty {
                    Text("No keys. Add some below.")
                        .foregroundStyle(.secondary)
                }
                ForEach(keys) { key in
                    row(key)
                }
                .onMove { from, to in
                    var next = keys
                    next.move(fromOffsets: from, toOffset: to)
                    stored = StripKey.encode(next)
                }
                .onDelete { offsets in
                    var next = keys
                    next.remove(atOffsets: offsets)
                    stored = StripKey.encode(next)
                }
            } header: {
                Text("In the Bar")
            } footer: {
                Text("Drag to change the order. Keys run left to right in the strip above the keyboard.")
            }

            if !unused.isEmpty {
                Section("More Keys") {
                    ForEach(unused) { key in
                        Button {
                            stored = StripKey.encode(keys + [key])
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "plus.circle.fill")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .green)
                                    .font(.system(size: 20))
                                row(key)
                            }
                        }
                        .accessibilityLabel("Add \(key.label)")
                    }
                }
            }

            Section {
                Button("Reset to Default") {
                    stored = StripKey.defaultStored
                }
                .disabled(stored == StripKey.defaultStored)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Keyboard Bar")
        .navigationBarTitleDisplayMode(.inline)
        .animation(.default, value: stored)
    }

    private func row(_ key: StripKey) -> some View {
        HStack(spacing: 12) {
            key.face
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 48, height: 30)
                .background(Capsule().fill(.white.opacity(0.12)))
            Text(key.label)
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Bar Key
struct BarKey<Content: View>: View {
    let label: String
    var lit = false
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            content
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(lit ? Color.black : Color.white)
                .frame(width: 42, height: 34)
                .background(Capsule().fill(.white.opacity(lit ? 0.94 : 0)))
                // The whole height of the bar takes the tap
                .frame(height: KeyPanel.barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(ArcPressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

// MARK: - Arrow Pad
/// Hold and slide towards an arrow: that key goes to the Mac at once and
/// repeats until the thumb lifts or comes back to the middle. Sliding round
/// to another side changes direction without lifting.
struct ArrowPad: View {
    @ObservedObject var keyboard: KeyboardController

    @State private var direction: KeyboardMessage.Key?
    @State private var repeating: Task<Void, Never>?
    @State private var didPress = false

    // GestureState resets on cancellation too, so a hold can't get stuck on
    @GestureState private var isHeld = false

    private static let keys: [KeyboardMessage.Key] = [.right, .down, .left, .up]
    private static let deadZone: CGFloat = 8     // Back in the middle: stop
    private static let reach: CGFloat = 14       // This far out picks a direction

    var body: some View {
        ZStack {
            if isHeld {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(.black.opacity(0.3))
                if let direction {
                    Wedge(angle: Self.angle(of: direction)).fill(.white.opacity(0.94))
                }
                Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1)
            }
            glyph
        }
        .frame(width: 42, height: 42)
        .scaleEffect(isHeld ? 1.5 : 1)
        .frame(height: KeyPanel.barHeight)
        .contentShape(Circle())
        .zIndex(isHeld ? 1 : 0)
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isHeld) { _, state, _ in state = true }
                // The drag keeps reporting after the thumb leaves the pad
                .onChanged { update($0.translation) }
        )
        .onChange(of: isHeld) { _, held in
            if !held { stop() }
        }
        .animation(.spring(duration: 0.2), value: isHeld)
        .animation(.easeOut(duration: 0.08), value: direction)
        .accessibilityElement()
        .accessibilityLabel("Arrow keys")
        .accessibilityHint("Hold and slide towards an arrow.")
        .accessibilityAction(named: "Left") { keyboard.press(.left) }
        .accessibilityAction(named: "Right") { keyboard.press(.right) }
        .accessibilityAction(named: "Up") { keyboard.press(.up) }
        .accessibilityAction(named: "Down") { keyboard.press(.down) }
    }

    private var glyph: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(isHeld ? 0 : 1), lineWidth: 1.6)
                .frame(width: 27, height: 27)
            Circle()
                .fill(.white)
                .frame(width: 7, height: 7)
            ForEach(Self.keys, id: \.self) { key in
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 5))
                    .foregroundStyle(key == direction ? Color.black : Color.white)
                    .offset(x: isHeld ? 13 : 8.5)
                    .rotationEffect(.degrees(Self.angle(of: key)))
            }
        }
    }

    /// Clockwise from pointing right, the way the screen's y axis runs
    private static func angle(of key: KeyboardMessage.Key) -> Double {
        Double(keys.firstIndex(of: key) ?? 0) * 90
    }

    private func update(_ translation: CGSize) {
        let distance = hypot(translation.width, translation.height)
        let next: KeyboardMessage.Key?
        if distance < Self.deadZone {
            next = nil
        } else if distance < Self.reach {
            next = direction
        } else if abs(translation.width) > abs(translation.height) {
            next = translation.width > 0 ? .right : .left
        } else {
            next = translation.height > 0 ? .down : .up
        }
        guard next != direction else { return }

        direction = next
        repeating?.cancel()
        guard let key = next else { return }

        didPress = true
        keyboard.press(key, keepModifiers: true)
        repeating = Task { @MainActor in
            // Like a held key: a pause, then a steady run
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                keyboard.press(key, keepModifiers: true, isRepeat: true)
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
    }

    private func stop() {
        repeating?.cancel()
        repeating = nil
        direction = nil
        // Modifiers armed for this hold are spent once an arrow has gone out
        if didPress { keyboard.releaseModifiers() }
        didPress = false
    }
}

/// A quarter of a circle, centred on `angle` degrees
private struct Wedge: Shape {
    let angle: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(center: center, radius: min(rect.width, rect.height) / 2,
                    startAngle: .degrees(angle - 45), endAngle: .degrees(angle + 45), clockwise: false)
        path.closeSubpath()
        return path
    }
}

// MARK: - Helpers
private extension View {
    /// The frosted look every group above the keyboard shares
    func keyGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
    }
}

private extension KeyboardMessage.Modifiers {
    /// In the order a Mac menu writes them
    var symbols: String {
        var text = ""
        if contains(.control) { text += "⌃" }
        if contains(.option) { text += "⌥" }
        if contains(.shift) { text += "⇧" }
        if contains(.command) { text += "⌘" }
        return text
    }
}
