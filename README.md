# Crumbs

A bare map of your city that only shows the places you've been and the places you want to try.

Log a spot in a few seconds: Been or Want to go, half-star rating, a price tap, a note. The map fills up as you explore. No account, no feed, no followers. Your list stays on your phone (and your own iCloud, if you turn on backup).

It's a native iPhone app (SwiftUI, no third-party libraries). It ships set up for New York City, and you can point it at any city.

<p>
<img src="docs/screenshots/1-map.png" width="200" alt="Map with pins">
<img src="docs/screenshots/2-detail.png" width="200" alt="A spot's detail sheet">
<img src="docs/screenshots/3-journal.png" width="200" alt="Journal tab">
<img src="docs/screenshots/4-log.png" width="200" alt="Logging a visit">
</p>
<p>
<img src="docs/screenshots/5-wantlist.png" width="200" alt="Want to go list">
<img src="docs/screenshots/6-surprise.png" width="200" alt="Surprise me">
<img src="docs/screenshots/7-card.png" width="200" alt="Share card">
<img src="docs/screenshots/8-nearby.png" width="200" alt="Spots around you when adding">
</p>

*Screenshots use the built-in sample data, not anyone's real list.*

Build guide for beginners (no Xcode experience needed): **https://aiwaterside.com/crumbs/**

## What it does

- **Map.** A quiet Apple map with only your pins. Been pins glow brighter the higher you rated them. Optional subway lines. Filter by Been / Want, price, category or favorites.
- **Categories.** Restaurant, cocktail bar, dive bar, nightclub, coffee, dessert (bakeries, sweets, ice cream), museum, clothing, or just a place. Each has its own icon.
- **Log.** Half stars, a note, three price dots (cheap, medium, pricey), favorite. The date fills itself in.
- **Journal.** A dated diary of everywhere you've been.
- **Want to go.** Your list, nearest first, with filters (cheap, favorites).
- **Add a spot** with the + button, by sharing a place from Google Maps or Apple Maps, or by pasting a link.
- **"You might be at."** Tap + and the spots right around you show up first, from Apple Maps (no Google key needed). One tap to log where you're standing.
- **TikTok and Instagram import.** Share a food video to Crumbs. It reads the caption and any tagged place, finds the spots in your city and lets you save them in one tap.
- **Bulk import.** Screenshots of your saved places (read on the phone) or a Google Takeout file.
- **Surprise me.** Picks one or two spots from your Want list near where you are.
- **Share card.** A clean image of your rating to send to friends.
- **Notes tab.** Jot bugs and ideas; they sync to a folder on your Mac (see `tools/notes.sh`).
- **iCloud backup** to a folder you pick, with daily copies. The map warns you if you're not backed up or backups stop working, and an empty list can never overwrite a backup.
- **What's new and version history.** After each build you ship, the app shows what changed (and which of your notes it fixed). Settings › Version history keeps every build's list.
- **Google ratings and photos** (optional, needs your own key).

## Requirements

