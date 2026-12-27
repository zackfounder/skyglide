#!/bin/zsh
# Builds Skyglide on this Mac, puts it in Applications and opens it. Nothing else is changed, unless you add --claude.
#   ./install.sh            the app
#   ./install.sh --claude   also connects it to Claude Code and adds the skill
set -e
cd "${0:A:h}"
stop() { print -u2 -- "$1"; exit 1; }
for a in "$@"; do [[ "$a" == --claude ]] || stop "Unknown option $a. Known: --claude"; done
[[ "$(uname -m)" == arm64 ]] || stop "Skyglide needs a Mac with Apple silicon."
(( $(sw_vers -productVersion | cut -d. -f1) >= 14 )) || stop "Skyglide needs macOS 14 or later."
xcode-select -p >/dev/null 2>&1 || stop "First install Apple's free command line tools with: xcode-select --install"
command -v claude >/dev/null || [[ -x "$HOME/.local/bin/claude" ]] || command -v ollama >/dev/null || print "Skyglide thinks with Claude Code or with an open model in Ollama. Neither was found, so install one of them before the first request."
print "Building Skyglide. The first time takes several minutes."
if [[ -e "$HOME/Library/Keychains/glide-signing.keychain-db" ]]; then scripts/install.sh      # the maker's own Mac
else
  SKYGLIDE_EDITION=public scripts/make-app.sh | tail -1
  osascript -e 'tell application id "app.skyglide.mac" to quit' 2>/dev/null || true
  for i in {1..20}; do pgrep -x Glide >/dev/null || break; sleep 0.5; done
  pgrep -x Glide >/dev/null && stop "Skyglide is still open. Quit it, then run this again."
  rm -rf /Applications/Skyglide.app.new; ditto dist/Skyglide.app /Applications/Skyglide.app.new
  rm -rf /Applications/Skyglide.app; mv /Applications/Skyglide.app.new /Applications/Skyglide.app
  open /Applications/Skyglide.app; print "Skyglide is installed and open."
fi
if [[ "$1" == --claude ]]; then
  command -v claude >/dev/null || stop "The app is installed. Claude Code was not found, so it was not connected."
  claude mcp get glide >/dev/null 2>&1 || claude mcp add --scope user glide -- /Applications/Skyglide.app/Contents/MacOS/GlideMCP
  mkdir -p "$HOME/.claude/skills/skyglide"; cp skill/skyglide/SKILL.md "$HOME/.claude/skills/skyglide/SKILL.md"
  print "Claude Code can now use Skyglide."
fi
