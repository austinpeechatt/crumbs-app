#!/bin/bash
# Crumbs setup: makes the app yours and opens it in Xcode, ready to press Run.
#
#   bash setup.sh
#
# It checks your Mac, installs XcodeGen if needed, asks your name to build a unique app ID,
# finds your Apple team if Xcode already knows it, optionally adds the NYC subway lines and a
# Google key, then generates the Xcode project and opens it. Safe to run again any time.
#
# Options (all optional, for skipping the questions):
#   --id com.yourname.crumbs   use this app ID
#   --team ABCDE12345          use this Apple team ID
#   --subway | --no-subway     add the NYC subway lines, or don't
#   --no-key                   don't ask for a Google key
#   --no-open                  don't open Xcode at the end
#   --yes                      accept the defaults for every question
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
CONFIG="$ROOT/app/Config/Crumbs.xcconfig"
SECRETS="$ROOT/app/Config/Secrets.xcconfig"
PBX="$ROOT/app/Crumbs.xcodeproj/project.pbxproj"

ID=""; TEAM=""; SUBWAY=""; ASK_KEY=1; OPEN=1; YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --id) ID="${2:-}"; shift ;;
    --team) TEAM="${2:-}"; shift ;;
    --subway) SUBWAY=yes ;;
    --no-subway) SUBWAY=no ;;
    --no-key) ASK_KEY=0 ;;
    --no-open) OPEN=0 ;;
    --yes|-y) YES=1 ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 1 ;;
  esac
  shift
