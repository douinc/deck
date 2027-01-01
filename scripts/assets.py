"""Which generated asset depends on which source, and whether it is up to date.

Each group's inputs are hashed when it is generated and kept in
marketing/stamps.json. If they have changed since, the group is stale.
"""

import fcntl
import hashlib
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STAMPS = ROOT / "marketing/stamps.json"

PANELS = [
    "marketing/remote-keyboard/captures/*", "marketing/remote-keyboard/render.py",
    "marketing/remote-keyboard/scenes.*", "marketing/remote-keyboard/motion.js",
    "marketing/remote-keyboard/demo.css", "marketing/remote-keyboard/watch.js",
    "marketing/appstore/index.html", "marketing/appstore/style.css", "marketing/appstore/rings.js",
    "marketing/play/index.html", "marketing/play/play.css", "marketing/play/android.js",
    "marketing/appstore/captures/watch.png",
]
# Group: (what it is, how to refresh it, inputs)
GROUPS = {
    "captures": ("iPhone captures and landing page images", "just capture", [
        "iPhoneApp/ArcRemoteView.swift", "iPhoneApp/ArcArrangement.swift", "iPhoneApp/KeyboardController.swift",
        "iPhoneApp/PresentationRemoteiPhoneApp.swift", "marketing/capture.py"]),
    "panels": ("Store panels and preview videos", "just panels", PANELS),
    "film": ("YouTube film", "just film", [
        *PANELS, "marketing/remote-keyboard/youtube.*", "marketing/appstore/captures/logo.png"]),
    "firmware": ("USB receiver firmware in the desktop apps", "raise the version in UsbReceiver/protocol.h, then just firmware", [
        "UsbReceiver/*.h", "UsbReceiver/*.ino", "UsbReceiver/firmware/*"]),
    "watch": ("Apple Watch pictures", "just capture-watch, update the product photos, then just accept-asset watch", [
        "WatchApp/*.swift", "marketing/appstore/captures/watch.png",
        "marketing/remote-keyboard/captures/watch-product.png", "public/web/watch-product.webp"]),
}


def digest(group):
    """Hash of the group's inputs. Ignored and missing files don't count, so CI agrees."""
    files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "--", *GROUPS[group][2]],
                           cwd=ROOT, check=True, text=True, capture_output=True).stdout.split("\n")
    total = hashlib.sha256()
    for name in sorted({f for f in files if f and (ROOT / f).is_file()}):
        total.update(name.encode() + b"\0" + hashlib.sha256((ROOT / name).read_bytes()).digest())
    return total.hexdigest()


def stamps():
    return json.loads(STAMPS.read_text()) if STAMPS.exists() else {}


def stamp(group):
    # `just assets` renders the panels and the film at the same time
    with open(__file__) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        _write(group)


def _write(group):
    STAMPS.write_text(json.dumps({**stamps(), group: digest(group)}, indent=2, sort_keys=True) + "\n")


def stale():
    known = stamps()
    return [group for group in GROUPS if known.get(group) != digest(group)]
