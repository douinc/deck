# Deck - Presentation Remote System
# Run `just` to see available commands

set shell := ["bash", "-uc"]
set dotenv-filename := ".env.local"

# Find the most recently modified DerivedData folder
derived_data := `ls -td ~/Library/Developer/Xcode/DerivedData/Deck-* 2>/dev/null | head -1`
mac_app := derived_data + "/Build/Products/Debug/Deck.app"
release_mac_app := derived_data + "/Build/Products/Release/Deck.app"
ios_app := derived_data + "/Build/Products/Debug-iphoneos/Deck.app"
ios_sim_app := derived_data + "/Build/Products/Debug-iphonesimulator/Deck.app"

# Version from Info.plist
version := `/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" MacApp/Info.plist 2>/dev/null || echo "1.0.0"`

dmg_name := "Deck"
mac_logo := "public/logo/mac-logo.png"
notary_profile := "notarytool-profile"
signing_identity := "Developer ID Application: DOU Inc. (HD35YQ72U4)"

# ─────────────────────────────────────────────────────────────────────────────
# Development
# ─────────────────────────────────────────────────────────────────────────────

# Show available commands
default:
    @just --list

# Generate Xcode project from project.yml
generate:
    xcodegen generate

# Regenerate all app icons + marketing logos from deck-logo.png
# App icons are flattened onto white (no alpha — required by the App Store);
# public/logo/*.png keep transparency for the DMG/marketing use.
regen-icons:
    #!/usr/bin/env bash
    set -euo pipefail
    command -v magick >/dev/null || { echo "❌ ImageMagick not found (brew install imagemagick)"; exit 1; }
    SRC="deck-logo.png"
    [ -f "$SRC" ] || { echo "❌ $SRC not found"; exit 1; }

    opaque() { magick "$SRC" -resize "${1}x${1}" -background white -flatten -alpha off "$2"; echo "  $2 (${1}px)"; }
    alpha()  { magick "$SRC" -resize "${1}x${1}" "$2"; echo "  $2 (${1}px, alpha)"; }
    # padded opaque: scale logo to a fraction of the canvas, center on white (watch face needs buffer)
    padded() { local inner; inner=$(awk "BEGIN{printf \"%d\", $1*$3}"); \
               magick "$SRC" -resize "${inner}x${inner}" -background white -gravity center -extent "${1}x${1}" -alpha off "$2"; \
               echo "  $2 (${1}px, ${3}x buffer)"; }

    echo "🖼  Mac AppIcon:"
    for s in 16 32 64 128 256 512 1024; do
        opaque $s "MacApp/Assets.xcassets/AppIcon.appiconset/icon-$s.png"
    done
    echo "📱 iPhone AppIcon:"
    opaque 1024 "iPhoneApp/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
    echo "⌚ Watch AppIcon (padded for circular face):"
    padded 1024 "WatchApp/Assets.xcassets/AppIcon.appiconset/icon-1024.png" 0.70
    echo "🖼  DeckLogo imageset (in-app, transparent):"
    alpha 80  "iPhoneApp/Assets.xcassets/DeckLogo.imageset/deck-logo.png"
    alpha 160 "iPhoneApp/Assets.xcassets/DeckLogo.imageset/deck-logo@2x.png"
    alpha 240 "iPhoneApp/Assets.xcassets/DeckLogo.imageset/deck-logo@3x.png"
    echo "🎨 Marketing logos:"
    alpha 1024 "public/logo/mac-logo.png"
    alpha 1024 "public/logo/ios-logo.png"
    echo "✅ Icons regenerated from $SRC"

# Build Mac menu bar app
build-mac:
    xcodebuild -scheme DeckMac build

# Build iOS app for physical device
build-ios:
    @if [ -z "${XCODE_DEVICE_ID:-}" ]; then \
        echo "Error: XCODE_DEVICE_ID not set. Create .env.local with XCODE_DEVICE_ID=your-udid"; \
        exit 1; \
    fi
    xcodebuild -scheme DeckiOS -destination 'id={{ env("XCODE_DEVICE_ID", "") }}' build

