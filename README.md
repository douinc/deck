<p align="center">
  <a href="https://deck.dou.so"><img src="public/logo/ios-logo.png" alt="Deck" height="120"></a>
</p>

<h1 align="center">Deck — Your phone is the remote</h1>

<p align="center">
  <strong>Control your Mac or Windows PC from iPhone or Android.<br>Change slides, move the cursor, scroll and type from across the room.</strong>
</p>

<p align="center">
  <a href="https://apps.apple.com/en/app/deck-presentation-remote/id6758130180"><img src="public/web/app-store.svg" height="48" align="middle" alt="Download on the App Store"></a>
  <a href="https://play.google.com/store/apps/details?id=com.dou.deck&amp;pcampaignid=web_share"><img src="public/web/google-play.png" height="71" align="middle" alt="Get it on Google Play"></a>
</p>

<p align="center">
  <a href="https://github.com/douinc/deck/releases/latest"><img src="https://img.shields.io/badge/Mac_and_Windows-Download-000000" alt="Download Deck for Mac or Windows"></a>
  <a href="https://deck.dou.so"><img src="https://img.shields.io/badge/Website-deck.dou.so-8fedcc" alt="Website"></a>
  <a href="https://deck.dou.so/support"><img src="https://img.shields.io/badge/Help-Support-ffd17a" alt="Support"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-ff9e5c" alt="MIT license"></a>
</p>

<p align="center">
  <img src="marketing/remote-keyboard/app-store/06-aim.png" width="24%" alt="Aim your iPhone to move the cursor">
  <img src="marketing/remote-keyboard/google-play/07-trackpad.png" width="24%" alt="Use your Android phone as a trackpad">
  <img src="marketing/remote-keyboard/app-store/03-shortcut.png" width="24%" alt="Combine modifier keys and letters for shortcuts">
  <img src="marketing/remote-keyboard/google-play/08-dictation.png" width="24%" alt="Dictate text with your Android keyboard">
</p>

---

## See Deck in action

See how to aim, scroll, type and use keyboard shortcuts from your phone.

<p align="center">
  <a href="https://youtu.be/OWpumppCfY8"><img src="public/web/remote-poster.webp" width="720" alt="Watch Deck v2.3.0 on YouTube"></a>
</p>

---

## Two installs, then present

### 1. Install Deck on your computer

