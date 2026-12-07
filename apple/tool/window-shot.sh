#!/bin/bash
# Capture the Slowglot window only, at its real size.
#   ./tool/window-shot.sh <output.png> [--full]
# Requires the app to be running. Uses System Events for the window frame, so
# the screenshot is the window, not the desktop.
set -euo pipefail

out="${1:?usage: window-shot.sh out.png}"
shift || true

osascript -e 'tell application "Slowglot" to activate' >/dev/null 2>&1 || true
sleep 1.2

# Front window bounds as "x, y, w, h" in points.
bounds=$(osascript <<'APPLESCRIPT'
tell application "System Events"
  tell process "Slowglot"
    set frontmost to true
    set p to position of window 1
    set s to size of window 1
    return ((item 1 of p) as integer as text) & "," & ((item 2 of p) as integer as text) & "," & ((item 1 of s) as integer as text) & "," & ((item 2 of s) as integer as text)
  end tell
end tell
APPLESCRIPT
)

if [[ -z "$bounds" ]]; then
  echo "could not read the window frame" >&2
  exit 1
fi

if [[ "${1:-}" == "--full" ]]; then
  screencapture -x -o "$out"
else
  screencapture -x -o -R "$bounds" "$out"
fi
echo "$out ($bounds)"