# Build iOS app for simulator
build-sim:
    xcodebuild -scheme DeckiOS -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.2' build

# Build and run iOS app in simulator
run-sim: build-sim
    xcrun simctl boot "iPhone 16" 2>/dev/null || true
    xcrun simctl install booted "{{ ios_sim_app }}"
    xcrun simctl launch booted com.dou.clicker-ios

# Build and run Mac app
run-mac: build-mac
    #!/usr/bin/env bash
    set -euo pipefail
    # Resolve DerivedData at runtime (parse-time vars are empty on a fresh checkout)
    derived=$(ls -td ~/Library/Developer/Xcode/DerivedData/Deck-* 2>/dev/null | head -1)
    if [ -z "$derived" ]; then echo "❌ No Deck DerivedData folder found — did the build run?"; exit 1; fi
    open "$derived/Build/Products/Debug/Deck.app"

# Build (Release) and install Mac app into /Applications
install-mac: build-mac-release
    #!/usr/bin/env bash
    set -euo pipefail
    # Resolve DerivedData at runtime (parse-time vars are empty on a fresh checkout)
    derived=$(ls -td ~/Library/Developer/Xcode/DerivedData/Deck-* 2>/dev/null | head -1)
    if [ -z "$derived" ]; then echo "❌ No Deck DerivedData folder found — did the build run?"; exit 1; fi
    app="$derived/Build/Products/Release/Deck.app"
    if [ ! -d "$app" ]; then echo "❌ $app not found — did the build succeed?"; exit 1; fi
    echo "📦 Installing Deck.app → /Applications ..."
    # Quit any running instance so the bundle can be replaced cleanly
    osascript -e 'quit app "Deck"' 2>/dev/null || true
    rm -rf "/Applications/Deck.app"
    ditto "$app" "/Applications/Deck.app"
    echo "✅ Installed: /Applications/Deck.app"
    open "/Applications/Deck.app"

# Build and install iOS app on device
install-ios: build-ios
    @if [ -z "${DEVICECTL_ID:-}" ]; then \
        echo "Error: DEVICECTL_ID not set. Run 'xcrun devicectl list devices' to find your device UUID"; \
        exit 1; \
    fi
    xcrun devicectl device install app --device {{ env("DEVICECTL_ID", "") }} "{{ ios_app }}"

# Build, install, and launch iOS app on device
run-ios: install-ios
    xcrun devicectl device process launch --device {{ env("DEVICECTL_ID", "") }} com.dou.clicker-ios

# Build and deploy iPhone + Watch apps to physical devices
deploy: build-ios
    @echo "📱 Installing iPhone + Watch apps on device..."
    xcrun devicectl device install app --device {{ env("DEVICECTL_ID", "") }} "{{ ios_app }}"
    @echo ""
    @echo "✅ Deployed! Watch app will sync to your paired Apple Watch automatically."
    @echo "   If it doesn't appear, open the Watch app on iPhone → My Watch → Installed Apps"

# Uninstall iOS app from device (removes app + all data)
uninstall-ios:
    @if [ -z "${DEVICECTL_ID:-}" ]; then \
        echo "Error: DEVICECTL_ID not set. Run 'xcrun devicectl list devices' to find your device UUID"; \
        exit 1; \
    fi
    @echo "🗑️  Uninstalling Deck from device..."
    xcrun devicectl device uninstall app --device {{ env("DEVICECTL_ID", "") }} com.dou.clicker-ios || echo "App not installed or already removed"
    @echo "✅ App and all data removed"

# Complete clean reinstall: uninstall, clean build, install fresh
clean-install-ios: uninstall-ios clean build-ios install-ios
    @echo "✅ Fresh installation complete"

# Build and run iOS app in screenshot mode (no trial banner)
screenshot:
    xcodebuild -scheme DeckiOS \
        -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.2' \
        SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG SCREENSHOT_MODE' \
        build
    xcrun simctl boot "iPhone 16" 2>/dev/null || true
    xcrun simctl install booted "{{ ios_sim_app }}"
    xcrun simctl launch booted com.dou.clicker-ios

