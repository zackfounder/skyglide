#!/bin/zsh
# Builds dist/Skyglide.app. Signs with the local "Glide Local Signing" certificate when this Mac has it, else ad hoc.
# This is the maker's own copy. The one for other people is made by scripts/release.sh.
# With the certificate, macOS keeps the permissions after an update.
set -e
cd "${0:A:h}/.."
swift build -c release -j 4 --product Glide
swift build -c release -j 4 --product GlideMCP
A=dist/Skyglide.app/Contents
mkdir -p $A/MacOS $A/Resources
cp .build/release/Glide .build/release/GlideMCP $A/MacOS/
cp Resources/AppIcon.icns $A/Resources/AppIcon.icns
# The version is the one in VERSION, and the commit says which build of it this is.
if [[ "$SKYGLIDE_EDITION" == public ]]; then KIND=(EDITION=public ID=app.skyglide.mac); else KIND=(); fi
env -u ID -u SHORT -u EDITION $KIND BUILD="$(git rev-list --count HEAD)" COMMIT="$(scripts/commit.sh)" scripts/plist.sh > $A/Info.plist
K="$HOME/Library/Keychains/glide-signing.keychain-db"; SIGN=(--sign -)
if [[ -e "$K" ]]; then
  security unlock-keychain -p "$(security find-generic-password -a glide -s 'Glide signing keychain' -w)" "$K"
  SIGN=(--sign "$(security find-identity -p codesigning "$K" | awk '/Glide Local Signing/{print $2; exit}')" --keychain "$K")
  # codesign only finds identities on the search list, so add ours while signing, then put the list back.
  OLD=("${(@f)$(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/')}")
  trap 'security list-keychains -d user -s "${OLD[@]}"' EXIT
  security list-keychains -d user -s "${OLD[@]}" "$K"
fi
codesign --force $SIGN $A/MacOS/GlideMCP
codesign --force $SIGN dist/Skyglide.app
codesign --verify --strict dist/Skyglide.app && echo "Built dist/Skyglide.app"
