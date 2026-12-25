#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
"""Photographs the current iPhone app for the store panels, films and website.

    uv run --script marketing/capture.py              # build, capture, update public/web
    uv run --script marketing/capture.py --no-build   # reuse the last build
    uv run --script marketing/capture.py --watch      # the Apple Watch screen instead

Builds the app with SCREENSHOT_MODE, opens it in each state below on an iPhone
Pro Max simulator (made on first use, so yours are left alone) and saves the
screens. The app also writes where its buttons are, so the films' thumb lands on them.
"""

import json
import re
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "scripts"))
from assets import stamp  # noqa: E402

DEVICE = "Deck Captures"
MODEL = "Pro Max"
SIZE = (1320, 2868)     # The 6.9" screen every template is drawn for
BUNDLE = "com.dou.clicker-ios"
BUILD = ROOT / "build/captures"
FILM, STORE, WEB = HERE / "remote-keyboard/captures", HERE / "appstore/captures", ROOT / "public/web"

BASE = ["-previewRemote", "-previewName", "Studio", "-hasCompletedOnboarding", "YES", "-hasSeenRemoteTips", "YES",
        "-previewLimit", "1200", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
RUN = ["-previewRunning"]
LEFT_12_18, LEFT_4_00, LEFT_1_15 = (["-previewElapsed", str(1200 - left)] for left in (738, 240, 75))

# State: (launch arguments, capture, landing page image)
STATES = {
    "home": (LEFT_12_18, FILM / "deckhome.png", "remote"),
    "trackpad": ([*LEFT_12_18, "-pointerMode", "trackpad"], FILM / "deckpad.png", None),
    "scroll": ([*LEFT_12_18, "-previewScroll"], FILM / "deckscroll.png", "scroll"),
    "typing": ([*LEFT_12_18, "-previewTyping"], FILM / "decktype.png", None),
    "mint": ([*LEFT_12_18, *RUN], STORE / "run-mint.png", "run-mint"),
    "amber": ([*LEFT_4_00, *RUN], STORE / "run-amber.png", "run-amber"),
    "urgent": ([*LEFT_1_15, *RUN], STORE / "run-urgent.png", "run-urgent"),
    "pointer": ([*LEFT_12_18, *RUN, "-previewPointer"], STORE / "pointer.png", "pointer"),
    "left": ([*LEFT_12_18, *RUN, "-handedness", "left"], STORE / "left.png", "left"),
    "arranging": (["-previewArranging"], STORE / "arranging.png", "arranging"),
}


def run(*args, **options):
    return subprocess.run([str(a) for a in args], check=True, text=True, capture_output=True, **options).stdout


def simctl(*args):
    return run("xcrun", "simctl", *args)


def device(name=DEVICE, model=MODEL, platform="iOS"):
    """The simulator used only for captures, on the newest runtime."""
    for devices in json.loads(simctl("list", "devices", "available", "-j"))["devices"].values():
        for found in devices:
            if found["name"] == name:
                return found["udid"]
    types = [t for t in json.loads(simctl("list", "devicetypes", "-j"))["devicetypes"] if model in t["name"]]
    runtimes = [r for r in json.loads(simctl("list", "runtimes", "available", "-j"))["runtimes"] if r["platform"] == platform]
    newest = max(runtimes, key=lambda r: [int(n) for n in r["version"].split(".")])
    supported = {t["identifier"] for t in newest["supportedDeviceTypes"]}
    kind = max((t for t in types if t["identifier"] in supported),
               key=lambda t: int(re.search(r"\d+", t["name"])[0]))
    print(f"Making the simulator “{name}”: {kind['name']}, {platform} {newest['version']}")
    return simctl("create", name, kind["identifier"], newest["identifier"]).strip()


def build(udid, scheme="DeckiOS"):
    print("Building the app…")
    log = BUILD / "build.log"
    BUILD.mkdir(parents=True, exist_ok=True)
    with log.open("w") as out:
        done = subprocess.run(["xcodebuild", "-project", ROOT / "Deck.xcodeproj", "-scheme", scheme,
                               "-destination", f"id={udid}", "-derivedDataPath", BUILD,
                               "SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG SCREENSHOT_MODE", "build"],
                              stdout=out, stderr=subprocess.STDOUT)
    if done.returncode:
        sys.exit(f"The build failed: see {log}")


def shoot(udid, arguments, target):
    simctl("launch", "--terminate-running-process", udid, BUNDLE, *BASE, *arguments)
    time.sleep(4)
    simctl("io", udid, "screenshot", target)
    image = Image.open(target).convert("RGB")
    if image.size != SIZE:
        sys.exit(f"{DEVICE} is {image.size}, the templates need {SIZE}. Delete it and pick another MODEL.")
    image.save(target, optimize=True)
    return image


def watch():
    """The watch screen. The product photos that show it are edited separately."""
    udid = device("Deck Watch Captures", "(46mm)", "watchOS")
    simctl("bootstatus", udid, "-b")
    if "--no-build" not in sys.argv:
        build(udid, "DeckWatch")
    app, = (BUILD / "Build/Products/Debug-watchsimulator").glob("*.app")
    simctl("install", udid, app)
    target = STORE / "watch.png"
    try:
        simctl("launch", "--terminate-running-process", udid, f"{BUNDLE}.watchkitapp",
               "-previewRemote", "-AppleLanguages", "(en)", "-AppleLocale", "en_US")
        time.sleep(6)
        simctl("io", udid, "screenshot", target)
    finally:
        simctl("shutdown", udid)
    image = Image.open(target).convert("RGB")
    # The simulator has no paired iPhone, so watchOS shows a red icon beside the time
    for x in range(image.width):
        for y in range(90):
            red, green, _ = image.getpixel((x, y))
            if red > green + 10:
                image.putpixel((x, y), (0, 0, 0))
    image.save(target, optimize=True)
    image.save(WEB / "watch.webp", quality=88, method=6)
    print(f"  watch: {target.relative_to(ROOT)} {image.size}, watch.webp")


def main():
    if "--watch" in sys.argv:
        return watch()
    udid = device()
    simctl("bootstatus", udid, "-b")
    # The on-screen keyboard only shows without a hardware one
    subprocess.run(["defaults", "write", "com.apple.iphonesimulator", "DevicePreferences", "-dict-add", udid,
                    "<dict><key>ConnectHardwareKeyboard</key><false/></dict>"], check=True)
    if "--no-build" not in sys.argv:
        build(udid)
    simctl("install", udid, BUILD / "Build/Products/Debug-iphonesimulator/Deck.app")
    simctl("status_bar", udid, "override", "--time", "9:41", "--batteryState", "discharging", "--batteryLevel", "100",
           "--dataNetwork", "wifi", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4")
    simctl("ui", udid, "appearance", "dark")
    # iOS explains slide-to-type over the first keyboard it shows
    for domain in ("com.apple.Preferences", "com.apple.keyboard.preferences"):
        simctl("spawn", udid, "defaults", "write", domain, "DidShowContinuousPathIntroduction", "-bool", "true")
    container = Path(simctl("get_app_container", udid, BUNDLE, "data").strip())
    try:
        for name, (arguments, target, web) in STATES.items():
            image = shoot(udid, arguments, target)
            if web:
                image.resize((720, 1564), Image.Resampling.LANCZOS).save(WEB / f"{web}.webp", quality=88, method=6)
            if name == "typing":
                # The key panel and keyboard the shortcut scene slides up
                width, height = SIZE
                image.crop((0, height - width * 950 // 920, width, height)).resize(
                    (920, 950), Image.Resampling.LANCZOS).save(FILM / "shortcut-keys.png", optimize=True)
            if name == "home":
                (FILM / "layout.json").write_text((container / "Library/Caches/preview-layout.json").read_text() + "\n")
            print(f"  {name}: {target.relative_to(ROOT)}" + (f", {web}.webp" if web else ""))
    finally:
        simctl("status_bar", udid, "clear")
        simctl("shutdown", udid)
    stamp("captures")


if __name__ == "__main__":
    main()
