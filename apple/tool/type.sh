#!/bin/bash
# Types into the focused field and screenshots the window.
#   ./tool/type.sh "text" shots/out.png [wait-seconds]
set -euo pipefail
text="${1:?usage: type.sh <text> <out.png> [wait]}"
out="${2:?usage: type.sh <text> <out.png> [wait]}"
wait="${3:-4}"

osascript <<APPLESCRIPT
tell application "Slowglot" to activate
delay 0.5
tell application "System Events"
  tell process "Slowglot"
    keystroke "${text}"
  end tell
end tell
APPLESCRIPT
sleep "$wait"
./tool/window-shot.sh "$out"
