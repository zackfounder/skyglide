#!/bin/sh
# Starts the part of Skyglide that talks to Claude. It is inside the app, so it is always the installed version.
for a in "/Applications/Skyglide.app" "$HOME/Applications/Skyglide.app"; do
  [ -x "$a/Contents/MacOS/GlideMCP" ] && exec "$a/Contents/MacOS/GlideMCP"
done
echo "Skyglide is not installed. Put Skyglide.app in the Applications folder, open it, and try again." >&2
exit 1
