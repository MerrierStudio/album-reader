#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
bin="$(swift build -c release --show-bin-path)"
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
out="$PWD/dist/$version"
work="$(mktemp -d "$PWD/.build/package.XXXXXX")"
app="$work/图册译读.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Reader.iconset" "$out"
xcrun swiftc -parse-as-library Sources/AlbumReader/Design.swift Tools/Icon.swift -o "$work/MakeIcon"
"$work/MakeIcon" "$work/Reader.iconset"
iconutil -c icns "$work/Reader.iconset" -o "$app/Contents/Resources/Reader.icns"
cp "$bin/AlbumReader" "$app/Contents/MacOS/AlbumReader"
cp Resources/Info.plist "$app/Contents/"
cp Resources/Instructions.txt Resources/Translation.json "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --options runtime --entitlements Resources/entitlements.plist --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
if [[ -e "$out/图册译读.app" ]]; then
  mv "$out/图册译读.app" "$work/previous.app"
fi
mv "$app" "$out/图册译读.app"
echo "已生成 $out/图册译读.app"
