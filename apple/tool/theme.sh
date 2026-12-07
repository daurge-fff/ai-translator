#!/bin/bash
# Set the app's appearance from the Profile > Theme picker, for screenshots.
#   ./tool/theme.sh Light|Dark|System
set -euo pipefail
mode="${1:?usage: theme.sh Light|Dark|System}"

osascript <<APPLESCRIPT >/dev/null
tell application "Slowglot" to activate
delay 0.4
tell application "System Events"
  tell process "Slowglot"
    set theOutline to outline 1 of scroll area 1 of group 1 of splitter group 1 of group 1 of window 1
    -- Profile is the last row.
    select last item of rows of theOutline
    delay 0.8
    -- The theme popup is the first pop up button in the settings list.
    set popups to every pop up button of whole contents of group 2 of splitter group 1 of group 1 of window 1
  end tell
end tell
APPLESCRIPT
