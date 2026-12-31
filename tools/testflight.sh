#!/bin/bash
# Archive Crumbs and upload it to App Store Connect (TestFlight).
#
#   bash tools/testflight.sh            # build number picked automatically
#   BUILD=42 bash tools/testflight.sh   # or choose one
#   DRY_RUN=1 bash tools/testflight.sh  # archive + export to a folder, no upload
#
# Needs: a PAID Apple Developer account signed in to Xcode (Xcode › Settings › Accounts),
# DEVELOPMENT_TEAM set in app/Config/Crumbs.xcconfig, the app record created in
# App Store Connect, and app/Config/Secrets.xcconfig with the key.
#
# Build numbers: every upload needs a NEW, higher build number. This script never edits
# project.yml; it passes the number on the command line (app + share extension get the same
# one) and remembers the last uploaded number in tools/.last-testflight-build (not committed).
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/app"
OUT="$APP/build/testflight"
LAST_FILE="$ROOT/tools/.last-testflight-build"
EXPORT_PLIST="$ROOT/tools/ExportOptions.plist"
source "$ROOT/tools/config.sh"
TEAM=$(crumbs_config DEVELOPMENT_TEAM)
if [ -z "$TEAM" ]; then
  echo "Set DEVELOPMENT_TEAM in app/Config/Crumbs.xcconfig first (your 10-character Apple team ID)." >&2
  exit 1
fi

# The Google key must be present (checked without ever printing it).
if ! grep -Eq '^[[:space:]]*GOOGLE_PLACES_API_KEY[[:space:]]*=[[:space:]]*[^[:space:]]+' "$APP/Config/Secrets.xcconfig" 2>/dev/null; then
  echo "Missing GOOGLE_PLACES_API_KEY in app/Config/Secrets.xcconfig. Google ratings would be off in this build." >&2
  exit 1
fi

# Pick a build number higher than anything uploaded before.
LAST=$(cat "$LAST_FILE" 2>/dev/null || echo 0)
BASE=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\{0,1\}\([0-9]*\)"\{0,1\}.*/\1/p' "$APP/project.yml" | head -1)
COUNT=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 0)
if [ -n "${BUILD:-}" ]; then
  NUM="$BUILD"
else
  NUM=$(( COUNT > BASE ? COUNT : BASE ))
fi
if [ "$NUM" -le "$LAST" ]; then NUM=$(( LAST + 1 )); fi
echo "Build number: $NUM (last uploaded: $LAST)"

cd "$APP"
xcodegen generate >/dev/null
rm -rf "$OUT"
mkdir -p "$OUT"

xcodebuild archive \
  -project Crumbs.xcodeproj -scheme Crumbs -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$OUT/Crumbs.xcarchive" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$NUM" | tail -5

# Fill in the team ID from the config (the committed plist has none).
cp "$EXPORT_PLIST" "$OUT/ExportOptions.plist"
/usr/libexec/PlistBuddy -c "Add :teamID string $TEAM" "$OUT/ExportOptions.plist"
EXPORT_PLIST="$OUT/ExportOptions.plist"

if [ -n "${DRY_RUN:-}" ]; then
  # Same options but saved to a folder instead of uploaded.
  sed 's#<string>upload</string>#<string>export</string>#' "$EXPORT_PLIST" > "$OUT/ExportOptions-dry.plist"
  EXPORT_PLIST="$OUT/ExportOptions-dry.plist"
fi

xcodebuild -exportArchive \
  -archivePath "$OUT/Crumbs.xcarchive" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates | tail -5

if [ -n "${DRY_RUN:-}" ]; then
  echo "Dry run done: $OUT/export (nothing uploaded)."
else
  echo "$NUM" > "$LAST_FILE"
  echo "Uploaded build $NUM. It shows in App Store Connect › TestFlight after processing (usually 5-30 min)."
fi