**Windows** — [Download the Windows x64 executable](https://github.com/douinc/deck/releases/latest) and open it.

**Mac** — Install the menu bar app with Homebrew.

```bash
brew tap douinc/tap
brew install --cask deck
```

No Homebrew? [Download the DMG](https://github.com/douinc/deck/releases/latest), open it, and drag Deck to Applications. If Homebrew calls the tap untrusted, run `brew trust douinc/tap` once.

The first time Deck opens, a short setup guide asks you to allow it under **System Settings → Privacy & Security → Accessibility**. Deck reopens by itself once you turn the switch on.

### 2. Install Deck on your phone

- **Android** — [Get Deck on Google Play](https://play.google.com/store/apps/details?id=com.dou.deck&pcampaignid=web_share).
- **iPhone** — [Download Deck on the App Store](https://apps.apple.com/en/app/deck-presentation-remote/id6758130180). Includes the Apple Watch app.

Both phone apps include a 7-day trial. Check your store for local subscription pricing. The desktop apps are free.

### 3. Connect and try it

Open Deck on both devices. Allow Bluetooth access when asked, then tap your computer’s name on the phone. For Wi-Fi between iPhone and Mac, allow Local Network access. Click your slideshow or a text field on the computer to give it focus.

| Phone | Mac (macOS 14+) | Windows (x64) |
|---|---|---|
| iPhone (iOS 18+) | Local Wi-Fi with Bluetooth LE fallback | Bluetooth LE |
| Android (8.0+) | Bluetooth LE | Bluetooth LE |

For Bluetooth connections, turn on Bluetooth on both devices. The Windows adapter must support the Bluetooth LE peripheral role so Deck can advertise the PC to nearby phones. Apple Watch (watchOS 10+) connects through a paired iPhone. Wear OS support is planned.

## What it does

### On iPhone and Android

| To do this | Use these controls |
|---|---|
| Present | Tap Next or Previous to send the right or left arrow. For click-driven slides, enable **Next Button Left-Clicks**. |
| Move and click | Hold **Pointer** and aim the phone, or choose **Trackpad** and slide your thumb. Tap to click. **Spotlight** highlights the cursor. **Snap to Buttons** helps hit small targets on Mac and Windows (Windows receiver 2.3.2 or later). |
| Scroll | Move the cursor over the page, hold **Scroll** and slide vertically or horizontally. Double-tap it to scroll with the whole screen; double-tap again or hold still to unlock. |
| Type or dictate | Tap **Keyboard** to type directly into the focused field. Use the microphone on your phone’s keyboard for iPhone Dictation or Android voice typing. Tap the pencil to compose before sending. |
| Use shortcuts | Tap a modifier and then a key. Try **Ctrl → A** on Windows or **⌘ → A** on Mac to select all. Customize the key strip or hold the arrow pad to repeat. |
| Track time | Set a limit up to 90 minutes or count up. The sun button keeps the phone's screen on. Follow the timer on the iPhone Lock Screen or in an Android notification. |
| Arrange controls | Stop the timer, then hold a button such as Settings to move, resize or hide controls, or to pick a different main button. The **Hidden** row also has right click, black screen, and start and end slideshow. Switch hands to mirror the layout. |

### On Apple Watch

| | |
|---|---|
| **Tap** | A large Next button and a smaller Previous button. |
| **Double tap** | Tap your index finger and thumb together twice for the next slide. Needs Apple Watch Series 9 or later, or Ultra 2, on watchOS 11, with your wrist raised. |
| **Wrist flick** | Flick forward for next, backward for previous. Options: a 3-second gesture lock, forward-only "No Going Back", inverted directions, and auto-toggle with wrist raise. |
| **Digital Crown** | Turn the Crown one notch to move one slide. The direction can be inverted. |
| **Timer** | Shared with the iPhone. Tap the time to start or pause. Press and hold to reset. |

### On Mac

| | |
|---|---|
| **Menu bar app** | No Dock icon. The menu shows whether it is waiting, connected or paused, and the last command it received. |
| **Control other computers** | Use this Mac's keyboard, mouse and trackpad on another computer that has a Deck USB receiver or runs Deck. Turn on **Control Other Computers** in the menu. See the [guide](wiki/Control-Other-Computers.md). |
| **One-click fixes** | If Accessibility or Local Network access is missing, the menu says so and opens the right pane in System Settings. |
| **Setup guide** | Walks through the Accessibility permission and connecting your iPhone, with a QR code for the App Store. Reopen it from the menu any time. |
| **Launch at login** | Optional, in Settings. |

### On Windows

Open the Deck tray menu to check the connection, choose **Stop Listening** or **Start Listening**, or enable **Launch at Login**.

## How it works

```mermaid
flowchart LR
    Watch[Apple Watch] -->|WatchConnectivity| iPhone
    iPhone -->|Wi-Fi or Bluetooth LE| Mac
    iPhone -->|Bluetooth LE| Windows
    Android -->|Bluetooth LE| Mac
    Android -->|Bluetooth LE| Windows
```

Commands go directly to your computer. No Deck account or internet connection is needed to control it. Store purchases, update checks and some keyboard dictation services may use the internet. Avoid entering sensitive text over an untrusted connection.

[Privacy policy](https://deck.dou.so/PRIVACY_POLICY.html) · [Terms of service](https://deck.dou.so/TERMS_OF_SERVICE.html)

## Troubleshooting

- **Computer missing?** Check the Mac menu bar or Windows tray and resume Deck if paused. On Android, allow Nearby devices (Location on Android 11 and earlier). On a guest network, try Bluetooth.
- **Connected but nothing happens?** Click the target window on the computer. On Mac, check **System Settings → Privacy & Security → Accessibility → Deck**.
- **Watch disconnected?** Keep Deck open on the paired iPhone and connect it to the computer first.

[Support](https://deck.dou.so/support) · [User guide](https://github.com/douinc/deck/wiki/User-Guide) · [Troubleshooting](https://github.com/douinc/deck/wiki/Troubleshooting)

Still stuck? [Email support](mailto:team@dou.so) or [open an issue](https://github.com/douinc/deck/issues).

## Build from source

Choose a phone and a receiver. Run the recipes from the repository root with [just](https://github.com/casey/just).

| Platform | Source | Tools and commands |
|---|---|---|
| Mac | `MacApp/` | On macOS with Xcode and XcodeGen, run `just generate` then `just run-mac`. |
| iPhone and Apple Watch | `iPhoneApp/`, `WatchApp/`, `LiveActivityWidget/` | Run `just generate`, then select your device and scheme in Xcode. |
| Android | `AndroidApp/` | With JDK 21 and Android SDK 36, run `just build-android` and `just test-android`. |
| Windows | `WindowsApp/` | In `WindowsApp/`, run `cargo test --locked`. On Windows with Rust and MSVC, run `cargo build --release --locked`. |
| USB receiver | `UsbReceiver/` | For a Seeed XIAO nRF52840. Run `just setup-usb` once, then `just flash-usb`. |

### Make a USB receiver

<img src="UsbReceiver/case/preview.png" width="560" alt="The Deck USB receiver in its printed case, closed and open">

A small Bluetooth board that plugs into a computer as a keyboard and mouse, so nothing is installed there. The firmware and the 3D-printable case are open source: see [USB Receiver](wiki/USB-Receiver.md) for the parts, printing and assembly.

The [wire protocol](wiki/Protocol.md) connects the Swift (`Shared/`), Kotlin, Rust and C++ implementations. Current store screenshots and promo renderers live in [marketing/remote-keyboard](marketing/remote-keyboard/).

[Getting started](https://github.com/douinc/deck/wiki/Getting-Started) · [Architecture](https://github.com/douinc/deck/wiki/Architecture) · [API reference](https://github.com/douinc/deck/wiki/API-Reference) · [Building and distribution](https://github.com/douinc/deck/wiki/Building)

## Contributing

Contributions are welcome. Read [Contributing](https://github.com/douinc/deck/wiki/Contributing), fork, create a branch, and open a pull request.

---

## License

MIT License. See [LICENSE](LICENSE).

<p align="center">
  Made by <a href="https://github.com/douinc">DOU Inc.</a>
</p>
