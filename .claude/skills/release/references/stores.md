# Stores and YouTube

Work in the user's Chrome. They sign in; you never enter a password or code. Open a new tab for each site. Read each page before you act: the layouts change, and the page is right when it disagrees with this file.

Before you submit anything, show the user the version, build, countries, release option and texts, and wait for a yes.

## Before you start

- The version is tagged and the GitHub release has the Mac DMG and the Windows EXE.
- `just release-check --strict` passes.
- What's New is written from `CHANGELOG.md`: phone and watch features only, at most 500 characters, so that it fits Google Play. Show it to the user.

## App Store Connect

App: <https://appstoreconnect.apple.com/apps/6758130180>. Texts: `marketing/store-listings/`. Images: `marketing/remote-keyboard/app-store/`.

1. `just release-apple` (or `just release-ios` on a Mac with the certificates) uploads the build. Processing takes a while; it appears under TestFlight first. A rejected upload is explained by email to the account holder.
2. Create the version with the **+** beside iOS App. The form starts with the last version's texts, so replace all of What's New.
3. Description, subtitle and keywords can only change together with a new version. Promotional text can change at any time.
4. Upload the eight PNGs to the 6.9" iPhone set, and `preview.mp4`. Check their order.
5. Choose the build. `ITSAppUsesNonExemptEncryption` in `project.yml` answers the encryption question. If Apple still asks, or if Deck now has encryption of its own, the user answers.
6. Note the release option (automatic or manual) and tell the user which one is set.
7. **Add for Review**, then **Submit**. Confirm that the status says "Waiting for Review".

Localized listings: add the language first. Without its own screenshots it shows the English ones.

## Google Play

Console: <https://play.google.com/console>, app `com.dou.deck`. Images: `marketing/remote-keyboard/google-play/`.

1. Take the bundle from the tag's run, not from an earlier build:

   ```bash
   gh run list -R douinc/deck --workflow android-app.yml --branch v<version>
   gh run download <run id> -R douinc/deck -n Deck-android-aab -D <temporary folder>
   ```

   The version code is that workflow's run number. It must be higher than the live one.
2. Production → Create new release. Upload the bundle, and add the release notes inside the language tags.
3. A warning about missing debug symbols doesn't block the release. Read any other warning and tell the user.
4. Check the countries and the rollout percentage with the user.
5. Descriptions and screenshots are under Grow users → Store presence → Main store listing. They can change without a release and are reviewed separately. Don't describe a feature before the version that has it is live.
6. On Publishing overview, send the changes for review. With managed publishing off they go live once approved; tell the user.

## YouTube

Film: `marketing/remote-keyboard/Deck-YouTube.mp4`. YouTube can't replace a published video's file, so an upload gets a new address.

1. Upload to the channel that holds the current video. Take the title and description from it and correct them for this version. Ask before making it public.
2. Replace the old video ID everywhere: `git grep -n <old id>`. Then run `python3 scripts/build-site.py`.
3. Play it on the local landing page. Leave the old video up unless the user asks: other sites may link to it.