# Clean build artifacts
clean:
    xcodebuild -scheme DeckMac clean
    xcodebuild -scheme DeckiOS clean
    @echo "🧹 Cleaning up mounted volumes and installed app (requires sudo)..."
    -sudo umount -f /Volumes/Deck 2>/dev/null || true
    -sudo rm -rf /Volumes/Deck 2>/dev/null || true
    -sudo rm -rf /Applications/Deck.app 2>/dev/null || true
    @echo "✅ Clean complete"

# List connected iOS devices
list-devices:
    xcrun xctrace list devices

# ─────────────────────────────────────────────────────────────────────────────
# iOS App Store Distribution
# ─────────────────────────────────────────────────────────────────────────────

# Archive iOS app for App Store
archive-ios:
    xcodebuild archive \
        -scheme DeckiOS \
        -archivePath ./build/Deck.xcarchive \
        -destination 'generic/platform=iOS'

# Export and upload iOS app to App Store Connect
upload-ios:
    xcodebuild -exportArchive \
        -archivePath ./build/Deck.xcarchive \
        -exportPath ./build/export \
        -exportOptionsPlist ExportOptions.plist \
        -allowProvisioningUpdates

# Archive and upload iOS app to App Store Connect
release-ios: archive-ios upload-ios

# ─────────────────────────────────────────────────────────────────────────────
# Mac GitHub Distribution (Signed + Notarized DMG)
# ─────────────────────────────────────────────────────────────────────────────

# Build Mac app in Release configuration
build-mac-release:
    xcodebuild -scheme DeckMac -configuration Release build

# Verify app is signed correctly for distribution
verify-signing: build-mac-release
    @echo "🔍 Verifying code signature..."
    codesign --verify --deep --strict --verbose=2 "{{ release_mac_app }}"
    @echo ""
    @echo "🔍 Checking signing identity..."
    codesign -dvv "{{ release_mac_app }}" 2>&1 | grep "Authority"
    @echo ""
    @echo "🔍 Checking Hardened Runtime..."
    codesign -dvv "{{ release_mac_app }}" 2>&1 | grep -E "(flags|runtime)"
    @echo ""
    @echo "✅ Signature verification complete"

# Create DMG for Mac app distribution (unsigned)
dmg: build-mac-release
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p ./build
    rm -f "./build/{{ dmg_name }}-{{ version }}.dmg"
    echo "Creating DMG with custom icon..."

    # Create iconset from PNG
    rm -rf ./build/dmg-icon.iconset
    mkdir -p ./build/dmg-icon.iconset
    sips -s format png -z 16 16     "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_16x16.png
    sips -s format png -z 32 32     "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_16x16@2x.png
    sips -s format png -z 32 32     "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_32x32.png
    sips -s format png -z 64 64     "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_32x32@2x.png
    sips -s format png -z 128 128   "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_128x128.png
    sips -s format png -z 256 256   "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_128x128@2x.png
    sips -s format png -z 256 256   "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_256x256.png
    sips -s format png -z 512 512   "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_256x256@2x.png
    sips -s format png -z 512 512   "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_512x512.png
    sips -s format png -z 1024 1024 "{{ mac_logo }}" --out ./build/dmg-icon.iconset/icon_512x512@2x.png
    iconutil -c icns ./build/dmg-icon.iconset -o ./build/dmg-icon.icns

    # Create temp folder for DMG contents
    rm -rf ./build/dmg-temp
    mkdir -p ./build/dmg-temp
    cp -R "{{ release_mac_app }}" ./build/dmg-temp/
    ln -s /Applications ./build/dmg-temp/Applications

    # Create read-write DMG first
    hdiutil create -volname "{{ dmg_name }}" \
        -srcfolder ./build/dmg-temp \
        -ov -format UDRW \
        "./build/{{ dmg_name }}-rw.dmg"

    # Mount, set volume icon, unmount
    hdiutil attach "./build/{{ dmg_name }}-rw.dmg" -mountpoint "/Volumes/{{ dmg_name }}"
    cp ./build/dmg-icon.icns "/Volumes/{{ dmg_name }}/.VolumeIcon.icns"
    SetFile -a C "/Volumes/{{ dmg_name }}"
    hdiutil detach "/Volumes/{{ dmg_name }}"
    sleep 2

    # Convert to compressed read-only DMG
    hdiutil convert "./build/{{ dmg_name }}-rw.dmg" \
        -format UDZO \
        -o "./build/{{ dmg_name }}-{{ version }}.dmg"

    # Cleanup
    rm -rf ./build/dmg-temp ./build/dmg-icon.iconset ./build/dmg-icon.icns "./build/{{ dmg_name }}-rw.dmg"
    echo "✅ DMG created: ./build/{{ dmg_name }}-{{ version }}.dmg"

