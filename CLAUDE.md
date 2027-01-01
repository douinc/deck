# Claude Code Instructions for Deck

## Project Overview

Deck has two phone remotes, two desktop receivers and an Apple Watch companion.
- Mac App (`Deck` v2.6.0): Menu bar app that receives commands and sends keystrokes to presentation software
- iPhone App (`Deck` v2.6.0): Arc remote with slide, pointer, scroll, keyboard and timer controls
- Apple Watch App (`DeckWatch` v2.6.0): Companion watch app with tap, double tap, wrist flick and Digital Crown controls
- Android App (`Deck`, `AndroidApp/`): Remote control, Kotlin + Jetpack Compose, Bluetooth LE only
- Windows App (`Deck.exe`, `WindowsApp/`): Tray app receiver, Rust (`windows` crate), Bluetooth LE only
- USB Receiver (`UsbReceiver/`): Seeed XIAO nRF52840 firmware (Arduino, C++), a Bluetooth LE receiver that acts as a USB keyboard and mouse, with an open-source printed case in `UsbReceiver/case/` (`just case-usb` rebuilds it, and the landing page's 3D model `public/web/deck-case.json`, from `build.py`; never edit the STLs, 3MF or JSON by hand). See `wiki/USB-Receiver.md`

Any remote (iPhone, Android) works with any receiver (Mac, Windows): they share one wire protocol, specified in `wiki/Protocol.md`. Change the protocol there and in `Shared/RemoteCommand.swift` together, and keep the Kotlin (`AndroidApp/app/src/main/java/com/dou/deck/protocol/`), Rust (`WindowsApp/src/protocol.rs`, `keymap.rs`) and C++ (`UsbReceiver/protocol.h`, `keymap.h`) ports in step.

## Apple tech stack

- Language: Swift 5.9
- UI Framework: SwiftUI
- Networking: Bluetooth LE (all phone and desktop pairings), MultipeerConnectivity (Mac↔iPhone), WatchConnectivity (iPhone↔Watch)
- Build System: XcodeGen + xcodebuild (CLI-based, no Xcode GUI required)
- Platforms: macOS 14.0+, iOS 18.0+, watchOS 10.0+
- Design: Apple liquid glass aesthetic (dark mode, translucent materials)

## Documentation

Use GitHub wiki as the main source of developer documentation. The documentation is in `./wiki/`.

## Project Structure

```
deck/
├── MacApp/              # macOS menu bar receiver app
├── iPhoneApp/           # iOS remote control app
├── WatchApp/            # Apple Watch companion app
├── AndroidApp/          # Android remote (Gradle, Kotlin, Compose)
├── WindowsApp/          # Windows receiver (Cargo, Rust)
├── UsbReceiver/         # USB dongle receiver firmware (XIAO nRF52840)
├── LiveActivityWidget/  # iPhone timer Live Activity
├── marketing/remote-keyboard/ # Current store panels and films
├── marketing/store-listings/  # App Store and Google Play texts, one file per language
├── Shared/              # Shared code (RemoteCommand.swift)
├── localization/landing/   # Landing page translations, one JSON per language
├── scripts/             # build-site.py (translated pages), check-strings.py (Apple strings), release-check.py
├── wiki/                # GitHub wiki documentation
├── public/              # Logos, web captures and README images
├── build/               # Build artifacts
├── .claude/skills/      # release: texts, images and store pages for a release
├── .github/             # GitHub Actions workflows
├── project.yml          # XcodeGen project configuration
└── justfile             # Build and deployment commands
```

## Build Commands

Reference @justfile and `wiki/Building.md` for platform-specific commands.

## Distribution

Follow `wiki/Releasing.md` for every release; the `release` skill (`.claude/skills/release/`) carries it out. When a change alters what the app looks like or does, run `just assets` and update the texts it lists. `just release-check` finds disagreeing versions, missing translations, store texts over the limit and stale images; `--strict` must pass before tagging.

For each release, move the `CHANGELOG.md` entries under a `## v{version}` heading and add a matching row at the top of the What's new section (`#updates`) in `index.html`, the landing page. Then add the new texts to `localization/landing/*.json` and run `python3 scripts/build-site.py` to rebuild the translated pages.

### Android and Windows

The Android workflow produces an AAB for Google Play. The Windows workflow attaches the x64 executable to GitHub releases on `v*` tag pushes. See `.github/workflows/android-app.yml` and `.github/workflows/windows-app.yml`.

### iOS and Apple Watch App (App Store)

The iOS and companion Apple Watch app is distributed via the App Store.

Then go to App Store Connect to select the build for TestFlight/review.

### Mac App (GitHub DMG - Signed & Notarized)

The Mac app is distributed as a signed and notarized DMG via GitHub Releases.

The full pipeline:
1. Build Release configuration with Hardened Runtime
2. Create DMG with custom icon
3. Sign DMG with Developer ID
4. Submit to Apple for notarization
5. Staple notarization ticket to DMG

The notarized DMG is created at `./build/Deck-{version}.dmg`.

Create GitHub release and update Homebrew tap:
```bash
# Create the release (the asset MUST be named Deck-{version}.dmg to match the cask URL)
gh release create v2.6.0 ./build/Deck-2.6.0.dmg --title 'Deck v2.6.0' --notes 'Release notes'

# Refresh the deck cask in the shared douinc tap (auto-calculates SHA256)
just update-tap
```

Deck's Homebrew cask lives in the shared `douinc/homebrew-tap` repo
(`Casks/deck.rb`), alongside the legacy `clicker-remote-receiver` cask — a single
tap serves both products. The deck cask is NOT shipped from this repo anymore.
The `update-tap` command:
1. Triggers the `update-deck-cask` workflow in `douinc/homebrew-tap` via `gh workflow run`
2. That workflow downloads the published `Deck-{version}.dmg` from this repo's GitHub release
3. Recomputes the SHA256, updates `Casks/deck.rb` (version + sha256), and commits/pushes

Requires `gh` auth with workflow access to `douinc/homebrew-tap`, and the GitHub
release to exist first.

Never use a self-hosted runner in this repo's workflows: the repo is public. DOU's Mac
builds Deck only through the private `douinc/deck-release` repo: `just release-apple`
builds the current version's tag, downloads the notarized DMG and uploads the iPhone and
Watch build to App Store Connect; `just check-apple` makes an unsigned test build.
`just testflight` puts the current pushed branch on TestFlight for the internal testers.
Run it only when the user asks to try a branch on TestFlight.

Users install with:
```bash
brew tap douinc/tap
brew install --cask deck
# If Homebrew reports an untrusted tap (the cask runs a postflight to open the
# Accessibility pane), trust it once:
brew trust douinc/tap
```

> Tap naming: the repo is `douinc/homebrew-tap`, which Homebrew resolves as the
> tap `douinc/tap` (the `homebrew-` prefix is stripped). The old standalone
> `douinc/deck` tap is retired; existing users should `brew untap douinc/deck`
> and re-tap `douinc/tap`.

## Key Architecture Decisions

### XcodeGen Configuration
- `project.yml` defines four Apple targets (Mac, iOS, Watch, Live Activity) in a single unified project
- Info.plist keys are specified in `info.properties` section (not just `info.path`)
- This is critical for Multipeer Connectivity which requires `NSBonjourServices` and `NSLocalNetworkUsageDescription`
- The Watch app is embedded in the iOS target via `dependencies`

### Multipeer Connectivity (Mac↔iPhone)
- Service type: `_clickerremote._tcp` and `_clickerremote._udp`
- Mac acts as advertiser, iPhone acts as browser
- Commands are sent as UTF-8 strings using `RemoteCommand` raw values
- Shared config in `Shared/RemoteCommand.swift`

### Bluetooth LE fallback (Mac↔iPhone)
- For networks where MultipeerConnectivity can't connect (client-isolated Wi-Fi, no Wi-Fi)
- Mac is the peripheral (`MacApp/Services/BluetoothPeripheralTransport.swift`), iPhone is the central (`Shared/BluetoothCentralTransport.swift`); UUIDs in `Shared/BluetoothConfig.swift`
- Carries the same wire strings as the MCSession data channel
- Wi-Fi is always tried first; the iPhone switches to Bluetooth if the invitation hasn't connected after 5s or fails
- Requires `NSBluetoothAlwaysUsageDescription` in both targets (`project.yml`)

### Controlling another computer (Mac as remote)
- `MacApp/RemoteControl/`: a dock on the screen's edge sends the Mac's keyboard and trackpad to any receiver over Bluetooth LE. See `wiki/Control-Other-Computers.md`

### USB receiver firmware in the desktop apps
- The firmware has its own version (`UsbReceiver/protocol.h`). After any firmware change, raise it, run `just firmware` and commit `UsbReceiver/firmware/deck-usb.bin`: the Mac (`MacApp/UsbReceivers/`) and Windows (`WindowsApp/src/receiver.rs`, `win/usb.rs`) apps install that copy on plugged-in receivers

### Remote keyboard (iPhone→Mac)
- The iPhone's system keyboard types on the Mac: `iPhoneApp/KeyboardController.swift` diffs a hidden text field and sends `KeyboardMessage` (`kbd:` strings in `Shared/RemoteCommand.swift`): "backspace N, type this", special keys and shortcuts with any of ⌃ ⌥ ⇧ ⌘ (a ⌘-only message keeps the 2.2.0 wire form)
- `KeyPanel` above the keyboard: a message box (`ComposeField`, a visible text field sent as one edit) and a bar of three capsules: ⌘ + message box toggle, a scrolling key strip (keys and order user-configurable: `StripKey`, `keyboardStripKeys`, Settings → Keyboard Bar), and `ArrowPad` (hold and slide, with key repeat) + dismiss
- Mac side: `KeystrokeService.handle(_:)` types Unicode via `CGEvent.keyboardSetUnicodeString`; `MacApp/Services/KeyboardLayoutService.swift` holds the Mac on its Latin input source while the iPhone keyboard is open
- Long edits are split to fit one Bluetooth packet (`KeyboardMessage.split(maxBytes:)`)
- Typed text is not guaranteed encrypted on either transport (documented in the wiki)

### Pointer, scroll and layout (iPhone)
- Pointer has two modes (`PointerMode`, Settings → Pointer): Aim uses CoreMotion, Trackpad follows the thumb sliding away from the held pointer button. Both send `ptr:m:` moves
- Snap to Buttons (`pointerSnap`, on by default, like Spotlight `pointerSpotlight`): the iPhone sends `ptr:snap:` as each hold begins; on the Mac `PointerSnapService` caches clickable-element frames from the Accessibility API and `PointerService.moveSnapped` pulls the cursor toward the nearest. Snap Strength (`SnapStrength`, `pointerSnapStrength`, light/medium/strong) goes as `ptr:pull:<level>` just before `ptr:snap:1` and scales the pull radius and hold area on both receivers
- Haptic strength (`HapticStrength`, Settings → Haptics): `hapticStrength` for control taps and `pointerSnapHapticStrength` for the `ptr:snapped` tap, each off/light/medium/strong. All control haptics go through `iPhoneApp/Haptics.swift` (Android: `timer/Haptics.kt`); timer alerts are separate
- Scroll button (`ScrollController`): hold and slide, sends `ptr:sc:`; `PointerService` posts scroll-wheel events. A double tap locks scrolling (`isLocked`): `ScrollLockSurface` covers the remote until a double tap or a still 0.7 s press
- `ArcArrangement` (iPhone and Android) holds the main button (`arcMainButton`, default Pointer), sizes (`arcButtonSizes`), positions and hidden buttons. The main button takes Next's slot. Layouts saved without a main button keep Next
- Arrange mode can move, resize and hide any button except Settings (`arcHiddenButtons`) and re-add it from the Hidden row
- `keepScreenOn` (on by default): the sun button on the outer arc and Settings → Timer
- The timer limit is at most 90 minutes (`TimerArc.maxMinutes`)

### Localization
- Languages: en, ko, ja, zh-Hans, es, fr, de, pt-BR. Every visible text needs all of them; `wiki/Contributing.md` (Localization) says where each platform keeps them and how to check
- Swift: keys are the English literals, in `Shared/Localization/*.lproj/Localizable.strings`. A `String` variable in `Text` is not looked up: use `LocalizedStringKey` or `String(localized:)`
- `ko/`, `ja/`, `zh/`, `es/`, `fr/`, `de/`, `pt/` are built by `scripts/build-site.py`; never edit them by hand

### Mac Accessibility recovery
- An older copy of Deck can leave an Accessibility entry whose switch is on but no longer counts. `PermissionService.fixPermission()` clears it with `tccutil reset Accessibility <bundle id>` before prompting; `resetPermission()` is the explicit menu/setup-guide action

### WatchConnectivity (iPhone↔Watch)
- iPhone relays Watch commands to the connected receiver via Bluetooth LE or, for Mac, MultipeerConnectivity
- Watch sends commands using `WCSession.default.sendMessage`

### Mac App Specifics
- App name: `Deck` (distributed via GitHub DMG)
- Bundle ID: `com.dou.clicker-mac`
- `LSUIElement: true` makes it a menu bar app (no Dock icon)
- Requires Accessibility permission for CGEvent keystroke injection
- Uses `CGEvent` API to send keyboard events to frontmost app

### iPhone App Specifics
- App name: `Deck` (distributed via App Store)
- Bundle ID: `com.dou.clicker-ios`
- Vertical button layout: Previous (chevron up) at top, Next (chevron down) at bottom
- Liquid glass aesthetic using `.ultraThinMaterial` for frosted glass effect
- Dark mode only (`.preferredColorScheme(.dark)`) for stage visibility
- Timer uses `UIImpactFeedbackGenerator` for haptic feedback
- In-App Purchase capability for subscription/trial

### Apple Watch App Specifics
- App name: `DeckWatch` (embedded in iOS app, distributed via App Store)
- Bundle ID: `com.dou.clicker-ios.watchkitapp`
- Double-tap gesture via `handGestureShortcut(.primaryAction)` on watchOS 11+ (Apple Watch Series 9+ / Ultra 2) for next slide
- Note: Double-tap requires active display (wrist raised); does not work in always-on / luminance-reduced state
- Wrist flick mode uses CoreMotion gyroscope (`rotationRate.x`) to detect forward/backward wrist flicks for next/previous slide
- "No Going Back" toggle (`gestureNoGoingBack` in UserDefaults) disables backward flick gestures for forward-only navigation, reducing accidental triggers during presentations
- Flick mode settings: gesture lock (3s cooldown), invert gestures, auto-toggle with wrist raise, no going back
- Extended WatchKit runtime session (`WKExtendedRuntimeSession` with `self-care` background mode) keeps app active during presentations

## Development Team

Team ID: `HD35YQ72U4` (DOU Inc.)

## Branches

Branch from `main` and merge back into it. Name branches `{type}/{issue}-{description}` in lowercase kebab case, without the issue number if there is none. Types: `feature`, `fix`, `hotfix`, `chore`, `refactor`. This applies to branches made by agents too.

## When Modifying This Project

1. Edit Swift source files directly
2. If changing build settings, targets, or Info.plist keys, edit `project.yml`
3. Run `just generate` after modifying `project.yml` to regenerate the Xcode project
  - Note that this overrides the version information.

## Useful Debugging Commands

```bash
# Check built Info.plist contents
find ~/Library/Developer/Xcode/DerivedData/Deck-*/Build/Products -name "Info.plist" -exec plutil -p {} \;

# List available schemes
xcodebuild -project Deck.xcodeproj -list

# Show build destinations
xcodebuild -scheme DeckiOS -showdestinations

# Find Team ID
security find-identity -v -p codesigning

# List connected iOS devices
xcrun devicectl list devices

# List available simulators
xcrun simctl list devices available
```
