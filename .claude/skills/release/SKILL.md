---
name: release
description: Prepare or publish a Deck release, or bring everything that describes the app back in line with it - landing page, translations, store texts, screenshots, videos, watch and Android pictures, App Store Connect, Play Console, YouTube. Use for "release", "version up", "update the landing page / screenshots / promo assets / store listing", "submit to the stores", or after a change to what the app looks like or does.
---

# Deck release

`wiki/Releasing.md` is the checklist. Read it first; it has the files and commands. This skill covers what scripts can't do: judging the texts, looking at the images, and working in the stores.

Do only the part that was asked. "Update the screenshots" is sections 1 to 4, not a release.

## Ask first

Stop and get a clear yes in chat before each of these. A yes covers that one action, for that version.

- Merging to `main`: the website and wiki go live
- Pushing a `v*` tag or creating the GitHub release
- Uploading a build, screenshots or a video to a store or YouTube
- Submitting for review, and any declaration to Apple or Google (encryption, privacy, content rating)
- Changing a price, country, release option or licence text

The user signs in to every site and enters every code. Commit only when asked.

## 1. Find what changed

```bash
git describe --tags --abbrev=0                # last release
git log --oneline <tag>..HEAD
git diff <tag> --stat -- iPhoneApp WatchApp AndroidApp MacApp WindowsApp UsbReceiver Shared
just release-check
```

Read the diffs, not only the commit messages. List the changes a user can see or feel. Each needs an entry in `CHANGELOG.md`; add those that are missing. Skip refactors, tests and build changes.

## 2. Check every text against the code

For each change, search all the places in the checklist's text table for claims it makes false. Search by feature word and by limit, not only by feature name:

```bash
grep -rnE "on Mac|Mac only|iPhone only|up to [0-9]+|minutes|coming|soon|[0-9]+ languages" \
  index.html README.md wiki/User-Guide.md marketing/store-listings/en.md marketing/remote-keyboard/*.js
```

- Verify a claim in the code before you write it. Check each platform: the iPhone, Android, Mac, Windows and USB receivers differ.
- Leave old release notes alone. They were true for that version.
- Change the English text, then all seven translations. Use the feature names the app itself uses (`Shared/Localization/`). Run `python3 scripts/build-site.py`; never edit `ko/`, `ja/` and the others by hand.
- Write plainly: what the user can do, no superlatives.

A new feature that matters goes in the release notes, the store descriptions and the feature sections. Suggest a new scene for the panels when it is worth showing; don't add one unasked.

## 3. Rebuild and look at the images

Run `just assets`. Then open the files and look at each one. A run that exits 0 can still give a wrong picture.

Make one contact sheet per set in a temporary folder:

```bash
magick marketing/remote-keyboard/app-store/0*.png -resize x900 +append sheet-apple.png
magick marketing/remote-keyboard/google-play/0*.png -resize x900 +append sheet-play.png
ffmpeg -y -i marketing/remote-keyboard/Deck-YouTube.mp4 -vf "fps=1/2,scale=480:-1,tile=4x5" -frames:v 1 sheet-film.png
```

| Look for | Cause and fix |
|---|---|
| A trial banner, a system tip or alert, the wrong time or language | The staging in `marketing/capture.py` |
| The touch ring beside its button | The button's name in `contact()` in `motion.js`, or `captures/layout.json` |
| Mint highlights beside the ⌃ or A key | `.control-cap` and `.a-cap` in `demo.css` |
| A headline that wraps badly or covers the device | Shorten the caption in `scenes.js`, `motion.js` or `youtube.js` |
| A caption that no longer matches the screen | Section 2 |

Also view the landing page at desktop and phone width (`python3 -m http.server 8080`), in English and one translation, and `public/web/og.png`.

## 4. The pictures no script makes

**Apple Watch.** If `just release-check` reports the watch pictures:

1. Keep a copy of `marketing/appstore/captures/watch.png`, run `just capture-watch`, and compare the two. The clock always differs.
2. If only the clock differs, restore the old files: `git checkout -- marketing/appstore/captures/watch.png public/web/watch.webp`. Then run `just accept-asset watch`.
3. If the interface differs, put the new screen into `watch-product.png` with an ImageMagick perspective transform, matching the old screen's corners. Keep the watch itself and the glass reflections. Save `public/web/watch-product.webp` from it (720 × 720). Show the user before and after. Once they accept it, run `just accept-asset watch`, then `just panels` and `just film`.

`pixel-watch.png` advertises a Wear OS app that is not out. Ask whether "coming soon" still holds; don't assume it.

**Android.** The Google Play panels show the iPhone screen in an Android frame, so the two apps must look alike. Compare the changes since the last tag:

```bash
git diff <tag> -- iPhoneApp/ArcRemoteView.swift iPhoneApp/ArcArrangement.swift
git diff <tag> -- AndroidApp/app/src/main/java/com/dou/deck/ui/remote
```

Check the default main button, the buttons, their order, sizes, icons and colors in `ArcLayout.kt`, `ArcButtons.kt` and `ArcRemoteScreen.kt`. The remote only opens with a receiver connected, so an emulator can't show it. If the code leaves a doubt, ask the user for a screenshot from their phone. Report any difference: it would make the Play screenshots misleading.

## 5. Check

Run these at the same time, and read the output:

```bash
just release-check --strict
python3 scripts/check-strings.py
just test-android
just test-windows
just test-usb
```

Don't use `just accept-asset` to silence the check. It records that somebody looked.

## 6. Publish

Follow section 5 of the checklist, asking as above. For the stores and YouTube, read `references/stores.md`.

## Report

Say what changed, what is live, and what waits for the user. Name what you did not test, such as a real phone. Say that translations need a native reader if you wrote them.