# Sign the DMG with Developer ID
sign-dmg: dmg
    @echo "🔏 Signing DMG..."
    codesign --force --sign "{{ signing_identity }}" "./build/{{ dmg_name }}-{{ version }}.dmg"
    @echo "✅ DMG signed"

# Submit DMG for notarization and wait for result
notarize: sign-dmg
    @echo "📤 Submitting for notarization..."
    xcrun notarytool submit "./build/{{ dmg_name }}-{{ version }}.dmg" \
        --keychain-profile {{ notary_profile }} \
        --wait
    @echo ""
    @echo "📎 Stapling notarization ticket..."
    xcrun stapler staple "./build/{{ dmg_name }}-{{ version }}.dmg"
    @echo ""
    @echo "✅ Notarization complete!"

# Verify the DMG is properly notarized
verify-notarization:
    @echo "🔍 Verifying notarization..."
    spctl --assess --type open --context context:primary-signature --verbose=2 "./build/{{ dmg_name }}-{{ version }}.dmg"
    @echo ""
    xcrun stapler validate "./build/{{ dmg_name }}-{{ version }}.dmg"
    @echo "✅ Notarization verified"

# Build, sign, notarize DMG and show GitHub release instructions
release-mac: notarize
    @echo ""
    @echo "📦 Mac DMG ready for GitHub release!"
    @echo "   File: ./build/{{ dmg_name }}-{{ version }}.dmg"
    @echo ""
    @echo "To create a GitHub release:"
    @echo "  gh release create v{{ version }} ./build/{{ dmg_name }}-{{ version }}.dmg \\"
    @echo "    --title 'Deck v{{ version }}' \\"
    @echo "    --notes 'Release notes here'"
    @echo ""

# ─────────────────────────────────────────────────────────────────────────────
# Notarization Setup
# ─────────────────────────────────────────────────────────────────────────────

# Check if Developer ID certificate is installed
check-signing:
    @echo "🔍 Looking for Developer ID Application certificate..."
    @security find-identity -v -p codesigning | grep "Developer ID Application" || \
        (echo "❌ No Developer ID Application certificate found!" && \
         echo "" && \
         echo "To create one:" && \
         echo "  1. Go to https://developer.apple.com/account/resources/certificates/list" && \
         echo "  2. Click + and select 'Developer ID Application'" && \
         echo "  3. Follow the prompts to create and download" && \
         echo "  4. Double-click the .cer file to install" && \
         exit 1)
    @echo "✅ Developer ID certificate found"

# Store notarization credentials in keychain (interactive)
setup-notary:
    @echo "📝 Setting up notarization credentials..."
    @echo "You'll need:"
    @echo "  - Your Apple ID email"
    @echo "  - Team ID: HD35YQ72U4"
    @echo "  - An app-specific password from https://appleid.apple.com"
    @echo ""
    xcrun notarytool store-credentials {{ notary_profile }} --team-id HD35YQ72U4

