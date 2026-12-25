#!/usr/bin/env python3
"""Checks that everything describing a release agrees with the app.

    python3 scripts/release-check.py                  # stale images and videos are warnings
    python3 scripts/release-check.py --strict         # before tagging: they are errors
    python3 scripts/release-check.py --accept watch   # a group was looked at and still matches

See wiki/Releasing.md.
"""

import re
import subprocess
import sys

sys.dont_write_bytecode = True
from assets import GROUPS, ROOT, stale, stamp  # noqa: E402

LANGUAGES = ["en", *sorted(p.stem for p in (ROOT / "localization/landing").glob("*.json"))]
# Store text: the most characters the store takes
LIMITS = {
    "App Store: subtitle": 30, "App Store: promotional text": 170, "App Store: keywords": 100,
    "App Store: description": 4000, "Google Play: short description": 80, "Google Play: full description": 4000,
}


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def versions():
    """Every place that names the current version: [(place, version)]."""
    found = []

    def collect(path, pattern, flags=re.M):
        matches = re.findall(pattern, read(path), flags)
        found.extend((path, match) for match in matches or ["missing"])

    collect("project.yml", r'^\s+(?:CFBundleShortVersionString|MARKETING_VERSION): "?([\d.]+)')
    for plist in ("MacApp", "iPhoneApp", "LiveActivityWidget"):
        collect(f"{plist}/Info.plist", r"<key>CFBundleShortVersionString</key>\s*<string>([^<]+)")
    collect("AndroidApp/app/build.gradle.kts", r'versionName = "([^"]+)"')
    collect("WindowsApp/Cargo.toml", r'\A\[package\].*?^version = "([^"]+)"', re.M | re.S)
    name = re.search(r'^name = "([^"]+)"', read("WindowsApp/Cargo.toml"), re.M)[1]
    collect("WindowsApp/Cargo.lock", rf'^name = "{re.escape(name)}"\nversion = "([^"]+)"')
    collect("CLAUDE.md", r"^- .*App \(`\w+` v([\d.]+)\)")
    found.append(("CHANGELOG.md", (re.findall(r"^## v(\S+)", read("CHANGELOG.md"), re.M) or ["missing"])[0]))
    found.append(("index.html (What's new)",
                  (re.findall(r'<p class="ver">.*?</span>([\d.]+)</p>', read("index.html")) or ["missing"])[0]))
    return found


def listing_problems():
    for language in LANGUAGES:
        path = f"marketing/store-listings/{language}.md"
        if not (ROOT / path).exists():
            yield f"{path} is missing"
            continue
        texts = dict(re.findall(r"^## (.+?)\n+```text\n(.*?)\n```", read(path), re.M | re.S))
        for name, limit in LIMITS.items():
            if not texts.get(name, "").strip():
                yield f"{path}: “{name}” is missing"
            elif len(texts[name]) > limit:
                yield f"{path}: “{name}” has {len(texts[name])} characters, the store takes {limit}"


def main():
    arguments = sys.argv[1:]
    if arguments[:1] == ["--accept"]:
        if len(arguments) != 2 or arguments[1] not in GROUPS:
            sys.exit(f"Choose one of: {', '.join(GROUPS)}")
        stamp(arguments[1])
        print(f"{GROUPS[arguments[1]][0]}: recorded as matching the app")
        return
    if arguments not in ([], ["--strict"]):
        sys.exit(__doc__)
    strict = bool(arguments)
    errors, warnings = [], []

    found = versions()
    current = found[0][1]
    errors += [f"{place} says {version}, project.yml says {current}" for place, version in found if version != current]
    errors += listing_problems()
    site = subprocess.run([sys.executable, "scripts/build-site.py", "--check"], cwd=ROOT, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if site.returncode:
        errors += ["The translated landing pages: " + line for line in site.stdout.strip().split("\n")]

    unfinished = [f"{what} may be out of date: {fix}" for what, fix, _ in (GROUPS[g] for g in stale())]
    if re.search(r"^## Unreleased", read("CHANGELOG.md"), re.M | re.I):
        unfinished.append("CHANGELOG.md still has an Unreleased section")
    (errors if strict else warnings).extend(unfinished)

    for text in warnings:
        print(f"⚠️  {text}")
    for text in errors:
        print(f"❌ {text}")
    if errors:
        sys.exit(1)
    print(f"✅ Deck {current}: versions and texts agree" + ("" if warnings else ", images and videos are current"))


if __name__ == "__main__":
    main()
