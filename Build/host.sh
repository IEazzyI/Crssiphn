#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?check or game}
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
swift_tool=$(xcrun -f swiftc)
swift_lib="$(dirname "$swift_tool")/../lib/swift/iphoneos"
case "$mode" in
  check) checking=ON ;;
  game)
    checking=OFF
    python3 Build/stage.py "${RUNNER_TEMP:?}/default.xex" local/bridge local
    local/sdk/bin/rexglue codegen local/crysis3_manifest.toml
    test -s local/generated/default/sources.cmake
    ;;
  *) exit 2 ;;
esac

xcrun --sdk iphoneos swiftc -sdk "$sdk" -target arm64-apple-ios26.0 -D PLAY -parse-as-library \
  -whole-module-optimization -swift-version 5 -O -emit-object -module-name CrssConsole \
  App/Disc.swift App/Console.swift App/Boot.swift -o local/Console.o

build="local/host-$mode"
cmake -S . -B "$build" -G Ninja -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release \
  -DCRSS_LINK_TEST="$checking" -DSWIFT_LIB="$swift_lib"
cmake --build "$build" --parallel 3 --target Crssiphn audio
xcrun lipo "$build/Crssiphn" -verify_arch arm64
xcrun lipo "$build/librexapu-remoteio.dylib" -verify_arch arm64
if [[ "$mode" == check ]]; then
  echo "Host linked. Game code was not compiled and no IPA was produced."
  exit 0
fi
out=local/linked
test ! -e "$out"
mkdir -p "$out/Frameworks"
cp "$build/Crssiphn" "$out/"
cp "$build/librexapu-remoteio.dylib" "$out/Frameworks/"
for m in rexbase rexppc rexapp rexkernel rexxam rexxbdm SDL3.0 rexgpu-xenos-vulkan \
    rexfilesystem rexhid rexapu rexui rexgpu rexapu-sdl3 rexhid-sdl3 rexui-sdl3; do
  cp -L "local/rex/out/ios-arm64/lib$m.dylib" "$out/Frameworks/"
done
if [[ "${DRIVER:-metal}" == metal ]]; then
  cp local/bridge/local/xenios-gpu/ios/librexgpu-xenos-metal.dylib "$out/Frameworks/"
fi
