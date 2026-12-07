#!/bin/bash
# Select a sidebar row of the running app, then screenshot the window.
#   ./tool/nav.sh Profile shots/x.png
# The row is found by its title, so a rename in the code does not break the
# script silently — it reports that the row is missing.
set -euo pipefail

title="${1:?usage: nav.sh <row title> <out.png>}"
out="${2:?usage: nav.sh <row title> <out.png>}"

osascript <<APPLESCRIPT >/dev/null
tell application "Slowglot" to activate
delay 0.6
tell application "System Events"
  tell process "Slowglot"
    set theOutline to outline 1 of scroll area 1 of group 1 of splitter group 1 of group 1 of window 1
    set target to missing value
    repeat with r in rows of theOutline
      try
        if (value of static text 1 of UI element 1 of r) is "${title}" then
          set target to r
          exit repeat
        end if
      end try
    end repeat
    if target is missing value then error "no row titled ${title}"
    select target
  end tell
end tell
APPLESCRIPT

sleep 1.2
./tool/window-shot.sh "$out"
