#!/usr/bin/env bash
# Reads Crumbs' Notes tab from <backup folder>/Notes (Settings -> iCloud backup),
# through the Mac's iCloud Drive mirror.
#
#   tools/notes.sh                          list open notes, newest first: date, kind, first line, path
#   tools/notes.sh list [open|done|all]     the same, for open (default), done or every note
#   tools/notes.sh read <path>              print one note (a full path, or a file name from the list)
#   tools/notes.sh done <id> [build] ["reply"]  mark a note done; optionally the build that shipped it
#                                           and a one-line reply the app shows under the note
#   tools/notes.sh reply <id> "text"        set the reply, keep the status
#
# <id> is the start of the note's `id:` (e.g. the 6 characters in its file name). done/reply
# only rewrite the front matter (the note's text is never touched, unknown keys are kept),
# bump `updated`, write atomically, and print the file's path.
#
# The folder comes from NOTES_DIR, defaulting to Crumbs/Notes at the top level
# of iCloud Drive. Override it to read another folder (e.g. a copy pulled off a simulator).
set -euo pipefail

DIR="${NOTES_DIR:-${CRUMBS_NOTES_DIR:-$HOME/Library/Mobile Documents/com~apple~CloudDocs/Crumbs/Notes}}"

# iCloud may keep a file "dataless" on the Mac until it's opened; ask for it first.
fetch() {
  if command -v brctl >/dev/null 2>&1; then brctl download "$1" >/dev/null 2>&1 || true; fi
}

# The value of a front-matter key, or empty when the file has none. Keys are read only from a
# header that closes (the first `---` line to the next `---` line); a header that never closes
# gives no keys, as in the app, which hides such a file as unreadable. A repeated key: the last
# one wins, as in the app.
front() {
  awk -v key="$2" '
    NR == 1 { sub(/^\xef\xbb\xbf/, ""); sub(/\r$/, ""); sub(/[ \t]+$/, ""); if ($0 != "---") exit; next }
    { sub(/\r$/, "") }
    { line = $0; sub(/[ \t]+$/, "", line); if (line == "---") { closed = 1; exit } }
    index($0, key ":") == 1 { v = substr($0, length(key) + 2); gsub(/^[ \t]+|[ \t]+$/, "", v); found = 1; last = v }
    END { if (closed && found) print last }
  ' "$1"
}

# True when $1 starts like a Crumbs header (a `---` line, then an `id:` line) that never
# closes: the app lists it as unreadable, and so does `list`.
broken_header() {
  awk '
    NR == 1 { sub(/^\xef\xbb\xbf/, ""); sub(/\r$/, ""); sub(/[ \t]+$/, ""); if ($0 != "---") exit 1; next }
    { sub(/\r$/, "") }
    NR == 2 { k = $0; sub(/:.*/, "", k); gsub(/^[ \t]+|[ \t]+$/, "", k); if (index($0, ":") == 0 || tolower(k) != "id") exit 1 }
    { line = $0; sub(/[ \t]+$/, "", line); if (line == "---") exit 1 }
    END { if (NR < 2) exit 1 }
  ' "$1"
}

# First non-empty body line (after the front matter, if any), without heading marks.
title() {
  awk '
    { sub(/\r$/, "") }
    NR == 1 { sub(/^\xef\xbb\xbf/, "") }
    { fence = $0; sub(/[ \t]+$/, "", fence) }
    NR == 1 && fence == "---" { fm = 1; next }
    fm == 1 { if (fence == "---") fm = 2; next }
    { line = $0; sub(/^#+[ \t]*/, "", line); gsub(/^[ \t]+|[ \t]+$/, "", line); if (line != "") { print line; exit } }
  ' "$1"
}

need_dir() {
  if [ ! -d "$DIR" ]; then
    echo "No notes folder at $DIR. Pick it in Crumbs → Settings → iCloud backup (iCloud Drive → Crumbs); notes sync into its Notes folder." >&2
    exit 1
  fi
}

# open (no status, or anything but done) / done / all
matches_status() {
  local status
  status="$(front "$1" status | tr '[:upper:]' '[:lower:]' | tr -d "\"'")"
  case "$2" in
    all) return 0 ;;
    done) [ "$status" = "done" ] ;;
    *) [ "$status" != "done" ] ;;
  esac
}

