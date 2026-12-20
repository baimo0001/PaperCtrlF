#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
# A synced folder can attach FinderInfo to directories ending in .app.
# Sign the complete bundle before giving it the final extension.
stage="$(mktemp -d build/PaperCtrlF.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Contents"
mkdir -p "$app"/{MacOS,Resources}
if [[ ! -s build/AppIcon.icns || ! -s Resources/反应工程示例.pdf || Scripts/Assets.swift -nt build/AppIcon.icns ]]; then
    swift Scripts/Assets.swift
    iconutil --convert icns -o build/AppIcon.icns build/AppIcon.iconset
fi
cp App/Info.plist "$app/Info.plist"
cp build/AppIcon.icns Resources/*.txt Resources/*.pdf "$app/Resources/"
swiftc -parse-as-library -whole-module-optimization -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift App/*.swift -o "$app/MacOS/PaperCtrlF"
xattr -cr "$stage"
codesign --force --sign - --timestamp=none "$stage"
codesign --verify --strict --verbose=2 "$stage"
ditto --norsrc --noextattr "$stage" build/PaperCtrlF.app
codesign --verify --deep --verbose=2 build/PaperCtrlF.app
