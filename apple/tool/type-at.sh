#!/bin/bash
# Click a point inside the app window (window-relative points), type, screenshot.
#   ./tool/type-at.sh 560 275 "text" shots/out.png [wait]
set -euo pipefail
wx="${1:?usage: type-at.sh <x> <y> <text> <out.png> [wait]}"
wy="${2:?}"
text="${3:?}"
out="${4:?}"
wait="${5:-5}"

osascript -e 'tell application "Slowglot" to activate' >/dev/null
sleep 0.6

# Window origin in screen points.
origin=$(osascript <<'APPLESCRIPT'
tell application "System Events"
  tell process "Slowglot"
    set p to position of window 1
    return ((item 1 of p) as integer as text) & "," & ((item 2 of p) as integer as text)
  end tell
end tell
APPLESCRIPT
)
ox="${origin%,*}"
oy="${origin#*,}"
sx=$((ox + wx))
sy=$((oy + wy))

# A click is a tiny AppleScript through cliclick when present, otherwise
# System Events' own click on the element under the point.
if command -v cliclick >/dev/null; then
  cliclick "c:$sx,$sy"
else
  osascript <<APPLESCRIPT
tell application "System Events"
  tell process "Slowglot"
    set frontmost to true
  end tell
end tell
do shell script "/usr/bin/python3 -c \"import Quartz;Quartz.CGEventPost(Quartz.kCGHIDEventTap, Quartz.CGEventCreateMouseEvent(None, Quartz.kCGEventLeftMouseDown, ($sx,$sy), 0));Quartz.CGEventPost(Quartz.kCGHIDEventTap, Quartz.CGEventCreateMouseEvent(None, Quartz.kCGEventLeftMouseUp, ($sx,$sy), 0))\""
APPLESCRIPT
fi

sleep 0.5
# Paste rather than type: a non-Latin keyboard layout turns keystrokes into the
# wrong characters, which silently tests something else.
printf '%s' "${text}" | pbcopy
osascript <<'APPLESCRIPT'
tell application "System Events"
  tell process "Slowglot"
    keystroke "v" using command down
  end tell
end tell
APPLESCRIPT
sleep "$wait"
./tool/window-shot.sh "$out"
