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
  <img src="public/readme/01-hero.webp" width="24%" alt="Your iPhone is the clicker. Runs Keynote, PowerPoint and Google Slides on your Mac. No dongle.">
  <img src="public/readme/02-pointer.webp" width="24%" alt="Point like a laser. Hold the pointer button and aim your iPhone. Spotlight dims everything but your point.">
  <img src="public/readme/03-thumb.webp" width="24%" alt="Built for one thumb. Every control sits on the arc your thumb already makes.">
  <img src="public/readme/04-timer.webp" width="24%" alt="Finish on time. Slide the arc to set your limit. Your iPhone buzzes at halftime and when time's up.">
</p>
<p align="center">
  <img src="public/readme/05-arrange.webp" width="24%" alt="Move any button. Touch and hold, then drag each control to where your thumb wants it.">
  <img src="public/readme/06-watch.webp" width="24%" alt="Or use your wrist. Double tap your fingers or turn the Digital Crown to change slides from Apple Watch.">
  <img src="public/readme/07-offline.webp" width="24%" alt="No dongle. No account. No cloud. Deck connects your iPhone straight to your Mac over your own Wi-Fi.">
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
- **iPhone** — [Download Deck on the App Store](https://apps.apple.com/en/app/deck-presentation-remote/id6758130180). Includes Apple Watch support and a 7-day free trial, then $19.99 a year.

### 3. Open both apps and select your computer

Turn on Bluetooth on both devices and tap your computer’s name in Deck. An iPhone can also find a Mac on the same Wi-Fi network. Tap **Allow** when your iPhone asks to find devices on your local network.

The Apple apps require macOS 14, iOS 18 and watchOS 10 or later. Computer not showing up? [Get help](https://deck.dou.so/support).

---

## What it does

### On iPhone

| | |
|---|---|
| **Built for one thumb** | Next, Previous and the pointer sit on the arc your thumb already makes. Timer and settings are one stretch further out. |
| **Finish on time** | Slide the timer arc to set a limit of up to 30 minutes. The readout counts down, shifts from mint to amber to orange as time runs out, then turns coral and counts the overrun. |
| **Haptic pacing** | Your iPhone buzzes at an interval you choose (30 seconds to 10 minutes), three times at halftime, and with one long buzz when time's up. |
| **Point like a laser** | Hold the pointer button and aim your iPhone to move the Mac's cursor. Tap it to click. |
| **Type from the stage** | Point, click, then type or dictate with your iPhone's own keyboard. The text appears on the Mac as you go. |
| **Spotlight** | Optionally dims the Mac's screen around the cursor while you hold, so the room follows your point. |
| **Move any button** | Touch and hold a button, then drag each control to where your thumb wants it. |
| **Left or right hand** | Flip the whole layout for the hand that holds the phone. |
| **Click to advance** | Next can send a left click instead of the right arrow, for slides and apps that advance on click. |
| **Lock Screen timer** | The countdown also shows on your Lock Screen and in the Dynamic Island. |
| **Stays awake** | The screen stays on while the remote is open, and the app reconnects to your Mac on its own if the link drops. |

### On Apple Watch

| | |
|---|---|
| **Tap** | A large Next button and a smaller Previous button. |
| **Double tap** | Tap your index finger and thumb together twice for the next slide. Needs Apple Watch Series 9 or later, or Ultra 2, on watchOS 11, with your wrist raised. |
| **Wrist flick** | Flick forward for next, backward for previous. Options: a 3-second gesture lock, forward-only "No Going Back", inverted directions, and auto-toggle with wrist raise. |
| **Digital Crown** | One click of the Crown moves one slide. The direction can be inverted. |
| **Timer** | Tap the time to start or pause. Press and hold to reset. |

### On Mac

| | |
|---|---|
| **Menu bar app** | No Dock icon. The menu shows whether it is waiting, connected or paused, and the last command it received. |
| **One-click fixes** | If Accessibility or Local Network access is missing, the menu says so and opens the right pane in System Settings. |
| **Setup guide** | Walks through the Accessibility permission and connecting your iPhone, with a QR code for the App Store. Reopen it from the menu any time. |
| **Launch at login** | Optional, in Settings. |

---

## How it works

```mermaid
graph LR
    W[Apple Watch<br/>DeckWatch] -->|WatchConnectivity| P[iPhone<br/>Deck]
    P -->|MultipeerConnectivity| M[Mac<br/>Deck menu bar app]
    M -->|Arrow keys, cursor, clicks| S[Keynote / PowerPoint /<br/>Google Slides / Figma]
```

The Mac advertises itself on the local network and the iPhone browses for it. Slide commands and pointer movement travel straight from iPhone to Mac. The Mac turns them into key presses and mouse events for whichever app is in front. The Apple Watch talks to the iPhone, which relays its commands.

---

## No dongle. No account. No cloud.

Deck connects your iPhone straight to your Mac over your own Wi‑Fi. It works with no internet at all.

- No sign-up and no account
- No analytics and no tracking
- Nothing about your slides is read, stored or sent anywhere
- The one network request Deck makes outside your Wi‑Fi: the Mac app asks GitHub once a day whether a newer version exists

Read the [Privacy Policy](https://deck.dou.so/PRIVACY_POLICY.html) and the [Terms of Service](https://deck.dou.so/TERMS_OF_SERVICE.html).

---

## Troubleshooting

| Problem | What to check |
|---|---|
| iPhone can't find the Mac | Deck is open on the Mac (icon in the menu bar) and not paused. Both devices are on the same Wi‑Fi. Local Network is on for Deck on the iPhone (Settings → Deck) and on the Mac (System Settings → Privacy & Security → Local Network, macOS 15 or later). |
| Hotel, school or office Wi‑Fi | These networks often block devices from seeing each other. Turn on Bluetooth on both devices and Deck connects without Wi‑Fi, or turn on Personal Hotspot on your iPhone and join it from your Mac. |
| Using a VPN | Turn it off on both devices while presenting. |
| Connected, but slides don't change | Click the Deck icon in the Mac menu bar. If it shows a warning, click the Fix item and allow Deck under Accessibility. Then click your slideshow once so it is in front. |
| Watch says Disconnected | The watch works through your iPhone. Open Deck on the iPhone and connect to your Mac first. |

More answers on the [support page](https://deck.dou.so/support) and in the wiki's [Troubleshooting](https://github.com/douinc/deck/wiki/Troubleshooting) page. Still stuck? Email [team@dou.so](mailto:team@dou.so) or [open an issue](https://github.com/douinc/deck/issues).

---

## Build from source

<details>
<summary>Developer instructions</summary>

### Prerequisites

- macOS 14 or later with Xcode 16 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [just](https://github.com/casey/just): `brew install xcodegen just`

### Build

```bash
git clone https://github.com/douinc/deck.git
cd deck
just generate     # Create Deck.xcodeproj from project.yml
just run-mac      # Build and open the Mac app
just run-sim      # Build and run the iPhone app in the simulator
```

Run `just` to list every command. To build with your own Apple Developer team, replace `HD35YQ72U4` in `project.yml` and run `just generate` again.

### Project structure

```
deck/
├── MacApp/              # macOS menu bar app
├── iPhoneApp/           # iOS remote
├── WatchApp/            # watchOS companion
├── LiveActivityWidget/  # Lock Screen and Dynamic Island timer
├── Shared/              # Wire protocol and Local Network checks
├── wiki/                # Developer documentation (synced to the GitHub wiki)
├── index.html           # Landing page (deck.dou.so)
├── support/             # Support page (deck.dou.so/support)
├── marketing/appstore/  # App Store panels and their renderer
├── video/               # The 30-second film
├── public/              # Logos, web captures and README images
├── project.yml          # XcodeGen configuration
└── justfile             # Build and release commands
```

### Documentation

The [wiki](https://github.com/douinc/deck/wiki) covers the [architecture](https://github.com/douinc/deck/wiki/Architecture), the [wire protocol and key classes](https://github.com/douinc/deck/wiki/API-Reference), and [building and releasing](https://github.com/douinc/deck/wiki/Building).

</details>

---

## Contributing

Contributions are welcome. Read [Contributing](https://github.com/douinc/deck/wiki/Contributing), fork, create a branch, and open a pull request.

---

## License

MIT License. See [LICENSE](LICENSE).

<p align="center">
  Made by <a href="https://github.com/douinc">DOU Inc.</a>
</p>
