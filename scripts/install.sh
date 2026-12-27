#!/bin/zsh
# Builds Skyglide and replaces the installed copy. Permissions stay, because the signature stays the same.
set -e -o pipefail      # a failed build must not install the old app again
cd "${0:A:h}/.."
scripts/make-app.sh | tail -1
# Building takes minutes, so whether it is in use is looked at now, not before. Never in the middle of a task.
LOG="$HOME/Library/Application Support/Glide/Safety/actions.log"
if pgrep -x Glide >/dev/null && [[ -f "$LOG" ]]; then
  for i in {1..600}; do (( $(date +%s) - $(stat -f %m "$LOG") > 60 )) && break; sleep 3; done
  (( $(date +%s) - $(stat -f %m "$LOG") > 60 )) || { echo "Skyglide is busy. Nothing was replaced. Run this again later."; exit 1; }
fi
osascript -e 'tell application id "local.glide.mac" to quit' 2>/dev/null || true
for i in {1..20}; do pgrep -x Glide >/dev/null || break; sleep 0.5; done
if pgrep -x Glide >/dev/null; then echo "Skyglide is still open. Quit it, then run this again."; exit 1; fi
rm -rf /Applications/Skyglide.app.new; ditto dist/Skyglide.app /Applications/Skyglide.app.new
rm -rf /Applications/Skyglide.app; mv /Applications/Skyglide.app.new /Applications/Skyglide.app
# The app had another name before. Same app, same permissions.
OLD=/Applications/Glide.app; [[ "$(defaults read $OLD/Contents/Info CFBundleIdentifier 2>/dev/null)" == local.glide.mac ]] && rm -rf $OLD
codesign --verify --strict /Applications/Skyglide.app; open /Applications/Skyglide.app; echo "Installed Skyglide $(defaults read /Applications/Skyglide.app/Contents/Info CFBundleShortVersionString) ($(defaults read /Applications/Skyglide.app/Contents/Info SkyglideCommit 2>/dev/null))."
