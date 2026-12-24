# Contributing

Thanks for your interest in Deck.

## Getting started

1. Fork the repository
2. Clone your fork:
   ```bash
   git clone https://github.com/YOUR_USERNAME/deck.git
   cd deck
   ```
3. Set up the development environment: [[Getting-Started]]

## Workflow

### Create a branch

```bash
git checkout -b feature/your-feature-name
# or
git checkout -b fix/bug-description
```

### Make changes

1. Edit the relevant Swift, Kotlin or Rust sources. Update [[Protocol]] and all implementations together for wire changes.
2. For Apple build settings, targets or Info.plist keys, edit `project.yml`
3. After editing `project.yml`, run `just generate`
4. Never edit `Deck.xcodeproj`; it is generated and git-ignored

### Test your changes

Run `just test-android` for Android unit tests and lint, and `just test-windows` for Rust tests. For Windows integration, also run `cargo clippy --locked --all-targets -- -D warnings` in `WindowsApp/` on Windows. Test Bluetooth, motion input and focus on real devices.

For Apple changes, generate the Xcode project and run the following checks.

```bash
just build-mac
just build-sim
just run-mac
```

| If you changed | Check |
|----------------|-------|
| Connection code | First-run discovery, reconnect after the Mac sleeps, reconnect after backgrounding the iPhone, Disconnect |
| The remote layout | Both holding hands, small and large iPhone and Android screens, Arrange Buttons, hiding and re-adding buttons, a saved custom layout |
| Text or layout | The longest languages (German, French) and one of Korean, Japanese or Chinese |
| Scroll lock | Locking, unlocking with a double tap and with a hold, disconnecting while locked |
| The timer | A limit and no limit, each color threshold, overtime, the Live Activity |
| The pointer | Both modes: hold, tap to click, Spotlight on two displays, letting go mid-move. Scroll, vertical and horizontal |
| The keyboard | English, Korean and dictation into a text field; backspace past what was typed; ⌘ shortcuts and combined modifiers (⌘⇧Z, ⌃A); holding the arrow pad, alone and after ⇧; the message box: send, Return and backspace on an empty box, switching back and forth without the keyboard dropping; a Korean input source active on the Mac; Bluetooth with a long dictated sentence |
| The wire protocol | Both phones against both receivers over Bluetooth, iPhone to Mac over Wi-Fi, and older clients against new receivers |
| The Mac app | A fresh Accessibility grant (automatic relaunch), Pause and Resume, the setup guide |
| The watch app | Double Tap and Wrist Flick modes, the Crown, the connect guide |

The simulator launch arguments in [[Getting-Started]] make layout work much faster.

### Commit messages

Use conventional commit prefixes:

```
feat: add pointer speed setting
fix: reconnect after the Mac wakes from sleep
docs: update architecture diagram
refactor: extract arc geometry into ArcLayout
```

| Prefix | For |
|--------|-----|
| `feat:` | New feature |
| `fix:` | Bug fix |
| `docs:` | Documentation |
| `refactor:` | Restructuring without behavior change |
| `test:` | Tests |
| `build:` | Build system and release tooling |
| `chore:` | Maintenance |

### Open a pull request

1. Push your branch
2. Open a pull request against `main`
3. Describe what changed and how you tested it
4. Wait for review. Pull requests are also reviewed automatically by the Claude Code review workflow.

## Code style

### Swift

- SwiftUI for all UI
- `ObservableObject` with `@Published` for long-lived managers; `@Observable` is used for `SubscriptionManager`
- Delegate callbacks from MultipeerConnectivity and WatchConnectivity arrive off the main thread; hop to the main queue before touching published state
- Follow Apple's [Swift API Design Guidelines](https://swift.org/documentation/api-design-guidelines/)
- Comment the reason, not the mechanics. The connection managers are a good model: each workaround says which failure it prevents.

### User-facing text

Deck's setup screens are written for people who have never used a remote app. Keep that voice:

- Plain words: "Allow Deck to change slides", not "Grant Accessibility permission"
- One clear next action per screen
- Say where to look: "the Deck icon at the top-right of your Mac's screen"
- Technical details go in diagnostics, not in the main flow

### Localization

Deck ships in English, Korean, Japanese, Simplified Chinese, Spanish, French, German and Brazilian Portuguese. A change to visible text needs all of them:

| Where | Texts | Check |
|-------|-------|-------|
| Apple apps | `Shared/Localization/<lang>.lproj/Localizable.strings`, keyed by the English text in the Swift source. Permission prompts are in each app's `Localization/<lang>.lproj/InfoPlist.strings` and, in English, `project.yml`. | `python3 scripts/check-strings.py` |
| Android | `AndroidApp/app/src/main/res/values*/strings.xml` | `just test-android` |
| Windows | `WindowsApp/src/strings.rs`, read with `tr()` and `trf()` | `just test-windows` |
| Landing page | `localization/landing/<lang>.json`, keyed by the English text in `index.html` | `python3 scripts/build-site.py --check` |

- In SwiftUI, a literal in `Text("…")` is looked up, a `String` variable is not. Pass texts as `LocalizedStringKey`, or build strings with `String(localized:)`. An interpolated `Int` is `%lld` in the key, anything else `%@`.
- Diagnostics, logs and key names (esc, tab, Page Up) stay in English.
- The landing pages in `ko/`, `ja/`, `zh/`, `es/`, `fr/`, `de/` and `pt/` are built files. Edit `index.html` or the JSON, then run `python3 scripts/build-site.py`.

### File organization

```swift
// MARK: - Properties
// MARK: - Initialization
// MARK: - Public Methods
// MARK: - Private Methods
```

## Where code goes

| Code | Directory |
|------|-----------|
| Android remote | `AndroidApp/app/src/main/java/com/dou/deck/` |
| Windows receiver | `WindowsApp/src/` |
| Shared Apple code | `Shared/` |
| Mac only | `MacApp/` (`Services/`, `ViewModels/`, `Views/`) |
| iPhone only | `iPhoneApp/` |
| Watch only | `WatchApp/` |
| Lock Screen and Dynamic Island | `LiveActivityWidget/` |

A file in `Shared/` compiles into the Mac, iPhone and watch targets. Guard anything unavailable on watchOS, as `RemoteCommand.swift` does for MultipeerConnectivity.

## Design consistency

The remote's arc geometry and timer colors are repeated in the landing page (`index.html`) and the App Store panels (`marketing/appstore/`). If you change `ArcLayout` or `TimerTint`, update those too. See [[Building]] for how the marketing assets are rendered.

## Documentation

- This wiki's source is `wiki/` in the repository. Edit it there; it syncs to GitHub on merge.
- Update the wiki, the README and the support page (`support/index.html`) when behavior that users see changes.
- Use `[[User-Guide]]` for links between wiki pages and Mermaid for diagrams.

## Ideas and issues

- [[Feature-Ideas]] lists what could come next
- [GitHub Issues](https://github.com/douinc/deck/issues) lists open bugs

## License

By contributing, you agree that your contributions are licensed under the MIT License.
