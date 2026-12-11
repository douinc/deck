#!/usr/bin/env bash
# Captures the remote's states from the iOS Simulator into captures/ (1320 × 2868),
# the screens that index.html places inside each panel. Run render.sh afterwards.
# Requires Xcode with an iPhone Pro Max simulator, and XcodeGen's Deck.xcodeproj.
set -euo pipefail
cd "$(dirname "$0")"

DEVICE="${DEVICE:-iPhone 18 Pro Max}"
BUNDLE=com.dou.clicker-ios
DERIVED="$PWD/../../build/appstore-captures"

# SCREENSHOT_MODE forces a subscribed state, so there is no trial banner
xcodebuild -project ../../Deck.xcodeproj -scheme DeckiOS \
  -destination "platform=iOS Simulator,name=$DEVICE" \
  -derivedDataPath "$DERIVED" \
  SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG SCREENSHOT_MODE' \
  CODE_SIGNING_ALLOWED=NO build | grep -E 'error:|BUILD' || true
APP="$DERIVED/Build/Products/Debug-iphonesimulator/Deck.app"
[ -d "$APP" ] || { echo "❌ Build failed"; exit 1; }

xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl bootstatus "$DEVICE" >/dev/null
xcrun simctl status_bar "$DEVICE" override --time 09:41 \
  --dataNetwork wifi --wifiBars 3 --cellularMode active --cellularBars 4 \
  --batteryState charging --batteryLevel 100
xcrun simctl install "$DEVICE" "$APP"

# Every capture: the remote without a Mac, past onboarding and the tips card,
# on the default layout whatever was arranged on this simulator before.
COMMON=(-previewRemote -previewMacName "MacBook Pro" -hasCompletedOnboarding YES -hasSeenRemoteTips YES
        -arcButtonPositions '{}' -arcHiddenButtons '()' -pointerMode aim)

capture() {
  local name=$1; shift
  xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
  xcrun simctl launch "$DEVICE" "$BUNDLE" "${COMMON[@]}" "$@" >/dev/null
  sleep 6   # Lets the timer arc finish gliding and the home indicator fade
  xcrun simctl io "$DEVICE" screenshot "captures/$name.png" >/dev/null 2>&1
  echo "  captures/$name.png"
}

# The first launch after an install is slow: spend it on a frame that is thrown away
capture warmup
rm -f captures/warmup.png

# A 20-minute talk: 12:18, 4:00 and 1:15 left
RUN=(-previewRunning -previewLimit 1200)
capture run-mint   "${RUN[@]}" -previewElapsed 462
capture run-amber  "${RUN[@]}" -previewElapsed 960
capture run-urgent "${RUN[@]}" -previewElapsed 1125
capture pointer    "${RUN[@]}" -previewElapsed 462 -previewPointer
capture left       "${RUN[@]}" -previewElapsed 462 -handedness left
capture arranging  -previewArranging

xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl status_bar "$DEVICE" clear
xcrun simctl shutdown "$DEVICE"
echo "✅ Captured. Now run ./render.sh"
