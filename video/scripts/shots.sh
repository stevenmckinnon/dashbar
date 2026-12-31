#!/bin/bash
# Renders the app states the video uses, from Dashbar's invented demo data, into public/shots.
# Usage: scripts/shots.sh [path to the app's binary]
# The binary defaults to the local build (./build.sh in the repo root). For published pictures, build with
# DASHBAR_VERSION=<release> ./build.sh (so no git version shows in the window's sidebar), copy the app somewhere
# outside build/ with Contents/PlugIns removed, and pass that copy's binary here. SKIP_WINDOW=1 skips the two
# on-screen window captures (each puts a window on screen for 8 s).
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${1:-../build/Dashbar Local.app/Contents/MacOS/Dashbar Local}"
[ -x "$BIN" ] || { echo "No app binary at $BIN. Run ./build.sh in the repo root first." >&2; exit 1; }
OUT=public/shots
mkdir -p "$OUT"
# The panel and the island at 4x, through the offline (vector) renderer, so they stay sharp when scaled up.
# It can't draw native controls (the footer's gear menu shows a placeholder), so the video crops above the footer.
# -panelTab is an argument default: the tab for this run only, never saved.
export DASHBAR_SNAPSHOT_SCALE=4
# Clock times are drawn in the panel, so shoot it as if in the afternoon: no reset then falls after midnight.
# TZ is any zone where it is afternoon now; left as it is when not given.
[ -n "${SHOT_TZ:-}" ] && export TZ="$SHOT_TZ"
DASHBAR_TAB=overview "$BIN" --snapshot "$OUT/overview.png" --demo --dark -panelTab overview
DASHBAR_TAB=servers "$BIN" --snapshot "$OUT/servers.png" --demo --dark -panelTab servers
DASHBAR_DEMO_TICKED=2 DASHBAR_TAB=cleanup "$BIN" --snapshot "$OUT/cleanup.png" --demo --dark -panelTab cleanup
# The limits scene draws its limits itself; this render (Claude's 5-hour opened) is where its words and numbers come from.
DASHBAR_DEMO_RUNS_OUT=early DASHBAR_USAGE_LIMIT="claude|5-hour" DASHBAR_TAB=agents "$BIN" --snapshot "$OUT/usage-runs-out.png" --demo --dark -panelTab agents
DASHBAR_DEMO_PERMISSION=1 "$BIN" --snapshot "$OUT/island-perm.png" --demo --island permission --dark
unset DASHBAR_SNAPSHOT_SCALE
"$BIN" --snapshot "$OUT/menubar.png" --demo --menubar all --dark
# The window is captured on screen: the offline --app render garbles the sidebar's SF Symbols (vibrancy).
capture() { # page, file
  local LOG N=""; LOG=$(mktemp)
  (DASHBAR_APP_PAGE="$1" "$BIN" --snapshot x --demo --app --dark --onscreen > "$LOG" 2>&1 &)
  for _ in $(seq 1 60); do N=$(awk '/^window/{print $2}' "$LOG"); [ -n "$N" ] && break; sleep 0.25; done
  [ -n "$N" ] || { echo "The window did not appear." >&2; rm -f "$LOG"; exit 1; }
  sleep 2
  screencapture -o -l "$N" "$OUT/$2"
  sleep 7   # the window closes itself after 8 s
  rm -f "$LOG"
}
if [ -z "${SKIP_WINDOW:-}" ]; then
  capture history history.png
  capture storefront-web workspace.png
fi
cp ../docs/images/icon.png "$OUT/icon.png"
# A snapshot run can write the panel tab into the app's preferences; put it back.
defaults write fun.dashbar.app.local panelTab overview
echo "Shots in $OUT"
