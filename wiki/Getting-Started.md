# Getting Started

To test a connection, build one phone remote and one desktop receiver. Use real devices for Bluetooth and motion input. See [[User-Guide]] for connection steps.

```bash
git clone https://github.com/douinc/deck.git
cd deck
```

Run each platform’s commands from the repository root.

## Android

Install JDK 21 and Android SDK Platform 36. Set the SDK location in Android Studio or through `ANDROID_HOME`. Open `AndroidApp/` in Android Studio or use the Gradle wrapper.

```bash
cd AndroidApp
./gradlew assembleDebug testDebugUnitTest lintDebug
./gradlew installDebug
```

For the install step, connect an Android 8+ device with USB debugging enabled. Open Deck and allow Bluetooth discovery.

## Windows

Install Rust with the x64 MSVC toolchain and Visual Studio Build Tools with Desktop development with C++. Use a Windows PC with Bluetooth LE peripheral support.

```powershell
cd WindowsApp
cargo test --locked
cargo run --locked
```

Check the tray for the Bluetooth advertising status. The protocol tests also run on non-Windows hosts.

## Apple prerequisites

| Requirement | Version | Install |
|-------------|---------|---------|
| macOS | 14.0+ (Sonoma) | — |
| Xcode | 16.0+ | App Store or [developer.apple.com](https://developer.apple.com/xcode/) |
| XcodeGen | Latest | `brew install xcodegen` |
| just | Latest | `brew install just` |
| Apple Developer account | — | Needed to run on a physical iPhone or Apple Watch |

## Generate the Apple project

```bash
just generate          # xcodegen generate → Deck.xcodeproj
open Deck.xcodeproj    # optional
```

`Deck.xcodeproj` is generated and git-ignored. Change `project.yml`, never the project file. The project has four targets:

| Target | Platform | Scheme |
|--------|----------|--------|
| `DeckMac` | macOS | `DeckMac` |
| `DeckiOS` | iOS | `DeckiOS` (also builds the two below) |
| `DeckWatch` | watchOS | `DeckWatch` |
| `DeckLiveActivity` | iOS widget extension | built by `DeckiOS` |

## Run the Mac app

```bash
just run-mac        # Debug build, then open it
just install-mac    # Release build into /Applications
```

The Mac app appears in the menu bar and opens its setup guide on first launch. It needs Accessibility permission to press keys and move the cursor. Each rebuilt binary can lose that permission in System Settings; if slides stop changing after a rebuild, remove Deck from the Accessibility list and add it again.

## Run the iPhone app

### Simulator

```bash
just run-sim
```

Aim mode needs real motion sensors, so test it on a device. Complete onboarding once, then use these Debug launch arguments to preview the remote without a receiver.

| Launch argument | Effect |
|-----------------|--------|
| `-previewRemote` | Open straight into the remote, without a connection |
| `-previewRemote -previewTyping` | Open the remote with the keyboard visible |
| `-previewArranging` | Open the remote in Arrange Buttons mode |
| `-previewRemote -previewSettings` | Open the remote with Settings visible |
| `-previewReceivers` | Open the list of USB receivers |
| `-previewLimit <seconds>` | Stage a time limit |
| `-previewElapsed <seconds>` | Stage elapsed time |

```bash
xcrun simctl launch booted com.dou.clicker-ios -previewRemote -previewLimit 1200 -previewElapsed 462
```

`just screenshot` builds with the `SCREENSHOT_MODE` compilation condition, which forces a subscribed state so the trial banner is hidden.

### Physical device

1. Connect the iPhone and find its identifiers:
   ```bash
   xcrun devicectl list devices
   just list-devices
   ```
2. Copy `.env.example` to `.env.local` and fill it in:
   ```bash
   XCODE_DEVICE_ID=<xcodebuild UDID>
   DEVICECTL_ID=<devicectl UUID>
   ```
3. Build, install and launch:
   ```bash
   just run-ios
   ```

`just deploy` installs the iPhone app with the embedded watch app. The watch app then syncs to the paired Apple Watch. If it does not appear, open the Watch app on the iPhone → My Watch → Installed Apps.

## Use your own development team

If you see "Signing requires development team":

1. Open `project.yml`
2. Replace `HD35YQ72U4` with your Team ID in every target
3. Run `just generate`

Find your Team ID:

```bash
security find-identity -v -p codesigning
```

## Testing App Store purchases

The `DeckiOS` scheme points at `iPhoneApp/Deck.storekit` as its StoreKit configuration. That file is git-ignored, so copy `iPhoneApp/Deck.storekit.template` to `iPhoneApp/Deck.storekit` or create your own in Xcode with a yearly auto-renewable subscription whose product ID is `com.dou.clicker_ios.subscription.yearly`.

The trial start date lives in the Keychain and survives deleting the app. See [[Troubleshooting]] for resetting it.

## Next steps

- [[Architecture]]: how the apps talk to each other
- [[API-Reference]]: wire protocol and key classes
- [[Building]]: release builds and distribution