# Build the current version's tag on DOU's Mac: notarized DMG into build/, iPhone and Watch
# to App Store Connect ("false" skips that upload). Needs access to douinc/deck-release.
release-apple upload="true":
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{ upload }}" in true|false) ;; *) echo "❌ Use: just release-apple [true|false]"; exit 1 ;; esac
    git ls-remote --exit-code --tags origin "refs/tags/v{{ version }}" >/dev/null || { echo "❌ Push the tag v{{ version }} first"; exit 1; }
    run=$(gh workflow run release.yml -R douinc/deck-release -f version="{{ version }}" -f upload="{{ upload }}" | grep -oE '[0-9]+$')
    echo "🔨 https://github.com/douinc/deck-release/actions/runs/$run"
    sleep 10
    gh run watch "$run" -R douinc/deck-release --exit-status --interval 15 >/dev/null \
        || { echo "❌ The build failed or can't be followed: see the link above"; exit 1; }
    mkdir -p build
    rm -f "build/Deck-{{ version }}.dmg"
    gh run download "$run" -R douinc/deck-release -n Deck-dmg -D build
    xcrun stapler validate "build/Deck-{{ version }}.dmg"
    echo "✅ build/Deck-{{ version }}.dmg is signed and notarized"

# Test-build the current version's tag, unsigned, on DOU's Mac (needs access to douinc/deck-release)
check-apple:
    gh workflow run check.yml -R douinc/deck-release -f version="{{ version }}"

# Put a pushed branch (default: the current one) on TestFlight for the internal testers, built on
# DOU's Mac. Nothing goes to review. Needs access to douinc/deck-release.
testflight branch="":
    #!/usr/bin/env bash
    set -euo pipefail
    branch="{{ branch }}"
    [ -n "$branch" ] || branch=$(git branch --show-current)
    pushed=$(git ls-remote origin "refs/heads/$branch" | cut -f1)
    [ -n "$pushed" ] || { echo "❌ Push $branch first"; exit 1; }
    if [ "$branch" = "$(git branch --show-current)" ]; then
        [ "$pushed" = "$(git rev-parse HEAD)" ] || { echo "❌ $branch differs from the pushed one: push or pull first"; exit 1; }
        [ -z "$(git status --porcelain)" ] || echo "⚠️  Uncommitted changes are not in this build"
    fi
    run=$(gh workflow run testflight.yml -R douinc/deck-release -f branch="$branch" | grep -oE '[0-9]+$')
    echo "🔨 $branch (${pushed:0:7}): https://github.com/douinc/deck-release/actions/runs/$run"
    sleep 10
    gh run watch "$run" -R douinc/deck-release --exit-status --interval 15 >/dev/null \
        || { echo "❌ The build failed or can't be followed: see the link above"; exit 1; }
    echo "✅ $branch is in TestFlight"

# Show the log from the last notarization submission
notary-log:
    @echo "📋 Recent notarization submissions:"
    xcrun notarytool history --keychain-profile {{ notary_profile }}

# ─────────────────────────────────────────────────────────────────────────────
# Android Remote (AndroidApp/, Kotlin + Jetpack Compose)
# ─────────────────────────────────────────────────────────────────────────────

# Build the Android debug APK
build-android:
    cd AndroidApp && ./gradlew assembleDebug

# Run Android unit tests and lint
test-android:
    cd AndroidApp && ./gradlew testDebugUnitTest lintDebug

# Build, install and launch the Android app on the connected device (adb)
run-android: build-android
    adb install -r AndroidApp/app/build/outputs/apk/debug/app-debug.apk
    adb shell monkey -p com.dou.deck -c android.intent.category.LAUNCHER 1

# Build the Play Store bundle (needs release signing configured)
bundle-android:
    cd AndroidApp && ./gradlew bundleRelease

# ─────────────────────────────────────────────────────────────────────────────
# Windows Receiver (WindowsApp/, Rust)
# ─────────────────────────────────────────────────────────────────────────────

# Run the Windows app's protocol tests on this machine
test-windows:
    cd WindowsApp && cargo test

# Type-check the Windows app for Windows (needs rustup with x86_64-pc-windows-msvc)
check-windows:
    cd WindowsApp && cargo check --target x86_64-pc-windows-msvc

# Build Deck.exe (run on Windows; CI builds it in .github/workflows/windows-app.yml)
build-windows:
    cd WindowsApp && cargo build --release

