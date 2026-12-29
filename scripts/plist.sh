#!/bin/zsh
# Prints Info.plist. Without settings it is the maker's own copy: always the same id, the same data folder and the same permissions. The version comes from the file VERSION.
# COMMIT=1dce600 is shown in small letters beside the version. A + behind it says that something was not committed.
# For the public copy: EDITION=public ID=... SHORT=... BUILD=...
ID="${ID:-local.glide.mac}"; SHORT="${SHORT:-$(<"${0:A:h}/../VERSION")}"; BUILD="${BUILD:-5}"
[[ "$ID" =~ '^[A-Za-z0-9.-]+$' && "$SHORT" =~ '^[0-9]+(\.[0-9]+)*$' && "$BUILD" =~ '^[0-9]+$' && "$COMMIT" =~ '^([0-9a-f]{7,12}[+]?)?$' ]] || { echo "Bad app id, version, build number or commit" >&2; exit 1; }
EXTRA=""; [[ -n "$COMMIT" ]] && EXTRA=$'\n<key>SkyglideCommit</key><string>'"$COMMIT</string>"
[[ "$EDITION" == public ]] && EXTRA+=$'\n<key>SkyglideEdition</key><string>public</string>\n<key>SkyglideFolder</key><string>Skyglide</string>\n<key>NSHumanReadableCopyright</key><string>Independent app. Not made or endorsed by Anthropic.</string>'
# "Connect your Claude". SKYGLIDE_SIGN_IN=no builds a public copy without it, see docs/CONNECT.md.
[[ "$EDITION" == public && "${SKYGLIDE_SIGN_IN:-yes}" == yes ]] && EXTRA+=$'\n<key>SkyglideSignIn</key><string>yes</string>'
cat <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Skyglide</string>
<key>CFBundleDisplayName</key><string>Skyglide</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleExecutable</key><string>Glide</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$SHORT</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Skyglide listens while you hold the talk key. If you switch on Hey Skyglide, the microphone stays on to hear the name, and that sound stays on this Mac.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Skyglide looks in Downloads when you ask what takes up space there.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Skyglide answers questions about your day and adds the entries you ask for.</string>
<key>NSAppleEventsUsageDescription</key><string>Skyglide asks Mail how many messages are unread. It never reads them.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Your Mac turns what you say into text for Skyglide.</string>$EXTRA
</dict></plist>
P
