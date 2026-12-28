#!/bin/zsh
# Makes the copy of Skyglide for other people: dist/release/Skyglide-VERSION.dmg and its SHA-256.
#
#   scripts/release.sh             signed with your Developer ID and notarized by Apple. Stops when either is missing.
#   scripts/release.sh --test      not signed by a known developer, for your own tests only. The name says so.
#   scripts/release.sh --plain    a zip for get.sh. Not checked by Apple, and the page says so. dist/release/Skyglide.zip
#   --universal                    also for Intel, only so that the app can say it needs Apple silicon. Default: Apple silicon.
#
# SKYGLIDE_ID               the public app id. Never change it after the first release: macOS would ask every user for the permissions again.
# SKYGLIDE_NOTARY_PROFILE   name of the notary profile in your Keychain, else "skyglide-notary".
# Nothing is uploaded except to Apple's notary, and nothing is installed. The maker's own copy is made by make-app.sh.
set -e -o pipefail
cd "${0:A:h}/.."
TEST=""; PLAIN=""; ARCH=(arm64); KIND="Apple silicon"
for a in "$@"; do case $a in --test) TEST=1;; --plain) TEST=1; PLAIN=1;; --universal) ARCH=(arm64 x86_64); KIND="Apple silicon and Intel";; *) echo "Unknown option $a. Known: --test, --plain, --universal"; exit 2;; esac; done
ID="${SKYGLIDE_ID:-app.skyglide.mac}"; PROFILE="${SKYGLIDE_NOTARY_PROFILE:-skyglide-notary}"; V="$(<VERSION)"; BUILD="$(git rev-list --count HEAD)"
[[ "$ID" == local.* ]] && { echo "$ID is the id of the maker's own copy. Choose a public one with SKYGLIDE_ID."; exit 2; }

# 1. Can it be signed? Asked first, so that nobody waits for a build in vain.
if [[ -n "$TEST" ]]; then WHO=-; NAME="Skyglide-$V-UNSIGNED-TEST"; else
  WHO="$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/{print $2; exit}')"
  if [[ -z "$WHO" ]]; then cat <<'T'
Stopped: there is no "Developer ID Application" certificate on this Mac.
Other people's Macs only open a downloaded app without a warning when it is signed with one and checked by Apple.
  1. Join the Apple Developer Program, 99 US dollars a year: https://developer.apple.com/programs/enroll/
  2. In Xcode, Settings, Accounts, Manage Certificates, add a "Developer ID Application" certificate.
  3. Run this again.
To try the disk image on this Mac without all that: scripts/release.sh --test
T
  exit 3; fi
  if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then cat <<T
Stopped: the notary profile "$PROFILE" is missing in your Keychain, or Apple did not accept it.
Make it once, in your own Terminal. It asks for your Apple Account, your team id and an app-specific password:
  xcrun notarytool store-credentials "$PROFILE"
T
  exit 4; fi
  NAME="Skyglide-$V"
fi
[[ -n "$TEST" && -z "$PLAIN" || -z "$(git status --porcelain --untracked-files=no)" ]] || { echo "Stopped: there are changes that are not committed. A release has to be a known version."; exit 5; }

# 2. A clean build of its own, apart from the daily one.
OUT=dist/release; S=.build/release-public; rm -rf "${OUT:?}" "${S:?}"; mkdir -p "$OUT"
# One chip at a time, then joined: SwiftPM cannot put the page's own files into a build for two chips at once.
for c in $ARCH; do for p in Glide GlideMCP; do swift build -c release -j 4 --scratch-path "$S/$c" --triple "$c-apple-macosx14.0" -Xswiftc -file-prefix-map -Xswiftc "$PWD=." --product $p > "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; echo "Stopped: the build failed."; exit 8; }; done; done
rm -f "${OUT:?}/build.log"
STAGE="$(mktemp -d)"; MNT=""
trap '[[ -n "$MNT" ]] && hdiutil detach "$MNT" -quiet || true; rm -rf "${STAGE:?}"' EXIT
APP="$STAGE/dmg/Skyglide.app"; C="$APP/Contents"; mkdir -p "$C/MacOS" "$C/Resources" "$STAGE/dmg/.background"
for p in Glide GlideMCP; do lipo -create $(for c in $ARCH; do echo "$S/$c/release/$p"; done) -output "$C/MacOS/$p"; strip -S -x "$C/MacOS/$p"; done
cp Resources/AppIcon.icns PRIVACY.md LICENCES.md "$C/Resources/"
EDITION=public ID="$ID" SHORT="$V" BUILD="$BUILD" COMMIT="$(git rev-parse --short=7 HEAD)" scripts/plist.sh > "$C/Info.plist"; plutil -lint -s "$C/Info.plist"