list() {
  local which="${1:-open}"
  case "$which" in open|done|all) ;; *) echo "usage: $0 list [open|done|all]" >&2; exit 2 ;; esac
  need_dir
  local rows="" unreadable="" f stamp kind
  shopt -s nullglob
  for f in "$DIR"/*.md; do
    fetch "$f"
    if broken_header "$f"; then unreadable+="    ${f}"$'\n'; continue; fi
    matches_status "$f" "$which" || continue
    stamp="$(front "$f" updated)"
    [ -n "$stamp" ] || stamp="$(date -r "$f" +%Y-%m-%dT%H:%M:%S)"
    kind="$(front "$f" kind)"
    [ -n "$kind" ] || kind="note"
    rows+="${stamp}"$'\t'"${kind}"$'\t'"$(title "$f")"$'\t'"${f}"$'\n'
  done
  # Placeholders iCloud hasn't fetched yet: ask for them so the next run sees them.
  for f in "$DIR"/.*.md.icloud; do fetch "$f"; done
  if [ -z "$rows" ]; then
    case "$which" in open) echo "No open notes." ;; done) echo "No done notes." ;; *) echo "No notes yet." ;; esac
  else
    printf '%s' "$rows" | sort -r | awk -F'\t' '{ printf "%-19.19s  %-4s  %s\n    %s\n", $1, $2, $3, $4 }'
  fi
  # Header never closes: the app can't read these either. Fix the `---` by hand.
  if [ -n "$unreadable" ]; then
    echo "unreadable:"
    printf '%s' "$unreadable"
  fi
}

# The one note whose `id:` starts with $1 (case-insensitive). Errors on none or several.
find_note() {
  need_dir
  local prefix f id hits=()
  prefix="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  [ -n "$prefix" ] || { echo "Give the start of a note's id." >&2; exit 2; }
  shopt -s nullglob
  for f in "$DIR"/*.md; do
    fetch "$f"
    id="$(front "$f" id | tr '[:upper:]' '[:lower:]' | tr -d "\"'")"
    case "$id" in "$prefix"*) hits+=("$f") ;; esac
  done
  if [ ${#hits[@]} -eq 0 ]; then echo "No note with an id starting \"$1\"." >&2; exit 1; fi
  if [ ${#hits[@]} -gt 1 ]; then
    echo "More than one note has an id starting \"$1\"; use more of it:" >&2
    printf '  %s\n' "${hits[@]}" >&2
    exit 1
  fi
  printf '%s' "${hits[0]}"
}

# Rewrites the front matter of $1: KEY=VALUE pairs after it set (or add) those keys; `updated`
# is always bumped. Body bytes and every other front-matter line stay exactly as they were.
# Writes a hidden temp file next to the note, then renames it over the note (atomic).
set_front() {
  python3 - "$@" <<'PY'
import os, sys, tempfile
from datetime import datetime

path, pairs = sys.argv[1], sys.argv[2:]
updates = {}
for p in pairs:
    k, _, v = p.partition("=")
    updates[k] = " ".join(v.split())          # one line, no stray whitespace
updates["updated"] = datetime.now().astimezone().replace(microsecond=0).isoformat()

data = open(path, "rb").read()
bom = b"\xef\xbb\xbf" if data.startswith(b"\xef\xbb\xbf") else b""
text = data[len(bom):]
nl = b"\r\n" if text.split(b"\n", 1)[0].endswith(b"\r") else b"\n"
lines = text.split(b"\n")
def fence(line):
    return line.rstrip(b"\r").rstrip(b" \t") == b"---"
if not fence(lines[0]):
    sys.exit("That file has no front matter: " + path)
end = next((i for i in range(1, len(lines)) if fence(lines[i])), None)
if end is None:
    sys.exit("That file's front matter never closes: " + path)

head = [l.rstrip(b"\r") for l in lines[1:end]]
done = set()
for i, line in enumerate(head):
    key = line.split(b":", 1)[0].strip().lower().decode("utf-8", "replace")
    # Every copy of a repeated key gets the new value, so "last one wins" (the app's rule and
    # front()'s) reads it whichever copy it picks.
    if b":" in line and key in updates:
        head[i] = (key + ": " + updates[key]).encode()
        done.add(key)
# Keys the file doesn't have yet go at the end of the front matter, in a fixed order.
for key in ("updated", "status", "shipped", "reply"):
    if key in updates and key not in done:
        head.append((key + ": " + updates[key]).encode())

out = bom + nl.join([b"---"] + head + [b"---"]) + nl + b"\n".join(lines[end + 1:])
folder = os.path.dirname(os.path.abspath(path))
fd, tmp = tempfile.mkstemp(prefix=".notes-sh-", suffix=".tmp", dir=folder)
try:
    with os.fdopen(fd, "wb") as f:
        f.write(out)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, os.stat(path).st_mode & 0o777)
    os.replace(tmp, path)
except BaseException:
    if os.path.exists(tmp):
        os.unlink(tmp)
    raise
PY
}

case "${1:-list}" in
  list) list "${2:-open}" ;;
  done)
    [ $# -ge 2 ] || { echo "usage: $0 done <id> [build] [\"reply\"]" >&2; exit 2; }
    f="$(find_note "$2")"
    args=("status=done")
    shift 2
    if [ $# -ge 1 ] && [[ "$1" =~ ^[0-9]+$ ]]; then args+=("shipped=$1"); shift; fi
    if [ $# -ge 1 ]; then args+=("reply=$1"); shift; fi
    [ $# -eq 0 ] || { echo "usage: $0 done <id> [build] [\"reply\"]" >&2; exit 2; }
    set_front "$f" "${args[@]}"
    echo "$f"
    ;;
  reply)
    [ $# -eq 3 ] || { echo "usage: $0 reply <id> \"text\"" >&2; exit 2; }
    f="$(find_note "$2")"
    set_front "$f" "reply=$3"
    echo "$f"
    ;;
  read)
    [ $# -ge 2 ] || { echo "usage: $0 read <path>" >&2; exit 2; }
    f="$2"
    if [ ! -f "$f" ]; then need_dir; f="$DIR/$2"; fi
    [ -f "$f" ] || { echo "No such note: $2" >&2; exit 1; }
    fetch "$f"
    cat "$f"
    ;;
  -h|--help|help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) echo "usage: $0 [list [open|done|all] | read <path> | done <id> [build] [\"reply\"] | reply <id> \"text\"]" >&2; exit 2 ;;
esac
