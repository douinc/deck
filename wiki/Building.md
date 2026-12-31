# Building & Distribution

Development builds, release pipelines, the Homebrew cask, and the website and marketing assets. Run `just` to list every command.

## Android and Windows builds

See [[Getting-Started]] for prerequisites. The Gradle and Cargo commands below run inside their respective project directories.

| Platform | Verify | Package |
|---|---|---|
| Android (`AndroidApp/`) | `./gradlew testDebugUnitTest lintDebug` | `./gradlew bundleRelease` produces an Android App Bundle. Configure release signing for Google Play. |
| Windows (`WindowsApp/`) | `cargo test --locked` and on Windows `cargo clippy --locked --all-targets -- -D warnings` | On Windows run `cargo build --release --locked` for `target/release/Deck.exe`. |

- `.github/workflows/android-app.yml` sets the version code from the workflow run number and uploads `app-release.aab` as the `Deck-android-aab` artifact. Only builds of `main` and `v*` tags are signed and uploaded: the `android-production` environment lets them read the upload key from Secret Manager. Pull requests build an unsigned bundle. Verify signing and the version code before uploading to Google Play.
- `.github/workflows/windows-app.yml` builds the executable and MSIX package. A `v*` tag triggers the workflow to attach `Deck-{version}-windows-x64.exe` to the GitHub release. Check that both the executable and Mac DMG are present.

From a Bash shell with just installed, the corresponding recipes include `just test-android`, `just bundle-android`, `just test-windows` and `just build-windows`.

## Apple development builds

Regenerate the Xcode project after any change to `project.yml`:

```bash
just generate
```

> `just generate` rewrites the Info.plist files from `project.yml`, including the version numbers. Set versions in `project.yml`.

| Command | What it does |
|---------|--------------|
| `just build-mac` | Debug build of the Mac app |
| `just run-mac` | Build and open the Mac app |
| `just install-mac` | Release build installed into `/Applications` |
| `just build-sim` / `just run-sim` | Build / build and run the iPhone app in the simulator |
| `just build-ios` | Build for the device in `XCODE_DEVICE_ID` |
| `just install-ios` / `just run-ios` | Install / install and launch on the device in `DEVICECTL_ID` |
| `just deploy` | Install iPhone + Watch apps on the device |
| `just uninstall-ios` | Remove the app and its data from the device |
| `just clean-install-ios` | Uninstall, clean, build, install |
| `just screenshot` | Simulator build with `SCREENSHOT_MODE` (no trial banner) |
| `just regen-icons` | Regenerate app icons and logos from `deck-logo.png` (needs ImageMagick) |
| `just clean` | Clean build products, unmount the DMG volume, remove `/Applications/Deck.app` (uses sudo) |
| `just list-devices` | List connected devices |

## Versioning

Android uses `versionName` in `AndroidApp/app/build.gradle.kts`. Set `ANDROID_VERSION_CODE` to a new increasing integer for each Play upload. Windows uses the package version in `WindowsApp/Cargo.toml`. Keep the Cargo lockfile in sync.

All four Apple targets carry the same version. To bump it, change `CFBundleShortVersionString` and `MARKETING_VERSION` for every target in `project.yml`, then run `just generate`. The justfile reads the version for DMG names from `MacApp/Info.plist`.

## iPhone and Apple Watch: App Store

```bash
just release-ios     # archive-ios + upload-ios
```

