#!/usr/bin/env python3
"""Offers a published release to the Mac and Windows apps that are already installed.

    python3 scripts/publish-updates.py 2.5.1            # sign and check, into build/updates/
    python3 scripts/publish-updates.py 2.5.1 --upload   # also add both files to the GitHub release

Run it last: the release must already have the notarized DMG and Deck.exe. Installed
copies read these two files from the newest release:

    appcast.xml               Mac (Sparkle)
    Deck-windows-update.txt   Windows (WindowsApp/src/update.rs)

The private key is in the login keychain of whoever releases, as "douinc.deck".
See wiki/Releasing.md.
"""

import argparse
import base64
import hashlib
import re
import subprocess
import sys
import tempfile
import urllib.request
from email.utils import formatdate
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
DOWNLOADS = "https://github.com/douinc/deck/releases/download"
ACCOUNT = "douinc.deck"
SPARKLE = "2.11.2"
SPARKLE_SHA256 = "5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528"


def run(*command):
    return subprocess.run([str(c) for c in command], check=True, text=True, stdout=subprocess.PIPE).stdout.strip()


def fetch(url):
    with urllib.request.urlopen(url, timeout=60) as response:
        return response.read()


def sparkle_tools():
    folder = ROOT / f"build/sparkle-{SPARKLE}"
    if not (folder / "bin/sign_update").exists():
        data = fetch(f"https://github.com/sparkle-project/Sparkle/releases/download/{SPARKLE}/Sparkle-{SPARKLE}.tar.xz")
        if hashlib.sha256(data).hexdigest() != SPARKLE_SHA256:
            sys.exit("❌ The Sparkle download has the wrong checksum")
        folder.mkdir(parents=True, exist_ok=True)
        subprocess.run(["tar", "-xJf", "-", "-C", str(folder)], input=data, check=True)
    return folder / "bin"


def sign(tools, path):
    signature = run(tools / "sign_update", "--account", ACCOUNT, "-p", path)
    run(tools / "sign_update", "--account", ACCOUNT, "--verify", path, signature)
    return signature


def release_notes(version):
    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    section = re.search(rf"^## v{re.escape(version)}\n+(.*?)(?=^## |\Z)", changelog, re.M | re.S)
    if not section:
        sys.exit(f"❌ CHANGELOG.md has no v{version} section")
    return section[1].strip()


def appcast(version, url, dmg, signature, notes):
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Deck</title>
    <item>
      <title>{version}</title>
      <pubDate>{formatdate()}</pubDate>
      <sparkle:version>{version}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown">{escape(notes)}</description>
      <enclosure url="{url}" length="{dmg.stat().st_size}" type="application/octet-stream" sparkle:edSignature="{signature}"/>
    </item>
  </channel>
</rss>
"""


def windows_manifest(tools, version, exe):
    with tempfile.NamedTemporaryFile() as signed:
        signed.write(f"deck-windows {version}\n".encode() + exe)
        signed.flush()
        return f"{version}\n{base64.b64decode(sign(tools, signed.name)).hex()}\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version")
    parser.add_argument("--upload", action="store_true")
    arguments = parser.parse_args()
    version = arguments.version
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        sys.exit("❌ Not a version number")

    tools = sparkle_tools()
    key = run(tools / "generate_keys", "--account", ACCOUNT, "-p")
    if f"SUPublicEDKey: {key}\n" not in (ROOT / "project.yml").read_text():
        sys.exit("❌ The key in this keychain isn't the one in project.yml: installed copies would refuse the update")
    if base64.b64decode(key).hex() not in (ROOT / "WindowsApp/src/update.rs").read_text():
        sys.exit("❌ The key in this keychain isn't the one in WindowsApp/src/update.rs")

    # Sign what people download, not a local copy that may differ
    folder = ROOT / "build/updates"
    folder.mkdir(parents=True, exist_ok=True)
    dmg = folder / f"Deck-{version}.dmg"
    dmg.write_bytes(fetch(f"{DOWNLOADS}/v{version}/{dmg.name}"))
    exe = fetch(f"{DOWNLOADS}/v{version}/Deck-{version}-windows-x64.exe")
    run("xcrun", "stapler", "validate", dmg)
    with tempfile.TemporaryDirectory() as mount:
        run("hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-mountpoint", mount, dmg)
        try:
            info = f"{mount}/Deck.app/Contents/Info.plist"
            for name, expected in (("CFBundleVersion", version), ("SUPublicEDKey", key)):
                found = run("/usr/libexec/PlistBuddy", "-c", f"Print {name}", info)
                if found != expected:
                    sys.exit(f"❌ {name} in the DMG is {found}, not {expected}")
        finally:
            run("hdiutil", "detach", "-quiet", mount)
    if version.encode("utf-16-le") not in exe:
        sys.exit(f"❌ Deck.exe doesn't say it is {version}")

    files = {
        "appcast.xml": appcast(version, f"{DOWNLOADS}/v{version}/{dmg.name}", dmg, sign(tools, dmg), release_notes(version)),
        "Deck-windows-update.txt": windows_manifest(tools, version, exe),
    }
    for name, text in files.items():
        (folder / name).write_text(text, encoding="utf-8")
    if not arguments.upload:
        print(f"✅ Signed for {version}: {folder}. Add --upload to publish.")
        return

    run("gh", "release", "upload", f"v{version}", *(folder / name for name in files), "--clobber", "-R", "douinc/deck")
    for name, text in files.items():
        if fetch(f"{DOWNLOADS}/v{version}/{name}") != text.encode():
            sys.exit(f"❌ {name} on GitHub isn't the one just uploaded")
    print(f"✅ Installed copies of Deck will now update to {version}")


if __name__ == "__main__":
    main()
