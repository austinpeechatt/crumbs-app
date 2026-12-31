# Crumbs: notes for Claude Code

Crumbs is a native iPhone app (SwiftUI, iOS 26, no third-party dependencies) for logging restaurants, bars and other spots on a bare map of one city. People clone it to make their own copy. Most requests will be "make this mine": a new bundle ID, city, colors, icon or name.

## Golden rules

- **Keep it bare.** Every feature should make logging a place faster. Don't add accounts, social features, feeds or servers unless the person explicitly asks.
- **Never print, log or commit a Google API key.** It lives only in `app/Config/Secrets.xcconfig` (git-ignored). If the person pastes a key into chat, tell them to restrict it and consider rotating it; write it to that file, never anywhere else.
- **Never commit** `app/Config/Secrets.xcconfig`, `app/build/`, the generated `Crumbs.xcodeproj`, or `app/Crumbs/Resources/subway.json` (MTA data; each person builds it with `tools/get_subway.sh`).
- The person may never have used Xcode. Explain steps they must click in plain words, one numbered list, with exact menu names.

## Where things live

- `app/Config/Crumbs.xcconfig`: **the one place** for bundle ID (`CRUMBS_BUNDLE_ID`), app group (`CRUMBS_APP_GROUP`), Apple team (`DEVELOPMENT_TEAM`) and Home Screen name (`CRUMBS_DISPLAY_NAME`). `project.yml`, both entitlements files, both Info.plists, `Shared/AppConfig.swift` and the scripts in `tools/` all read from it. Don't hardcode these anywhere else.
- `app/Shared/City.swift`: everything city-specific (map region, "is this in the city" check, neighborhood and borough words, handle suffixes, transit toggle). Change the city here. Also update `Fixtures.swift` sample spots, `tools/shots.sh` simulator location, and the NYC examples in tests if they fail.
- `app/Shared/Theme.swift`: colors. `AccentColor.colorset`: system tint.
- `app/Crumbs/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`: the icon (1024×1024, no alpha). Source drawing: `brand/icon-final.html`.
- `app/Crumbs/Screens/`: one file per screen. `Store/`: data (`PlaceStore`), iCloud backup, Notes. `Services/`: Google Places, location, search, nearby spots (`Nearby.swift`, Apple Maps, no key), subway loader.
- `app/CrumbsShare/`: share extension (Google/Apple Maps links, TikTok/Instagram reels). It never writes `places.json`; it drops files in the App Group `inbox/` and the app picks them up.
- `app/Shared/ReelImport.swift`: reel caption parsing and matching. `ImportParser.swift`: screenshot/Takeout import.
- `app/Crumbs/Screens/WhatsNew.swift`: per-build "What's new" lines. Bump `CURRENT_PROJECT_VERSION` in `project.yml` and add lines when shipping a build.

## First-time setup

`bash setup.sh` does the "make this mine" basics: asks a name and writes `CRUMBS_BUNDLE_ID`, finds the Apple team from the keychain or a team picked in Xcode and writes `DEVELOPMENT_TEAM`, optionally runs `tools/get_subway.sh` and saves a Google key to `Secrets.xcconfig` (hidden input), then runs XcodeGen and opens Xcode. Flags: `--id`, `--team`, `--subway/--no-subway`, `--no-key`, `--no-open`, `--yes`. Prefer running it over hand-editing when a person is setting up for the first time.

## Build and test

```bash
brew install xcodegen          # once
cd app && xcodegen generate    # after ANY change to project.yml or Crumbs.xcconfig, and after adding/removing files
xcodebuild test -project Crumbs.xcodeproj -scheme Crumbs -destination "platform=iOS Simulator,name=<iPhone from xcrun simctl list devices available>"
```

- The app must build and run with **no Google key** (it shows "No key yet" and skips Google). Keep it that way.
- Simulator builds need no team. Device builds need `DEVELOPMENT_TEAM` (or a team picked in Xcode, which `xcodegen generate` resets).
- Sample data: launch argument `-CrumbsFixtures` (Debug only). Screenshots: `SIM=<udid> bash tools/shots.sh <outdir> light`.
- Live network tests (real TikToks) are skipped unless `TEST_RUNNER_CRUMBS_LIVE=1`.
- Look at the result: take a simulator screenshot after UI changes instead of assuming it looks right.

## Data safety

`places.json` in the App Group is the user's whole list. Saves are atomic; unreadable data puts the store in read-only mode and shows a Recovery screen. Restores keep a local copy first. Don't weaken any of that, and never write a migration that drops fields it doesn't understand. Category raw values in `Models.swift` are saved in people's files: never rename one or reuse an old one ("bar" and "bakery" are legacy names that load as cocktail bar and dessert).
