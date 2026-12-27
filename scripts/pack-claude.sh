#!/bin/zsh
# Makes the two files for Claude: dist/claude/skyglide-skill.zip and dist/claude/Skyglide.mcpb.
set -e
cd "${0:A:h}/.."; ROOT="$PWD"; O="$ROOT/dist/claude"; mkdir -p "$O"; rm -f "$O/skyglide-skill.zip" "$O/Skyglide.mcpb"
V="$(<VERSION)"; [[ "$V" == *.*.* ]] || V="$V.0"
/usr/bin/sed -i '' -E "s/^  \"version\": \"[^\"]*\"/  \"version\": \"$V\"/" extension/manifest.json
(cd skill && zip -qrX "$O/skyglide-skill.zip" skyglide -x '*.DS_Store')
(cd extension && zip -qrX "$O/Skyglide.mcpb" manifest.json icon.png server -x '*.DS_Store')
echo "Made $O/skyglide-skill.zip and $O/Skyglide.mcpb"
