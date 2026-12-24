#!/usr/bin/env python3
"""Builds the translated landing pages (/ko/, /ja/, …) from index.html.

index.html is the English source. localization/landing/<lang>.json maps each
English text on it to a translation. Run this after changing either:

    python3 scripts/build-site.py            # write the pages
    python3 scripts/build-site.py --check    # fail if a page is stale or a text is untranslated
    python3 scripts/build-site.py --list     # print the English texts as JSON

A text without a translation stays English, with a warning, so a release note
can ship before its translations do.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = "https://deck.dou.so/"
# Folder on the site: (html lang, og:locale). The names are in index.html.
LANGUAGES = {
    "ko": ("ko", "ko_KR"),
    "ja": ("ja", "ja_JP"),
    "zh": ("zh-Hans", "zh_CN"),
    "es": ("es", "es_ES"),
    "fr": ("fr", "fr_FR"),
    "de": ("de", "de_DE"),
    "pt": ("pt-BR", "pt_BR"),
}

INLINE = {"a", "br", "code", "span"}
UNTRANSLATED = {"Deck", "GitHub"}
# Never looked into: code, drawings, version numbers and the language names
OPAQUE = re.compile(r'<(script|style|svg|pre|select)\b.*?</\1>|<p class="ver">.*?</p>|<nav class="langs".*?</nav>', re.S)
ATTRIBUTE = re.compile(r'\b(?:alt|aria-label|data-copied|data-manual)="([^"]+)"')
META = re.compile(r'<meta (?:name="description"|property="og:(?:title|description)") content="([^"]+)">')
LETTER = re.compile(r"[^\W\d_]")


def tag_name(token):
    return re.match(r"</?\s*([a-zA-Z0-9]+)", token).group(1).lower()


def trim(html, start, end):
    """Drops white space and tags around a text, keeping tags inside it."""
    while True:
        text = html[start:end]
        start += len(text) - len(text.lstrip())
        end -= len(text) - len(text.rstrip())
        text = html[start:end]
        if m := re.match(r"</[^>]+>|<br>", text):
            start += m.end()
        elif (m := re.search(r"</([a-z]+)>$", text)) and f"<{m[1]}" not in text:
            end -= len(m[0])
        elif m := re.search(r"<[a-z][^>]*>$", text):
            end -= len(text) - m.start()
        elif (m := re.match(r"<([a-z]+)[^>]*>", text)) and text.find(f"</{m[1]}>") == len(text) - len(m[1]) - 3:
            start += m.end()
            end -= len(m[1]) + 3
        else:
            return start, end


def texts(html):
    """(start, end) of everything a reader sees or hears, in order."""
    found = [m.span(1) for m in ATTRIBUTE.finditer(html)] + [m.span(1) for m in META.finditer(html)]
    blanked = OPAQUE.sub(lambda m: "<hr>" + " " * (len(m[0]) - 4), html)
    # Comments and the doctype are not text either
    blanked = re.sub(r"<!.*?>", lambda m: "<hr>" + " " * (len(m[0]) - 4), blanked, flags=re.S)
    run = None

    def close():
        nonlocal run
        if run:
            start, end = trim(blanked, *run)
            if LETTER.search(re.sub(r"<[^>]+>", "", blanked[start:end])):
                found.append((start, end))
        run = None

    for m in re.finditer(r"<[^>]+>|[^<]+", blanked):
        token = m[0]
        boundary = tag_name(token) not in INLINE if token[0] == "<" else not token.strip() and "\n" in token
        if boundary:
            close()
        else:
            run = (run[0] if run else m.start(), m.end())
    close()
    return [span for span in sorted(found) if html[slice(*span)] not in UNTRANSLATED]


def build(source, folder, translations):
    lang, locale = LANGUAGES[folder]
    missing, out, at = [], [], 0
    for start, end in texts(source):
        text = source[start:end]
        if text not in translations:
            missing.append(text)
        out += [source[at:start], translations.get(text, text)]
        at = end
    page = "".join(out) + source[at:]
    url = f"{SITE}{folder}/"
    for old, new in [
        ('<html lang="en">', f'<html lang="{lang}">'),
        (f'<link rel="canonical" href="{SITE}">', f'<link rel="canonical" href="{url}">'),
        (f'<meta property="og:url" content="{SITE}">', f'<meta property="og:url" content="{url}">'),
        ('<meta property="og:locale" content="en_US">', f'<meta property="og:locale" content="{locale}">'),
        ('<a class="brand" href="/">', f'<a class="brand" href="/{folder}/">'),
        (f'<option value="/{folder}/"', f'<option selected value="/{folder}/"'),
        ('<option selected value="/"', '<option value="/"'),
        ('<a aria-current="page" href="/"', '<a href="/"'),
        (f'<a href="/{folder}/"', f'<a aria-current="page" href="/{folder}/"'),
    ]:
        assert page.count(old) == 1, f"expected once in index.html: {old}"
        page = page.replace(old, new)
    # The page is one folder down
    page = re.sub(r'((?:href|src)="|url\(")(?=public/|[A-Z_]+\.html)', r"\1/", page)
    note = "<!-- Built from index.html by scripts/build-site.py. Do not edit. -->\n"
    return page.replace("<html", note + "<html", 1), missing


def main():
    source = (ROOT / "index.html").read_text(encoding="utf-8")
    if "--list" in sys.argv:
        unique = dict.fromkeys(source[a:b] for a, b in texts(source))
        print(json.dumps(list(unique), ensure_ascii=False, indent=2))
        return
    check, problems = "--check" in sys.argv, 0
    for folder in LANGUAGES:
        table = ROOT / "localization" / "landing" / f"{folder}.json"
        page, missing = build(source, folder, json.loads(table.read_text(encoding="utf-8")))
        for text in missing:
            print(f"{folder}: not translated: {text}", file=sys.stderr)
        target = ROOT / folder / "index.html"
        if check:
            stale = not target.exists() or target.read_text(encoding="utf-8") != page
            if stale:
                print(f"{folder}: page is out of date, run scripts/build-site.py", file=sys.stderr)
            problems += stale + len(missing)
        else:
            target.parent.mkdir(exist_ok=True)
            target.write_text(page, encoding="utf-8")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
