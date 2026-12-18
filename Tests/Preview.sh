#!/bin/bash
# Launch the real SwiftUI setup target on a disposable iPhone simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$PWD/out/preview
app="$dir/Crssiphn.app"
mkdir -p "$app"
id=app.ieazzyi.crssiphn.preview
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
runtimes = [r for r in json.load(sys.stdin)["runtimes"] if ".iOS-" in r["identifier"] and r.get("isAvailable")]
print(max(runtimes,key=lambda x:tuple(map(int,x["version"].split("."))))["identifier"])')
device=$(xcrun simctl create CrssiphnPreview com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro-Max "$runtime")
trap 'xcrun simctl shutdown "$device" || :; xcrun simctl delete "$device" || :' EXIT
xcrun simctl boot "$device"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios18.0-simulator \
  -parse-as-library -swift-version 5 App/Disc.swift App/Console.swift -o "$app/Crssiphn"
python3 - "$app" "$id" <<'PY'
from pathlib import Path
import plistlib,sys
p=Path(sys.argv[1]) / "Info.plist"
p.write_bytes(plistlib.dumps(dict(
    CFBundleIdentifier=sys.argv[2], CFBundleName="Crssiphn", CFBundleExecutable="Crssiphn",
    CFBundlePackageType="APPL", CFBundleVersion="1", CFBundleShortVersionString="0.1",
    LSRequiresIPhoneOS=True, MinimumOSVersion="18.0", UIDeviceFamily=[1], UILaunchScreen={},
    UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes":False},
    CFBundleSupportedPlatforms=["iPhoneSimulator"], UIUserInterfaceStyle="Dark")))
PY
codesign --force --sign - "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl launch "$device" "$id"
sleep 5
xcrun simctl io "$device" screenshot "$dir/Start.png"
xcrun simctl terminate "$device" "$id"
container=$(xcrun simctl get_app_container "$device" "$id" data)
mkdir -p "$container/Documents"
printf 'invalid fixture' > "$container/Documents/Crysis 3.iso"
xcrun simctl launch "$device" "$id"
sleep 3
xcrun simctl io "$device" screenshot "$dir/Invalid.png"
xcrun simctl terminate "$device" "$id"
