#!/bin/bash
# Screenshot every Crumbs screen in the private simulator with sample data.
# Usage: bash tools/shots.sh <outdir> [light|dark|both]
set -u
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
APP_DIR="$(cd "$(dirname "$0")/../app" && pwd)"
OUT="${1:?outdir}"; MODE="${2:-both}"
mkdir -p "$OUT"
SIM="${SIM:-$(cat "$APP_DIR/build/sim-id")}"
APP="$APP_DIR/build/sim/Build/Products/Debug-iphonesimulator/Crumbs.app"
source "$(dirname "$0")/config.sh"
BID=$(crumbs_config CRUMBS_BUNDLE_ID)

xcrun simctl boot "$SIM" 2>/dev/null
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$SIM" "$APP"
xcrun simctl privacy "$SIM" grant location "$BID" 2>/dev/null
xcrun simctl location "$SIM" set 40.7195,-73.9890   # Lower East Side

shot() { # name, wait, args...
  local name=$1 wait=$2; shift 2
  xcrun simctl terminate "$SIM" "$BID" 2>/dev/null
  xcrun simctl launch "$SIM" "$BID" -CrumbsFixtures "$@" >/dev/null
  sleep "$wait"
  xcrun simctl io "$SIM" screenshot --type=png "$OUT/$name.png" >/dev/null 2>&1
  echo "$OUT/$name.png"
}

run() {
  local look=$1
  xcrun simctl ui "$SIM" appearance "$look"
  shot "$look-1-map" 6
  shot "$look-2-detail" 6 -CrumbsOpen Gotham
  shot "$look-3-journal" 5 -CrumbsTab journal
  shot "$look-4-want" 5 -CrumbsTab want
  shot "$look-5-log" 5 -CrumbsEdit Attaboy
  shot "$look-6-wantdetail" 6 -CrumbsOpen Lucali
  shot "$look-7-add" 4 -CrumbsAdd
  shot "$look-8-notes" 4 -CrumbsTab notes
  shot "$look-9-logwant" 5 -CrumbsEdit Lucali
}

case "$MODE" in
  light) run light ;;
  dark) run dark ;;
  extras|r5) ;;
  *) run light; run dark ;;
esac
# extra screens: bash tools/shots.sh <outdir> extras
if [ "$MODE" = "extras" ]; then
  xcrun simctl ui "$SIM" appearance light
  shot "x-settings" 4 -CrumbsSettings
  shot "x-toast" 3 -CrumbsToast
  shot "x-import" 3 -CrumbsImport
  xcrun simctl ui "$SIM" appearance dark
  shot "x-detail-dark" 6 -CrumbsOpen Lucali
fi
# round-5 screens: bash tools/shots.sh <outdir> r5
if [ "$MODE" = "r5" ]; then
  for look in light dark; do
    xcrun simctl ui "$SIM" appearance $look
    shot "$look-surprise" 6 -CrumbsSurprise
    shot "$look-card" 8 -CrumbsOpen Attaboy -CrumbsShareCard
    shot "$look-cardwant" 8 -CrumbsOpen Lucali -CrumbsShareCard
    shot "$look-whatsnew" 4 -CrumbsWhatsNew
    shot "$look-wantlist" 5 -CrumbsTab want
  done
fi