# ─────────────────────────────────────────────────────────────────────────────
# USB Receiver (UsbReceiver/, Seeed XIAO nRF52840 firmware)
# ─────────────────────────────────────────────────────────────────────────────

usb_fqbn := "Seeeduino:nrf52:xiaonRF52840Sense"
usb_tools := justfile_directory() + "/build/arm-toolchain"

# Run the USB receiver's protocol and key map tests on this machine
test-usb:
    mkdir -p build
    clang++ -std=c++11 -Wall -Wextra -fsanitize=address,undefined UsbReceiver/tests/test.cpp -o build/usb-receiver-test
    ./build/usb-receiver-test

# Install the Apple silicon toolchain for the USB receiver into build/ (once).
# Seeed's core only ships Intel tools, which don't run without Rosetta.
setup-usb:
    #!/usr/bin/env bash
    set -euo pipefail
    arduino-cli core list | grep -q '^Seeeduino:nrf52' || arduino-cli core install Seeeduino:nrf52 \
        --additional-urls https://files.seeedstudio.com/arduino/package_seeeduino_boards_index.json
    mkdir -p {{ usb_tools }}
    cd {{ usb_tools }}
    if [ ! -x gcc/bin/arm-none-eabi-g++ ]; then
        archive=arm-gnu-toolchain-14.2.rel1-darwin-arm64-arm-none-eabi.tar.xz
        [ -f "$archive" ] || curl -fL -o "$archive" "https://developer.arm.com/-/media/Files/downloads/gnu/14.2.rel1/binrel/$archive"
        echo "c7c78ffab9bebfce91d99d3c24da6bf4b81c01e16cf551eb2ff9f25b9e0a3818  $archive" | shasum -a 256 -c -
        mkdir -p gcc
        tar -xJf "$archive" -C gcc --strip-components 1
        rm "$archive"
    fi
    UV_TOOL_DIR="$PWD/uv" UV_TOOL_BIN_DIR="$PWD/bin" uv tool install -q adafruit-nrfutil==0.5.3.post16
    echo "✅ USB receiver toolchain ready"

# Build the USB receiver firmware (run `just setup-usb` once first).
# ctags (Intel only too) would generate function prototypes; the sketch needs none.
build-usb:
    arduino-cli compile -b {{ usb_fqbn }} --output-dir build/usb-receiver \
        --build-property 'compiler.path={{ usb_tools }}/gcc/bin/' \
        --build-property 'tools.ctags.cmd.path=/usr/bin/true' \
        --build-property 'tools.nrfutil.cmd={{ usb_tools }}/bin/adafruit-nrfutil' \
        --build-property 'compiler.c.elf.extra_flags=-Wl,--wrap=tud_descriptor_string_cb' UsbReceiver

# Build the firmware the desktop apps carry. Commit the result; raise the version in protocol.h first.
firmware: build-usb
    mkdir -p UsbReceiver/firmware
    unzip -p build/usb-receiver/UsbReceiver.ino.zip UsbReceiver.ino.bin > UsbReceiver/firmware/deck-usb.bin
    python3 scripts/release-check.py --accept firmware
    @strings -a UsbReceiver/firmware/deck-usb.bin | grep DECK-USB-FIRMWARE

# Build and flash the USB receiver on the connected board
flash-usb: build-usb
    #!/usr/bin/env bash
    set -euo pipefail
    find_port() { arduino-cli board list | awk '/xiaonRF52840/ && /^\/dev/ {print $1; exit}'; }
    port=${USB_RECEIVER_PORT:-$(find_port)}
    if [ -z "$port" ]; then echo "❌ No board found. Plug it in, or set USB_RECEIVER_PORT."; exit 1; fi
    if [ ! -e "$port" ]; then echo "❌ $port doesn't exist"; exit 1; fi
    # A 1200 baud touch reboots the running firmware into the bootloader. The port goes away
    # and comes back, maybe under another name. It stays if the bootloader was already running.
    stty -f "$port" 1200 || true
    for _ in {1..30}; do [ -e "$port" ] || break; sleep 0.1; done
    for _ in {1..100}; do [ -e "$port" ] && break; sleep 0.1; done
    if [ ! -e "$port" ]; then port=$(find_port); fi
    if [ -z "$port" ]; then echo "❌ The board didn't come back. Double-tap its reset button and try again."; exit 1; fi
    sleep 1
    # adafruit-nrfutil exits with 0 even when it fails, so look for its last line
    log=$(mktemp)
    trap 'rm -f "$log"' EXIT
    {{ usb_tools }}/bin/adafruit-nrfutil dfu serial -pkg build/usb-receiver/UsbReceiver.ino.zip \
        -p "$port" -b 115200 --singlebank 2>&1 | tee "$log" || true
    if ! grep -q "Device programmed" "$log"; then
        echo "❌ Not flashed. Double-tap the board's reset button and run this again."
        exit 1
    fi
    echo "✅ Flashed"

