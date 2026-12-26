#!/bin/bash
set -euo pipefail
out=${1:?"Usage: bash build.sh OUTPUT_DIRECTORY"}
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")"
app="$out/FinderNewFile.app"
ext="$app/Contents/PlugIns/NewFileMenu.appex"
if [[ -e "$app" || -L "$app" ]]; then
    echo "Already exists: $app" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS" "$ext/Contents/MacOS"
flags=(-swift-version 6 -O -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$out/ModuleCache")
swiftc "${flags[@]}" -parse-as-library -application-extension -module-name NewFileMenu \
    -Xlinker -e -Xlinker _NSExtensionMain FinderMenu.swift FolderRequest.swift -o "$ext/Contents/MacOS/NewFileMenu"
swiftc "${flags[@]}" main.swift EmptyFile.swift FolderRequest.swift FinderRename.swift FinderReveal.swift -o "$app/Contents/MacOS/FinderNewFile"
cp App.plist "$app/Contents/Info.plist"
cp Menu.plist "$ext/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" "$ext/Contents/Info.plist" Menu.entitlements App.entitlements
codesign -f -s - --options runtime --entitlements Menu.entitlements "$ext"
codesign -f -s - --options runtime --entitlements App.entitlements "$app"
codesign --verify --strict --deep --verbose=2 "$app"