This archives the `DeckiOS` scheme (which embeds the watch app and the Live Activity extension) and uploads it with `ExportOptions.plist`. Then choose the build for TestFlight or review in [App Store Connect](https://appstoreconnect.apple.com).

## Mac: signed and notarized DMG

### One-time setup

1. **Developer ID certificate.** Create a "Developer ID Application" certificate in the [Apple Developer portal](https://developer.apple.com/account/resources/certificates/list) and install it. Check with `just check-signing`.
2. **App-specific password.** Generate one at [appleid.apple.com](https://appleid.apple.com).
3. **Notary credentials.** `just setup-notary` stores them in the keychain as `notarytool-profile`.

### Release

```bash
just release-mac
```

The pipeline:

1. Build the Release configuration with Hardened Runtime
2. Create the DMG with the custom volume icon and an Applications link
3. Sign the DMG with the Developer ID
4. Submit to Apple for notarization and wait
5. Staple the notarization ticket

Output: `./build/Deck-{version}.dmg`

Each stage is also its own command:

```bash
just build-mac-release      # Release build
just verify-signing         # Check signature, identity and Hardened Runtime
just dmg                    # Unsigned DMG
just sign-dmg               # Signed DMG
just notarize               # Notarize and staple
just verify-notarization    # Gatekeeper and stapler checks
just notary-log             # Notarization history
```

### Publish

The asset must be named `Deck-{version}.dmg` to match the cask URL.

```bash
gh release create v2.4.0 ./build/Deck-2.4.0.dmg --title 'Deck v2.4.0' --notes 'Release notes'
just update-tap
```

### Automatic updates

Installed copies of Deck for Mac and Windows look at the newest GitHub release once a day. `just publish-updates` adds the two files they read, so a release reaches them only after that step.

| | Mac | Windows |
|---|---|---|
| Code | `MacApp/Services/UpdateService.swift` ([Sparkle](https://sparkle-project.org)) | `WindowsApp/src/update.rs`, `src/win/updater.rs` |
| File in the release | `appcast.xml` | `Deck-windows-update.txt` |
| Installs | when Deck quits | by swapping `Deck.exe` in place; runs from the next start |

- Tag names must be `v` followed by the version. The version must go up; replacing a release's files reaches nobody.
- Both are signed with one Ed25519 key, `douinc.deck` in the login keychain of whoever releases. The public half is `SUPublicEDKey` in `project.yml` and `PUBLIC_KEY` in `update.rs`. If the private key is lost, installed copies can't be updated any more.
- Debug builds of the Mac app and the Microsoft Store package don't update themselves.

### Building on DOU's Mac

This repository is public, so its workflows never run on DOU's own Mac: a pull request could otherwise run code there. The Mac accepts jobs only from the private `douinc/deck-release` repository, which releases only a `v*` tag whose commit is on `main`. These commands need access to that repository, and the version's tag must be pushed:

```bash
just release-apple          # notarized DMG into build/, iPhone and Watch to App Store Connect
just release-apple false    # the same without the App Store Connect upload
just check-apple            # unsigned test build
```

It replaces `just release-mac` and `just release-ios`, which still work on a Mac with the certificates. It doesn't create the GitHub release or submit anything for review.

#### Trying a branch on TestFlight

```bash
just testflight                    # the current branch, once pushed
just testflight feature/something
```

This builds the iPhone and Watch apps of a branch that isn't merged yet and gives them to the internal TestFlight testers. The branch's version stays as it is in the repository: the build shows that version, or the next patch if it is already tagged, with a build number starting with `0.`. The Mac app isn't part of it; for a change on both sides, run the branch's Mac app with `just run-mac`. Only branches of this repository can be built, not forks.

The branch's code runs on DOU's Mac without any keys, and a separate job signs the result. Still, look at what a branch changes before building it.

## Homebrew cask

Deck's cask lives in the shared **`douinc/homebrew-tap`** repository (`Casks/deck.rb`), alongside the legacy `clicker-remote-receiver` cask. It is not shipped from this repository.

```bash
just update-tap
```

This dispatches the `update-deck-cask` workflow in `douinc/homebrew-tap`, which downloads the published `Deck-{version}.dmg`, recomputes its SHA256, updates the cask and pushes. It needs the GitHub release to exist and `gh` auth with workflow access to the tap.

Users install with:

```bash
brew tap douinc/tap
brew install --cask deck
```

> The repository `douinc/homebrew-tap` resolves to the tap name `douinc/tap`. The cask runs a `postflight` that opens the Accessibility pane, so Homebrew may ask the user to trust the tap once: `brew trust douinc/tap`. The old standalone `douinc/deck` tap is retired; existing users should `brew untap douinc/deck` and tap `douinc/tap`.

## Build configuration

```yaml
targets:
  DeckMac:
    settings:
      base:
        ENABLE_HARDENED_RUNTIME: YES
      configs:
        Release:
          CODE_SIGN_STYLE: Manual
          CODE_SIGN_IDENTITY: "Developer ID Application"
          CODE_SIGN_INJECT_BASE_ENTITLEMENTS: NO
          OTHER_CODE_SIGN_FLAGS: "--timestamp"
```

| Setting | Purpose |
|---------|---------|
| `ENABLE_HARDENED_RUNTIME` | Required for notarization |
| `CODE_SIGN_IDENTITY` | Developer ID, not Apple Distribution |
| `CODE_SIGN_INJECT_BASE_ENTITLEMENTS: NO` | Keeps the debug entitlement out of Release builds |
| `--timestamp` | Required for notarization |

Info.plist keys belong in each target's `info.properties` in `project.yml`. MultipeerConnectivity needs `NSBonjourServices` and `NSLocalNetworkUsageDescription` on both the Mac and iPhone targets; the iPhone also needs `NSSupportsLiveActivities`, and the watch needs `NSMotionUsageDescription` and the `self-care` background mode.

## Website and marketing assets

The landing page, the App Store panels and the film share one look: Archivo set condensed, on fields in the app's own timer tints (mint `#8fedcc`, amber `#ffd17a`, orange `#ff9e5c`, coral `#ff6b66`), with the thumb arcs extended across each field.

| Asset | Source | Output |
|-------|--------|--------|
| Landing page | `index.html` | [deck.dou.so](https://deck.dou.so) |
| Translated landing pages | `localization/landing/*.json` and `index.html` | `python3 scripts/build-site.py` writes `ko/`, `ja/`, `zh/`, `es/`, `fr/`, `de/` and `pt/` |
| Support page | `support/index.html` | [deck.dou.so/support](https://deck.dou.so/support) |
| Privacy and terms | `PRIVACY_POLICY.html`, `TERMS_OF_SERVICE.html` | Linked from the site and the paywall |
| App captures | `just capture` (`marketing/capture.py`) | The phone screens in `public/web/`, `marketing/appstore/captures/` and `marketing/remote-keyboard/captures/` |
| Store screenshots and previews | `just panels` (`marketing/remote-keyboard/render.py`) | Eight PNGs and `preview.mp4` in each of `app-store/` and `google-play/` under `marketing/remote-keyboard/`, plus `public/web/og.png` and `shortcut.webp` |
| README gallery | Selected PNGs from those two directories | Referenced directly in `README.md` |
| YouTube film | `just film` (`marketing/remote-keyboard/youtube.py`) | `Deck-YouTube.mp4` and `public/web/remote-poster.webp` · [Published video](https://youtu.be/OWpumppCfY8) |
| Store texts | `marketing/store-listings/*.md` | Pasted into App Store Connect and Play Console |
| App icons and logos | `deck-logo.png` | `just regen-icons` |

GitHub Pages serves the repository root on `main`. Keep the store links in `index.html` current before rendering the film. The end card uses them for its QR codes.

`just assets` rebuilds the captures, panels and film in one go. It needs Xcode, uv, Chrome and FFmpeg, and `video/assets/sfx` for the sounds. See [[Releasing]] for when to run it and how it works.

Keep `marketing/appstore/` and `marketing/play/`: the panels are built from their templates.

## Wiki

The wiki's source is the `wiki/` directory. `.github/workflows/wiki-sync.yml` copies it to the GitHub wiki on every push to `main` that touches `wiki/**`. Edit the files here, not in the GitHub wiki UI; the sync replaces the wiki's contents.
