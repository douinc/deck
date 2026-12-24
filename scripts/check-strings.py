#!/usr/bin/env python3
"""Checks the Apple apps' .strings files: every language has every key, with
the same format specifiers, bold markers and line breaks as English.

Android lint, the Windows unit tests and scripts/build-site.py --check cover
the other three.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENTRY = re.compile(r'^("(?:[^"\\]|\\.)*"|\w+) = "((?:[^"\\]|\\.)*)";$')
FORMAT = re.compile(r"%(?:\d+\$)?(?:@|lld)|\*\*|\\n")


def load(path):
    table = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line or line.startswith("/*"):
            continue
        entry = ENTRY.match(line)
        if not entry:
            sys.exit(f"{path}:{number}: not a key = value line")
        if entry[1] in table:
            sys.exit(f"{path}:{number}: duplicate key {entry[1]}")
        table[entry[1]] = entry[2]
    return table


problems = 0
for english_path in sorted(ROOT.glob("*/Localization/en.lproj/*.strings")):
    english = load(english_path)
    for path in sorted(english_path.parent.parent.glob(f"*.lproj/{english_path.name}")):
        table = load(path)
        name = path.relative_to(ROOT)
        for key in english.keys() ^ table.keys():
            print(f"{name}: {'missing' if key in english else 'unknown'} {key}")
            problems += 1
        for key in english.keys() & table.keys():
            if sorted(FORMAT.findall(english[key])) != sorted(FORMAT.findall(table[key])):
                print(f"{name}: formats differ in {key}: {table[key]}")
                problems += 1
sys.exit(1 if problems else 0)