# Rebuild the USB receiver's printed case (STLs, 3MF, landing page model) from UsbReceiver/case/build.py.
# The preview image needs Blender and is skipped without it.
case-usb:
    uv run --script UsbReceiver/case/build.py
    uv run --script UsbReceiver/case/web.py
    if command -v blender >/dev/null; then blender -b --factory-startup -P UsbReceiver/case/render.py >/dev/null; fi
    uv run --with pillow python -c "from PIL import Image; Image.open('UsbReceiver/case/preview.png').convert('RGB').save('public/web/deck-case.webp', quality=82)"

# Show the USB receiver's status output
monitor-usb:
    #!/usr/bin/env bash
    set -euo pipefail
    port=${USB_RECEIVER_PORT:-$(arduino-cli board list | awk '/xiaonRF52840/ && /^\/dev/ {print $1; exit}')}
    arduino-cli monitor -p "$port"

# ─────────────────────────────────────────────────────────────────────────────
# Release assets (see wiki/Releasing.md)
# ─────────────────────────────────────────────────────────────────────────────

# Check versions, texts and generated images for a release ("--strict" also fails on stale assets)
release-check *args:
    python3 scripts/release-check.py {{ args }}

# Rebuild every generated image and video from the current app
assets: capture
    #!/usr/bin/env bash
    set -euo pipefail
    just film & film=$!
    just panels
    wait $film

# Photograph the current iPhone app in a simulator, for the website, store panels and films
capture:
    just generate
    uv run --script marketing/capture.py

# Photograph the Apple Watch app (then update the watch product photos to match)
capture-watch:
    just generate
    uv run --script marketing/capture.py --watch

# Render the store panels, preview videos and the website's share image
panels:
    uv run --script marketing/remote-keyboard/render.py

# Render the YouTube film and its poster
film:
    uv run --script marketing/remote-keyboard/youtube.py

# Record that an asset still matches the app, after looking at it (captures, panels, film, watch)
accept-asset group:
    python3 scripts/release-check.py --accept {{ group }}

# Offer the current version to every installed copy of Deck for Mac and Windows. Run it last:
# the GitHub release needs its DMG and Deck.exe. Needs the "douinc.deck" update key in the keychain.
publish-updates:
    python3 scripts/publish-updates.py {{ version }} --upload

# ─────────────────────────────────────────────────────────────────────────────
# Homebrew Tap
# ─────────────────────────────────────────────────────────────────────────────

# Refresh the deck cask in the shared douinc tap (github.com/douinc/homebrew-tap) after a release.
# The deck cask lives alongside clicker-remote-receiver in that repo; this triggers the tap's
# update-deck-cask workflow, which downloads the published DMG and recomputes the sha256.
# Requires the GitHub release (Deck-{{ version }}.dmg) to exist first, and `gh` auth with
# workflow access to douinc/homebrew-tap.
update-tap:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "🍺 Dispatching homebrew-tap to update deck → v{{ version }} ..."
    gh workflow run update-deck-cask.yml -R douinc/homebrew-tap -f version="{{ version }}"
    echo "✅ Dispatched. Watch the run:  gh run watch -R douinc/homebrew-tap"
    echo "   Install: brew tap douinc/tap && brew install --cask deck"