# 3. Nothing of the maker's Mac may be inside.
ME="$(id -un)"; FULL="$(id -F 2>/dev/null || true)"
for w in "$HOME" "$ME" "$FULL" "${FULL%% *}" /private/tmp; do
  [[ ${#w} -ge 4 ]] || continue
  # The project's own public address may hold the owner's handle. Only that exact address is let through.
  bad="$(grep -rlaiF -- "$w" "$APP" | while read -r f; do LC_ALL=C grep -aoiE -- "$w(founder/skyglide)?" "$f" | LC_ALL=C grep -viqF 'founder/skyglide' && echo "$f"; done || true)"
  if [[ -n "$bad" ]]; then echo "Stopped: something that names this Mac or its user is inside the app:"; print -r -- "$bad" | sed "s|$STAGE/dmg/||"; exit 6; fi
done

# 4. Sign from the inside out. Hardened runtime, with the microphone, the calendar and the question to Mail as exceptions.
SIGN=(codesign --force --options runtime --sign "$WHO"); [[ -n "$TEST" ]] || SIGN+=(--timestamp)
$SIGN -i "$ID.mcp" "$C/MacOS/GlideMCP"; $SIGN --entitlements Resources/Skyglide.entitlements "$APP"
codesign --verify --strict --deep "$APP"

if [[ -n "$PLAIN" ]]; then
  (cd "$STAGE/dmg" && ditto -c -k --norsrc --keepParent Skyglide.app "$OLDPWD/$OUT/Skyglide.zip")
  (cd "$OUT" && shasum -a 256 Skyglide.zip > Skyglide.zip.sha256); echo "Built $OUT/Skyglide.zip, version $V ($BUILD), $KIND, id $ID"; exit 0
fi

# 5. The disk image. Its layout is written directly, so no Finder window opens.
ln -s /Applications "$STAGE/dmg/Applications"; cp docs/GUIDE.md "$STAGE/dmg/Guide.txt"; cp Resources/dmg-background.tiff "$STAGE/dmg/.background/background.tiff"
hdiutil create -quiet -srcfolder "$STAGE/dmg" -volname Skyglide -fs HFS+ -format UDRW "$STAGE/rw.dmg"
MNT="$(hdiutil attach "$STAGE/rw.dmg" -nobrowse -noautoopen -readwrite | awk -F'\t' '/\/Volumes\//{print $NF; exit}')"
/usr/bin/python3 -B scripts/dmg_layout.py "$MNT" .background/background.tiff Skyglide.app=170,190 Applications=430,190 Guide.txt=300,310
for w in "$HOME" "$ME" "${STAGE##*/}" private/var; do ! grep -qaiF -- "$w" "$MNT/.DS_Store" || { echo "Stopped: the disk image names this Mac."; exit 6; }; done
hdiutil detach "$MNT" -quiet; MNT=""
hdiutil convert -quiet "$STAGE/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT/$NAME.dmg"

# 6. Apple's check covers everything inside, so only the outside is sent.
if [[ -z "$TEST" ]]; then
  codesign --sign "$WHO" --timestamp -i "$ID.dmg" "$OUT/$NAME.dmg"
  if ! xcrun notarytool submit "$OUT/$NAME.dmg" --keychain-profile "$PROFILE" --wait | tee "$STAGE/notary.txt" | grep -q 'status: Accepted'; then
    cat "$STAGE/notary.txt"; rm -f "${OUT:?}/${NAME:?}.dmg"; echo "Stopped: Apple did not accept it. See why with: xcrun notarytool log SUBMISSION-ID --keychain-profile \"$PROFILE\""; exit 7; fi
  xcrun stapler staple -q "$OUT/$NAME.dmg"; xcrun stapler validate -q "$OUT/$NAME.dmg"
  spctl --assess --type open --context context:primary-signature "$OUT/$NAME.dmg"
fi
(cd "$OUT" && shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256")
echo "Built $OUT/$NAME.dmg, version $V ($BUILD), $KIND, id $ID"; cat "$OUT/$NAME.dmg.sha256"
[[ -z "$TEST" ]] || echo "This one is for your own tests. Do not give it to anyone: their Mac would refuse to open it."