- A Mac with **Xcode 26 or later** (free from the Mac App Store)
- An iPhone on **iOS 26 or later**, and a cable the first time
- An **Apple ID**. A free one works. A paid Apple Developer account ($99/year) is only needed for TestFlight or the App Store.
- [Homebrew](https://brew.sh) and **XcodeGen**: `brew install xcodegen`

**Free Apple ID vs paid developer account**

| | Free Apple ID | Paid ($99/year) |
|---|---|---|
| Run it on your own iPhone | Yes | Yes |
| How long an install lasts | **7 days**, then rebuild from Xcode | About a year |
| Share sheet (Google Maps, TikTok import) | Yes (App Groups are allowed) | Yes |
| Apps you can install this way | 3 per device | 100 devices |
| Send it to friends (TestFlight) | No | Yes |

Your data is kept when you reinstall over an expired build. Just plug in and press Run again.

## Quick start

With Xcode installed, open Terminal and run:

```bash
git clone https://github.com/austinpeechatt/crumbs-app.git
cd crumbs-app
bash setup.sh
```

`setup.sh` checks your Mac, installs XcodeGen if needed (needs [Homebrew](https://brew.sh)), turns your name into a unique app ID, finds your Apple team if Xcode already knows it, offers the subway lines and a Google key (both optional), then opens the project in Xcode. Plug in your iPhone and press **Run**. It's safe to run again any time, for example after you pick your team in Xcode.

### Or do it by hand

1. **Set your ID.** Open `app/Config/Crumbs.xcconfig` and change `CRUMBS_BUNDLE_ID` to something only you use, like `com.yourname.crumbs`. If you know your Apple team ID, put it in `DEVELOPMENT_TEAM` (you can also pick the team in Xcode in step 4).
2. **Optional: subway lines.** `bash tools/get_subway.sh` downloads the MTA's free subway data and builds the map overlay. Skip it and the map just has no lines.
3. **Make the Xcode project.**
   ```bash
   cd app
   xcodegen generate
   open Crumbs.xcodeproj
   ```
4. **Sign it.** If you left `DEVELOPMENT_TEAM` empty: in Xcode, click the blue **Crumbs** project in the left sidebar, then for **both** the `Crumbs` and `CrumbsShare` targets open **Signing & Capabilities** and pick your team (a free account shows as "Your Name (Personal Team)").
   To make it stick (running `xcodegen generate` again resets it), copy the team ID into the config:
   ```bash
   grep -m1 "DEVELOPMENT_TEAM = " Crumbs.xcodeproj/project.pbxproj
   ```
5. **Run it.** Plug in your iPhone, choose it at the top of Xcode, press **Run** (▶).
   - First time only, on the iPhone: **Settings > Privacy & Security > Developer Mode** → on, then restart.
   - If it says the developer isn't trusted: **Settings > General > VPN & Device Management** → your Apple ID → **Trust**.

That's it. With no Google key, everything works except Google ratings and photos.

**Try it in the simulator with sample data:** pick any iPhone simulator, then in Xcode **Product > Scheme > Edit Scheme > Run > Arguments**, add `-CrumbsFixtures`. (Sample data is only in Debug builds and never touches your real list.)

**Run the tests:**

```bash
cd app
xcodebuild test -project Crumbs.xcodeproj -scheme Crumbs \
  -destination "platform=iOS Simulator,name=<an iPhone from: xcrun simctl list devices available>"
```

## Make it yours

Everything personal lives in **one file**: `app/Config/Crumbs.xcconfig` (bundle ID, app group, team, the name under the icon). Change it, run `xcodegen generate`, build.

### Change the city

Edit **`app/Shared/City.swift`**. It holds everything city-specific:

- `name` / `shortName`: shown in onboarding and messages ("New York City" / "NYC")
- `center`, `region`, `startRegion`: where the map opens and the area searches and imports look in
- `reachLatitude` / `reachLongitude`: how far from the center a spot still counts as "in the city"
- `emptyMapFocus`: the neighborhood the header maps show before you've saved anything
- `cityNames`, `neighbourhoods`: words that are places but not spots (a TikTok tagged "West Village" is a hint, not a restaurant). Swap in your city's boroughs and neighborhoods.
- `nameNoiseWords`, `handleNoiseWords`, `handleSuffixes`: bits people add to names and Instagram handles ("joespizza**nyc**")
- `hasTransitLines`: turn the subway layer on or off

Not covered by `City.swift`, and worth a look after a move:

- **Sample data** (`app/Crumbs/Fixtures.swift`) and the screenshot script (`tools/shots.sh`, simulator location) are NYC spots. Debug only; harmless.
- **The app icon** has NYC subway colors in it (see below).
- **Tests** check NYC behavior (Joe's Pizza on Carmine St and friends). If you change the city, some reel-import and city tests will fail until you update their examples. That's expected.

### Transit lines

The subway overlay is drawn from `app/Crumbs/Resources/subway.json`, which is **not in this repo**. `tools/get_subway.sh` builds it from the MTA's own download; see Credits for why.

- **Turn it off:** set `hasTransitLines = false` in `City.swift`, or just don't run the script. The Settings toggle hides itself.
- **Another city:** most transit agencies publish GTFS data. Download your city's GTFS zip, unzip it, and run `python3 -I tools/build_subway.py <unzipped folder> app/Crumbs/Resources/subway.json`. It needs `routes.txt`, `trips.txt`, `shapes.txt` and `stops.txt`, and uses each route's `route_color`. Check your agency's data terms before you share the result.

### Change the icon

Replace `app/Crumbs/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` with your own 1024×1024 PNG (no transparency). The original is drawn in `brand/icon-final.html` if you want to edit it: open it in a browser and screenshot the square.

### Change the colors

`app/Shared/Theme.swift` has the whole palette (tomato, midnight, cream, price dots, pin colors). The accent color used by system controls is `app/Crumbs/Assets.xcassets/AccentColor.colorset`.

### Change the build (What's New)

After an update, Crumbs shows a short "What's new" screen. Raise `CURRENT_PROJECT_VERSION` in `app/project.yml` and add that build's lines to `WhatsNew.notes` in `app/Crumbs/Screens/WhatsNew.swift`.

## Google key (optional): ratings and photos

Without a key you lose: Google star ratings and review counts, Google's price level hint, and place photos (you get a map snapshot instead). Everything else works.

With a key, Crumbs makes **one Google lookup per saved place** (plus one photo), caches it, and never asks again for that spot. Most people stay inside Google's free monthly allowance.

1. In [Google Cloud Console](https://console.cloud.google.com), create a project and enable **Places API (New)**. Google asks for a billing account even for free use.
2. **APIs & Services > Credentials > Create credentials > API key.**
3. **Restrict the key** (important, this is what stops someone else using it):
   - Application restrictions: **iOS apps**, add your `CRUMBS_BUNDLE_ID` exactly.
   - API restrictions: **Restrict key** → only **Places API (New)**.
4. **Cap the spend.** **APIs & Services > Places API (New) > Quotas**: set **SearchTextRequest per day** and **GetPhotoMediaRequest per day** to something small, like 150. Optionally add a budget alert under Billing (alerts email you; they don't stop charges, the quotas do).
5. Copy `app/Config/Secrets.example.xcconfig` to `app/Config/Secrets.xcconfig` and paste the key after `GOOGLE_PLACES_API_KEY =`. That file is git-ignored. **Never commit it, and never paste the key into a chat or an issue.**
6. Run `xcodegen generate` and build. Settings shows "Google ratings: On".

Note: a key inside any app can be pulled out of the app by someone determined. The restriction and daily quotas are what keep that harmless. That's fine for an app on your own phone.

## Known limits

- **Instagram import is fragile.** Crumbs reads the public page the way a link preview does. Instagram changes that often and sometimes shows nothing; then you type the name instead. TikTok is more reliable.
- **Reel import reads captions, not the video.** If the spots are only said out loud or shown on screen, it won't find them.
- The on-device AI fallback for messy captions needs an iPhone with Apple Intelligence. Without it, Crumbs uses its own text rules.
- Searches use Apple Maps, limited to your city's area.
- One entry per place. No repeat-visit history (on purpose).
- iPhone only, portrait only.

## Privacy

No account, no server, no analytics. Your list is a file on your phone. To find places, Crumbs sends **place names** (never your list) to Apple Maps, and to Google if you added a key. Reel import fetches the public post page from TikTok or Instagram. Backup goes to an iCloud Drive folder you choose. Screenshots for bulk import are read on the phone and never uploaded.

## Open it in Claude Code

This repo has a `CLAUDE.md` with the project map and the rules. Open the folder in [Claude Code](https://claude.com/claude-code) and say something like:

> Make this mine. My name is Sam, I live in Chicago, and I want a green theme.

It knows where the bundle ID, city, colors and icon live, and how to build and test.

## Project layout

```
app/
  Config/Crumbs.xcconfig   your bundle ID, app group, team, display name
  Config/Secrets.xcconfig  your Google key (git-ignored; copy the .example)
  project.yml              XcodeGen project (the .xcodeproj is generated, not committed)
  Crumbs/                  the app: Screens/, Store/ (data, backup, notes), Services/, Design/
  CrumbsShare/             the share-sheet extension (Google Maps, Apple Maps, TikTok, Instagram)
  Shared/                  code both use: City.swift, models, lookups, reel import, theme
  CrumbsTests/             unit tests (plus opt-in live tests)
setup.sh                   one-command setup: your ID, team, extras, opens Xcode
tools/
  get_subway.sh            builds the subway overlay from MTA data
  build_subway.py          GTFS → subway.json
  notes.sh                 read the app's Notes tab from your Mac's iCloud Drive
  shots.sh / contact.py    simulator screenshots with sample data
  testflight.sh            archive + upload (paid account only)
brand/                     the app icon source
```

## Credits and license

Code: [MIT](LICENSE).

- **Subway data:** the overlay is built from MTA static GTFS data that you download from the MTA yourself (`tools/get_subway.sh`). The data is not included in this repo and isn't covered by the MIT license. It's used under the [MTA's developer terms](https://www.mta.info/developers/terms-and-conditions): it's provided as is, Crumbs isn't endorsed by or affiliated with the MTA, and no MTA logos or route symbols are used.
- **Maps and search:** Apple MapKit. **Ratings and photos:** Google Places API (New), with your own key.
- Not affiliated with Google, Apple, TikTok, Instagram, Beli, Letterboxd or Corner.
