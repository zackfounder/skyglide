#!/bin/zsh
# Downloads the finished Skyglide, checks it, puts it in Applications and opens it. It changes nothing else.
#   curl -fsSL https://raw.githubusercontent.com/zackfounder/skyglide/main/get.sh | zsh
main() {
  set -e
  local from="${SKYGLIDE_FROM:-https://github.com/zackfounder/skyglide/releases/latest/download}" app=/Applications/Skyglide.app id
  stop() { print -u2 -- "$1"; exit 1; }
  [[ "$(uname -m)" == arm64 ]] || stop "Skyglide needs a Mac with Apple silicon."
  (( $(sw_vers -productVersion | cut -d. -f1) >= 14 )) || stop "Skyglide needs macOS 14 or later."
  if [[ -e "$app" && -z "$SKYGLIDE_CHECK_ONLY" ]]; then
    id="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)"
    [[ "$id" == app.skyglide.mac ]] || stop "There is already another Skyglide in Applications. Move it away first."
  fi
  dir="$(mktemp -d)"; trap 'rm -rf "${dir:?}"' EXIT      # not local: the clean up runs after main has ended
  print "Downloading Skyglide."
  curl -fsSL -o "$dir/Skyglide.zip" "$from/Skyglide.zip"; curl -fsSL -o "$dir/Skyglide.zip.sha256" "$from/Skyglide.zip.sha256"
  (cd "$dir" && shasum -a 256 -c Skyglide.zip.sha256 >/dev/null 2>&1) || stop "The download is damaged or not the published file. Nothing was installed."
  ditto -x -k "$dir/Skyglide.zip" "$dir/app"
  codesign --verify --strict --deep "$dir/app/Skyglide.app" || stop "The app inside is damaged. Nothing was installed."
  [[ -z "$SKYGLIDE_CHECK_ONLY" ]] || { print "The download is fine. Nothing was installed."; return 0; }
  osascript -e 'if application id "app.skyglide.mac" is running then tell application id "app.skyglide.mac" to quit' >/dev/null 2>&1 || true
  for i in {1..20}; do pgrep -x Glide >/dev/null || break; sleep 0.5; done
  pgrep -x Glide >/dev/null && stop "Skyglide is still open. Quit it, then run this again."
  rm -rf "$app"; ditto "$dir/app/Skyglide.app" "$app"; open "$app"
  print "Skyglide is installed and open. Follow its window."
}
main "$@"