done

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
fail() { printf '\n  \033[31m✗\033[0m %s\n\n' "$*"; exit 1; }
ask()  { # question default -> answer (default when --yes or no terminal)
  local q="$1" def="${2:-}" a=""
  if [ "$YES" = 1 ] || [ ! -t 0 ]; then echo "$def"; return; fi
  read -r -p "  $q " a </dev/tty || true
  echo "${a:-$def}"
}
config_get() { sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p" "$CONFIG" | tail -1; }
config_set() { # key value: rewrite the "KEY = ..." line in Crumbs.xcconfig
  local tmp; tmp="$(mktemp)"
  awk -v k="$1" -v v="$2" '
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" { print k " = " v; done = 1; next }
    { print }
    END { if (!done) print k " = " v }' "$CONFIG" > "$tmp" && mv "$tmp" "$CONFIG"
}

echo
bold "Crumbs setup"
echo

# ---------------------------------------------------------------- 1. Your Mac
bold "1. Checking your Mac"
[ "$(uname)" = "Darwin" ] || fail "This needs a Mac. iPhone apps can only be built on macOS."

XCODE_DIR="$(xcode-select -p 2>/dev/null || true)"
if ! echo "$XCODE_DIR" | grep -q "\.app/Contents/Developer"; then
  if [ -d /Applications/Xcode.app ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    warn "Using /Applications/Xcode.app (your Mac points at the command line tools)."
    warn "To fix that for good, run: sudo xcode-select -s /Applications/Xcode.app"
  else
    fail "Xcode isn't installed. Get it free from the Mac App Store, open it once, then run this again."
  fi
fi
XV="$(xcodebuild -version 2>/dev/null | head -1 || true)"
[ -n "$XV" ] || fail "Xcode is installed but hasn't finished setting up. Open Xcode once, accept the license, then run this again."
XMAJOR="$(echo "$XV" | sed -n 's/^Xcode \([0-9]*\).*/\1/p')"
if [ -n "$XMAJOR" ] && [ "$XMAJOR" -lt 26 ]; then
  fail "$XV is too old. Crumbs needs Xcode 26 or newer (update it in the Mac App Store)."
fi
ok "$XV"

if ! command -v brew >/dev/null 2>&1; then
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && eval "$("$b" shellenv)" && break; done
fi
if ! command -v xcodegen >/dev/null 2>&1; then
  if ! command -v brew >/dev/null 2>&1; then
    echo
    warn "Homebrew isn't installed. It's the standard way to add small developer tools to a Mac."
    warn "Install it by pasting the one line from https://brew.sh into Terminal, then run this again."
    exit 1
  fi
  echo "  Installing XcodeGen (one time)…"
  brew install xcodegen >/dev/null || fail "Couldn't install XcodeGen. Try: brew install xcodegen"
fi
ok "XcodeGen $(xcodegen --version 2>/dev/null | sed 's/[^0-9.]//g')"
echo

# ---------------------------------------------------------------- 2. Your app ID
bold "2. Your app ID"
CURRENT_ID="$(config_get CRUMBS_BUNDLE_ID)"
if [ -z "$ID" ]; then
  if [ -n "$CURRENT_ID" ] && [ "$CURRENT_ID" != "com.example.crumbs" ]; then
    ID="$(ask "App ID [$CURRENT_ID]:" "$CURRENT_ID")"
  else
    echo "  Every app needs an ID nobody else uses. Your name makes a good one."
    NAME="$(ask "Your first and last name:" "")"
    SLUG="$(echo "$NAME" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g')"
    [ -n "$SLUG" ] || SLUG="me$(date +%s | tail -c 6)"
    case "$SLUG" in [0-9]*) SLUG="x$SLUG" ;; esac
    ID="$(ask "App ID [com.$SLUG.crumbs]:" "com.$SLUG.crumbs")"
  fi
fi
echo "$ID" | grep -Eq '^[A-Za-z][A-Za-z0-9-]*(\.[A-Za-z][A-Za-z0-9-]*)+$' \
  || fail "\"$ID\" isn't a valid app ID. Use letters, numbers and dots, like com.samlee.crumbs."
[ "$ID" != "com.example.crumbs" ] || fail "Pick your own app ID; com.example.crumbs can't be signed."
config_set CRUMBS_BUNDLE_ID "$ID"
ok "App ID: $ID"
echo

# ---------------------------------------------------------------- 3. Your Apple team
bold "3. Your Apple team"
[ -n "$TEAM" ] || TEAM="$(config_get DEVELOPMENT_TEAM)"
if [ -z "$TEAM" ] && [ -f "$PBX" ]; then
  # A team you picked in Xcode earlier (running xcodegen again would forget it).
  TEAM="$(sed -n 's/.*DEVELOPMENT_TEAM = \([A-Z0-9]\{10\}\);.*/\1/p' "$PBX" | head -1)"
fi
if [ -z "$TEAM" ]; then
  # Teams Xcode already has a signing certificate for, read from your keychain.
  CERTS="$(mktemp -d)"
  security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | awk -v d="$CERTS" '/BEGIN CERT/{n++} n{print > (d "/c" n ".pem")}' || true
  TEAMS="$(for f in "$CERTS"/c*.pem; do
      [ -f "$f" ] || continue
      openssl x509 -in "$f" -noout -checkend 0 >/dev/null 2>&1 || continue   # skip expired
      openssl x509 -in "$f" -noout -subject 2>/dev/null
    done | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | sort -u)"
  rm -rf "$CERTS"
  COUNT="$(echo "$TEAMS" | grep -c . || true)"
  if [ "$COUNT" = 1 ]; then
    T="$(echo "$TEAMS" | head -1)"
    A="$(ask "Found your Apple team $T. Use it? [Y/n]" "y")"
    case "$A" in [nN]*) ;; *) TEAM="$T" ;; esac
  elif [ "$COUNT" -gt 1 ]; then
    echo "  Xcode knows several teams:"; echo "$TEAMS" | sed 's/^/    /'
    TEAM="$(ask "Which one? (Enter to choose in Xcode instead)" "")"
  fi
fi
if [ -n "$TEAM" ]; then
  echo "$TEAM" | grep -Eq '^[A-Z0-9]{10}$' || fail "\"$TEAM\" doesn't look like a team ID (10 letters and numbers)."
  config_set DEVELOPMENT_TEAM "$TEAM"
  ok "Team: $TEAM"
  NEED_TEAM=0
