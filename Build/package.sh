#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?prepare or game}
build=$PWD/out/$mode
folder=$build/Payload/Crssiphn.app
mkdir -p "$build"
test ! -e "$build/Payload" || { echo 'Use a clean output directory'; exit 1; }
mkdir -p "$folder"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
case "$mode" in
  prepare)
    identifier=app.ieazzyi.crssiphn.disc
    name="Crssiphn Disc"
    output=Crssiphn-Disc
    xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios18.0 \
      -parse-as-library -swift-version 5 -O -whole-module-optimization \
      App/Console.swift App/Disc.swift -o "$folder/Crssiphn"
    ;;
  game)
    identifier=app.ieazzyi.crssiphn
    name=Crssiphn
    output=Crssiphn-Game
    ditto local/linked/ "$folder/"
    ditto local/bridge/third-party "$folder/Notices"
    cp SOURCES.md "$folder/Notices/"
    if [[ "${DRIVER:-metal}" == metal ]]; then test -f "$folder/Frameworks/librexgpu-xenos-metal.dylib"; fi
    ;;
  *) exit 2 ;;
esac
assets=$build/Icon.xcassets
mkdir -p "$assets/AppIcon.appiconset"
echo '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
echo '{"images":[{"filename":"mark.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
xcrun --sdk macosx swift Build/Icon.swift "$assets/AppIcon.appiconset/mark.png"
xcrun actool "$assets" --app-icon AppIcon --target-device iphone --platform iphoneos \
  --minimum-deployment-target 18.0 --compile "$folder" --output-partial-info-plist "$build/icon.plist"
python3 Build/bundle.py "$mode" "$folder" "$identifier" "$name" "$build/icon.plist"
plutil -lint "$folder/Info.plist"
for bin in "$folder/Crssiphn" "$folder"/Frameworks/*.dylib; do
  [[ -e "$bin" ]] || continue
  xcrun lipo "$bin" -verify_arch arm64
  if codesign -d "$bin" 2>/dev/null; then codesign --remove-signature "$bin"; fi
done
cd "$build"
zip -qry "$output.ipa" Payload
unzip -tq "$output.ipa"
shasum -a 256 "$output.ipa"
