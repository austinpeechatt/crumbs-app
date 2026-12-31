#!/bin/bash
# Optional: draws the NYC subway lines on your map.
#
# Downloads the MTA's free static subway data (GTFS) straight from the MTA and turns it
# into app/Crumbs/Resources/subway.json. That file is not in this repo: the MTA's data
# terms ask developers to get it from the MTA themselves. By running this you accept them:
# https://www.mta.info/developers/terms-and-conditions
#
#   bash tools/get_subway.sh
#
# Then run `xcodegen generate` in app/ and build again. To remove the lines, delete
# subway.json (or set City.hasTransitLines = false in app/Shared/City.swift).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
URL="https://rrgtfsfeeds.s3.amazonaws.com/gtfs_subway.zip"   # MTA's official link (web.mta.info redirects here)
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading MTA subway data…"
curl -fsSL "$URL" -o "$TMP/gtfs.zip"
mkdir -p "$TMP/gtfs"
unzip -q "$TMP/gtfs.zip" routes.txt trips.txt shapes.txt stops.txt -d "$TMP/gtfs"
mkdir -p "$ROOT/app/Crumbs/Resources"
python3 -I "$ROOT/tools/build_subway.py" "$TMP/gtfs" "$ROOT/app/Crumbs/Resources/subway.json"
echo "Done: app/Crumbs/Resources/subway.json. Now: cd app && xcodegen generate"