else
  warn "No team yet. You'll pick it in Xcode in a moment (steps below), then run this script"
  warn "again once so it remembers your choice."
  NEED_TEAM=1
fi
echo

# ---------------------------------------------------------------- 4. Extras
bold "4. Extras (optional)"
if [ -f "$ROOT/app/Crumbs/Resources/subway.json" ]; then
  ok "Subway lines already added."
else
  [ -n "$SUBWAY" ] || { A="$(ask "Add the NYC subway lines to the map? Downloads MTA data. [y/N]" "n")"; case "$A" in [yY]*) SUBWAY=yes ;; *) SUBWAY=no ;; esac; }
  if [ "$SUBWAY" = yes ]; then
    echo "  The MTA's data terms apply: https://www.mta.info/developers/terms-and-conditions"
    bash "$ROOT/tools/get_subway.sh" >/dev/null && ok "Subway lines added." || warn "Couldn't download the subway data. The app works without it."
  else
    ok "No subway lines (add them later with: bash tools/get_subway.sh)"
  fi
fi

if [ -f "$SECRETS" ] && grep -Eq '^[[:space:]]*GOOGLE_PLACES_API_KEY[[:space:]]*=[[:space:]]*[^[:space:]]+' "$SECRETS"; then
  ok "Google key already set (not shown)."
elif [ "$ASK_KEY" = 1 ] && [ "$YES" = 0 ] && [ -t 0 ]; then
  echo "  Google ratings and photos need your own Google key. Skip it and everything else still works."
  echo "  Before you paste one, restrict it and set a daily limit (README, \"Google key\")."
  KEY=""
  read -r -s -p "  Paste a Google key, or press Enter to skip: " KEY </dev/tty || true
  echo
  if [ -n "$KEY" ]; then
    echo "$KEY" | grep -Eq '^[A-Za-z0-9_-]{20,}$' || fail "That doesn't look like a Google API key."
    umask 077
    printf '// Your Google key. This file is git-ignored: never commit or share it.\nGOOGLE_PLACES_API_KEY = %s\n' "$KEY" > "$SECRETS"
    KEY=""
    ok "Google key saved to app/Config/Secrets.xcconfig (git-ignored, not shown)."
  else
    ok "No Google key (add one later: see the README)."
  fi
else
  ok "No Google key (add one later: see the README)."
fi
echo

# ---------------------------------------------------------------- 5. Build the project
bold "5. Making the Xcode project"
(cd "$ROOT/app" && xcodegen generate --quiet) || fail "XcodeGen couldn't make the project. Check app/project.yml."
ok "app/Crumbs.xcodeproj is ready."
if [ "$OPEN" = 1 ]; then open "$ROOT/app/Crumbs.xcodeproj"; ok "Opened it in Xcode."; fi
echo

# ---------------------------------------------------------------- Next steps
bold "Last steps, in Xcode and on your iPhone"
N=1
if [ "$NEED_TEAM" = 1 ]; then
  echo "  $N. Click the blue Crumbs at the top of the left sidebar. For BOTH targets, Crumbs and"
  echo "     CrumbsShare, open Signing & Capabilities and pick your team (a free Apple ID shows"
  echo "     as \"Your Name (Personal Team)\"; add it in Xcode > Settings > Accounts if missing)."
  echo "     Then run  bash setup.sh  once more so it remembers the team."; N=$((N+1))
fi
echo "  $N. Plug in your iPhone, unlock it and tap Trust."; N=$((N+1))
echo "  $N. At the top of Xcode, choose your iPhone, then press Run (the ▶ button)."; N=$((N+1))
echo "  $N. First time only: on the iPhone, Settings > Privacy & Security > Developer Mode > On."; N=$((N+1))
echo "  $N. If it says \"Untrusted Developer\": Settings > General > VPN & Device Management > Trust."
echo
echo "  Stuck? https://aiwaterside.com/crumbs/#troubleshooting"
echo
