# Releasing

A release changes more than the apps: the website, store pages, screenshots and videos show the app too. This page is the order to do it in. [[Building]] has the details of each build.

In Claude Code, `/release` in this repository runs these steps, including the ones that need judgement, and asks before anything is published. The skill is `.claude/skills/release/`.

## 1. Set the version

- `project.yml` (every target), then `just generate`
- `versionName` in `AndroidApp/app/build.gradle.kts`
- `version` in `WindowsApp/Cargo.toml`, then `cargo check` to update the lockfile
- The versions in `CLAUDE.md`

## 2. Update the texts

Go through the new entries in `CHANGELOG.md`. For each one, ask where else the app is described:

| Text | Where |
|---|---|
| Release notes | `CHANGELOG.md`: rename `Unreleased` to `v{version}` |
| What's new and feature sections | `index.html`, then `localization/landing/*.json` and `python3 scripts/build-site.py` |
| Store descriptions, 8 languages | `marketing/store-listings/*.md` |
| Captions in the panels and films | `scenes.js`, `motion.js` and `youtube.js` in `marketing/remote-keyboard/` |
| Guides | `README.md`, `wiki/User-Guide.md` |

No script can tell whether a sentence is still true. Look for limits that no longer apply, such as "on Mac" for something that now works on Windows too.

## 3. Update the images and videos

```bash
just assets
```

It takes a few minutes and runs three steps, which you can also run alone:

| Command | What it does |
|---|---|
| `just capture` | Builds the iPhone app and photographs ten states in its own simulator, "Deck Captures". Updates the phone screens on the website. |
| `just panels` | Renders the App Store and Google Play screenshots, the preview videos and the website's share image. |
| `just film` | Renders the YouTube film and its poster. |

Then look at the results. Check that:

- the thumb lands on the right button (the app exports the positions to `captures/layout.json`)
- the highlighted keys in the shortcut scene line up. Their places are in `demo.css`; adjust them if the key bar changed.
- a new feature worth showing has a scene. Add its state to `STATES` in `marketing/capture.py`, and stage it with a `-preview…` launch argument in `ArcRemoteView.swift`.

Not covered by `just assets`:

- **Apple Watch:** `just capture-watch` photographs the watch app into `marketing/appstore/captures/watch.png`. If it looks different from before, put the new screen into the product photos (`watch-product.png` in `marketing/remote-keyboard/captures/`, `watch-product.webp` in `public/web/`). Then run `just accept-asset watch`.
- **Android:** the Google Play panels show the iPhone screens in an Android frame. Check that the two apps still look alike.

## 4. Check

```bash
just release-check --strict
```

It fails if versions disagree, a landing page text is untranslated, a store text is too long, `CHANGELOG.md` still has an Unreleased section, or an image is older than the app code it shows. CI runs the same check on every pull request, where old images are only a warning.

A change to the code doesn't always change the picture. If you looked and an image still matches, record that with `just accept-asset captures` (or `panels`, `film`, `watch`).

Also run the tests: `just test-android`, `just test-windows`, `just test-usb` and `python3 scripts/check-strings.py`.

## 5. Publish

The website goes live when `main` changes, and describes the new version as the latest. Merge just before you release.

1. Merge to `main`.
2. Tag that commit on `main` as `v{version}` and push the tag. It also builds the Windows app, which creates the GitHub release and attaches `Deck.exe`.
3. `just release-apple` builds the tag on DOU's Mac: it uploads the iPhone and Watch apps to App Store Connect and downloads the notarized DMG into `build/`. Without access to that Mac, use `just release-mac` and `just release-ios`. Then add the DMG and the notes to the GitHub release (`gh release upload`, `gh release edit`), or create the release if the Windows build hasn't yet.
4. `just update-tap` updates Homebrew.
5. `just publish-updates` signs the DMG and `Deck.exe` in the release and offers them to every installed copy of Deck for Mac and Windows. Do this last, once both files are there. It needs the `douinc.deck` update key in your keychain ([[Building]]).
6. Download the Android bundle from the tag's workflow run.
7. In App Store Connect and Play Console, add the new build, What's New text (at most 500 characters for Google Play), screenshots, preview video and store texts. Submit for review.
8. Upload the film to YouTube if it changed. A new upload has a new address: update it in `index.html`, `README.md` and [[Building]].
