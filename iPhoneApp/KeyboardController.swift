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

    /// ⌘ is held for the next key only
    @Published private(set) var commandArmed = false

    /// Text typed since the Mac's caret last moved. Only this much can be
    /// revised from the phone; it is also shown back to the presenter.
    @Published private(set) var draft = ""

    /// Where keyboard messages go (set by the view that owns the connection)
    var send: ((KeyboardMessage) -> Void)?

    fileprivate weak var field: UITextField?

    private let keyHaptic = UIImpactFeedbackGenerator(style: .light)

    // MARK: - Session

    func open() {
        guard !isActive else { return }
        resetDraft()
        commandArmed = false
        isActive = true
        keyHaptic.prepare()
        send?(.session(true))
    }

    func close() {
        guard isActive else { return }
        isActive = false
        commandArmed = false
        resetDraft()
        send?(.session(false))
    }

    // MARK: - Keys

    /// A key from the panel above the keyboard
    func press(_ key: KeyboardMessage.Key) {
        send?(.key(key, command: commandArmed))
        commandArmed = false
        resetDraft()
        keyHaptic.impactOccurred()
    }

    func toggleCommand() {
        commandArmed.toggle()
        // Start clean so the next character arrives on its own rather than
        // merged into a syllable that is still composing.
        if commandArmed { resetDraft() }
        keyHaptic.impactOccurred()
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

    // MARK: - Text field events

    fileprivate func textChanged(to text: String) {
        guard isActive, text != draft else { return }

        if commandArmed {
            commandArmed = false
            if text.count == 1, let character = text.first {
                send?(.shortcut(Self.latinKey(for: character)))
                resetDraft()
                return
            }
        }

        let shared = zip(draft, text).prefix { $0 == $1 }.count
        let delete = draft.count - shared
        let insert = String(text.dropFirst(shared))
        draft = text
        send?(.edit(delete: delete, insert: insert))
    }

    /// Backspace. Returns true when it was dealt with here, false to let the
    /// text field delete a character and report the change as usual.
    fileprivate func deletePressed() -> Bool {
        guard isActive else { return true }
        if commandArmed {
            commandArmed = false
            send?(.key(.delete, command: true))
            resetDraft()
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
        send?(.key(.return, command: commandArmed))
        commandArmed = false
        resetDraft()
    }

    // MARK: - Shortcuts

    /// ⌘ shortcuts are named by Latin letters. With the Korean keyboard up,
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
        guard keyboard.isActive != field.isFirstResponder else { return }
        DispatchQueue.main.async {
            if keyboard.isActive {
                field.becomeFirstResponder()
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
            // The system took the keyboard away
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

// MARK: - Key Panel
/// Sits on top of the system keyboard: what is being typed, the keys an
/// iPhone keyboard doesn't have, and the pointer, so pointing, clicking and
/// typing all happen without putting the keyboard away.
struct KeyPanel: View {
    @ObservedObject var keyboard: KeyboardController
    @ObservedObject var pointer: PointerController
    let hand: Handedness

    private let keyHeight: CGFloat = 40

    var body: some View {
        VStack(spacing: 10) {
            echo

            // The pointer goes under the holding thumb, like on the arcs
            HStack(spacing: 4) {
                if hand == .left { pointerButton } else { dismissButton }

                KeyCap(label: "Escape", height: keyHeight) { keyboard.press(.escape) } content: {
                    Text("esc")
                }
                KeyCap(label: "Tab", height: keyHeight) { keyboard.press(.tab) } content: {
                    Text("tab")
                }
                KeyCap(label: "Left arrow", height: keyHeight) { keyboard.press(.left) } content: {
                    Image(systemName: "arrow.left")
                }
                KeyCap(label: "Up arrow", height: keyHeight) { keyboard.press(.up) } content: {
                    Image(systemName: "arrow.up")
                }
                KeyCap(label: "Down arrow", height: keyHeight) { keyboard.press(.down) } content: {
                    Image(systemName: "arrow.down")
                }
                KeyCap(label: "Right arrow", height: keyHeight) { keyboard.press(.right) } content: {
                    Image(systemName: "arrow.right")
                }
                KeyCap(label: "Command", height: keyHeight, lit: keyboard.commandArmed) {
                    keyboard.toggleCommand()
                } content: {
                    Image(systemName: "command")
                }
                .accessibilityHint("Sends the next key as a Command shortcut.")

                if hand == .right { pointerButton } else { dismissButton }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
        .animation(.easeOut(duration: 0.12), value: keyboard.commandArmed)
    }

    private var echo: some View {
        HStack(spacing: 3) {
            if keyboard.commandArmed {
                Text("⌘ + next key")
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
        .frame(maxWidth: .infinity, minHeight: 28, alignment: hand == .right ? .leading : .trailing)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    private var pointerButton: some View {
        PointerButton(pointer: pointer, diameter: 44)
            .padding(.horizontal, 2)
    }

    private var dismissButton: some View {
        Button {
            keyboard.close()
        } label: {
            Image(systemName: "keyboard.chevron.compact.down")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: keyHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(ArcPressStyle())
        .accessibilityLabel("Hide keyboard")
    }
}

// MARK: - Key Cap
struct KeyCap<Content: View>: View {
    let label: String
    let height: CGFloat
    var lit = false
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            content
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(lit ? Color.black : Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(lit ? 0.94 : 0.09))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(ArcPressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}
