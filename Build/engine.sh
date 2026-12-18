#!/bin/bash
# Run phases in a fresh working directory. No game data is needed for any phase.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
work="$root/local"
port="$work/bridge"
rx="$work/rex"
lib="$rx/out/ios-arm64"
export REXGLUE_SOURCE="$rx"
export REXGLUE_SDK="$work/sdk"
export XENIOS_SOURCE="$work/xenios" XENIOS_BUILD="$work/xbuild"
export CMAKE_POLICY_VERSION_MINIMUM=3.5
ios=(-G Ninja -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY)
checkout() {
  local dest=$1 repo=$2 rev=$3
  shift 3
  git init -q "$dest"
  (
    cd "$dest"
    git remote add origin "https://github.com/$repo.git"
    if [[ $# -gt 0 ]]; then
      git sparse-checkout set --no-cone "$@"
    fi
    git fetch -q --no-tags --depth=1 origin "$rev"
    git checkout -q --detach FETCH_HEAD
    test "$(git rev-parse HEAD)" = "$rev"
    if [[ "$repo" == xenios-jp/XeniOS ]]; then
      # Skip Windows backends and nested sample media.
      git config -f .gitmodules --get-regexp '^submodule\..*\.path
      git submodule update --init --recursive --jobs 4 --depth=1 ||
        git submodule update --init --recursive --jobs 3
    fi
  )
}
asset() {
  local name=$1 digest=$2 url=$3
  curl --fail --silent --show-error --location --retry 3 --proto '=https' "$url" -o "$name"
  echo "$digest  $name" | shasum -a 256 -c -
}
prepare() {
  [[ "$(uname -m)" == arm64 ]] || { echo "Use an Apple Silicon runner"; exit 1; }
  xcodebuild -version
  local version
  version=$(xcrun --sdk iphoneos --show-sdk-version)
  test "${version%%.*}" -ge 26
  command -v ninja || brew install ninja
  cmake --version
  mkdir -p "$work"/{sdk-files,mvk}
  cd "$work"
  asset sdk.zip 95f16657b5299140a8aabea1524bca9f0f6a8df6d97a002842225e958ac03578 \
    https://github.com/rexglue/rexglue-sdk/releases/download/v0.13.1/rexglue-sdk-0.13.1-mac-arm64.zip
  ditto -x -k sdk.zip sdk-files
  local tool
  tool=$(find "$work/sdk-files" -path '*/bin/rexglue' -print -quit)
  test -f "$tool"
  chmod +x "$tool"
  ln -s "${tool%/bin/rexglue}" "$REXGLUE_SDK"
  "$tool" --help >/dev/null
  asset vk.tar b5d947b1660e6e9fed40b9cd2387e160aaab9e80b775c0cef7e14059405178c1 \
    https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-ios.tar
  tar -xf vk.tar -C mvk
  rm sdk.zip vk.tar
  # Only the integration layer and notices. No upstream app, icon, README or git history in this project.
  checkout "$port" ibuhs/CryiOS ade1c7e0a61b702711e73597b33d4c25afbf18df \
    '/crysis3_manifest.toml' '/disc-manifest.json' '/templates/' '/runtime-patches/' '/third-party/' \
    '/metal-driver/' '/ios-cpu/' '/ios-app/game_*' '/ios-app/guest_hooks.mm' '/ios-app/remoteio.mm'
  test ! -e "$port/ios-app/main.mm"
  test -s "$port/ios-app/guest_hooks.mm"
  checkout "$rx" rexglue/rexglue-sdk 0834472ee354e10b90555019c89a921dc14369f0
  for p in "$port"/runtime-patches/*.patch; do
    echo "Applying ${p##*/}"
    git -C "$rx" apply "$p"
  done
  df -h .
}
runtime() {
  local vk sdk
  vk=$(find "$work/mvk" -path '*/static/MoltenVK.xcframework/ios-arm64/libMoltenVK.a' -print -quit)
  test -f "$vk" || { echo 'MoltenVK iOS static library not found'; exit 1; }
  sdk=$(xcrun --sdk iphoneos --show-sdk-path)
  cmake -S "$rx" -B "$work/runtime" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_MACOSX_BUNDLE=OFF \
    -DREXGLUE_BUILD_TESTS=OFF -DREXGLUE_ENABLE_TRACY=OFF \
    -DIconv_IS_BUILT_IN=OFF -DIconv_LIBRARY="$sdk/usr/lib/libiconv.tbd" \
    -DREXGLUE_IOS_MOLTENVK_LIBRARY="$vk"
  cmake --build "$work/runtime" --parallel 3 --target \
    rexapp rexxam rexxbdm rexfilesystem rexapu rexhid rexui rexgpu-xenos-vulkan \
    rexapu-sdl3 rexhid-sdl3 rexui-sdl3
}
metal() {
  checkout "$XENIOS_SOURCE" xenios-jp/XeniOS 0761cac73829cbb7dc2b85ba4060fe01e6d4bb27
  if ! xcrun -sdk iphoneos metal -v >/dev/null 2>&1; then
    sudo xcodebuild -downloadComponent MetalToolchain || sudo xcodebuild -downloadComponent MetalToolchain
  fi
  (
    cd "$XENIOS_SOURCE"
    # Configure libraries only. The emulator's app needs a separate game database.
    grep -qx 'add_subdirectory(app)' src/xenia/CMakeLists.txt
    sed -i '' '/^add_subdirectory(app)$/d' src/xenia/CMakeLists.txt
    python3 xenia-build.py slang
  )
  local compiler="$work/shader/bin/xenia-shader-cc"
  if [[ ! -x "$compiler" ]]; then
    cmake -S "$XENIOS_SOURCE" -B "$work/native" -G Ninja -DCMAKE_BUILD_TYPE=Release -DXENIA_ENABLE_LTO=OFF
    cmake --build "$work/native" --parallel 4 --target xenia-shader-cc
    mkdir -p "$work/shader/bin"
    cp "$work/native/host_tools/xenia-shader-cc" "$compiler"
  fi
  test -x "$compiler"
  cmake -S "$XENIOS_SOURCE" -B "$XENIOS_BUILD" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DXENIA_ENABLE_LTO=OFF -DXENIA_IOS_HOST_SHADER_COMPILER="$compiler"
  ninja -C "$XENIOS_BUILD" -j3 xenia-gpu xenia-gpu-metal \
    obj/iOS/lib{xenia-ui-metal,xenia-ui,xenia-base,spirv2air,airbc,mtlb,glslang-spirv,fmt,snappy,xxhash,zlib-ng}.a
  (cd "$port" && bash -eo pipefail metal-driver/build-ios.sh)
}
verify() {
  for m in rexbase rexppc rexapp rexkernel rexxam rexxbdm SDL3.0 rexgpu-xenos-vulkan \
      rexfilesystem rexhid rexapu rexui rexgpu rexapu-sdl3 rexhid-sdl3 rexui-sdl3; do
    xcrun lipo "$lib/lib$m.dylib" -verify_arch arm64
  done
  if [[ "${DRIVER:-metal}" == metal ]]; then
    xcrun lipo "$port/local/xenios-gpu/ios/librexgpu-xenos-metal.dylib" -verify_arch arm64
  fi
  echo "ARM64 libraries verified for ${DRIVER:-metal}"
}
case "${1:-}" in
  prepare|runtime|metal|verify) "$1" ;;
  *) echo 'Expected prepare, runtime, metal or verify'; exit 2 ;;
esac
 |
        cut -d ' ' -f 2- | grep -Ev '^third_party/(DirectXShaderCompiler|mesa)
      git submodule update --init --recursive --jobs 4 --depth=1 ||
        git submodule update --init --recursive --jobs 3
    fi
  )
}
asset() {
  local name=$1 digest=$2 url=$3
  curl --fail --silent --show-error --location --retry 3 --proto '=https' "$url" -o "$name"
  echo "$digest  $name" | shasum -a 256 -c -
}
prepare() {
  [[ "$(uname -m)" == arm64 ]] || { echo "Use an Apple Silicon runner"; exit 1; }
  xcodebuild -version
  local version
  version=$(xcrun --sdk iphoneos --show-sdk-version)
  test "${version%%.*}" -ge 26
  command -v ninja || brew install ninja
  cmake --version
  mkdir -p "$work"/{sdk-files,mvk}
  cd "$work"
  asset sdk.zip 95f16657b5299140a8aabea1524bca9f0f6a8df6d97a002842225e958ac03578 \
    https://github.com/rexglue/rexglue-sdk/releases/download/v0.13.1/rexglue-sdk-0.13.1-mac-arm64.zip
  ditto -x -k sdk.zip sdk-files
  local tool
  tool=$(find "$work/sdk-files" -path '*/bin/rexglue' -print -quit)
  test -f "$tool"
  chmod +x "$tool"
  ln -s "${tool%/bin/rexglue}" "$REXGLUE_SDK"
  "$tool" --help >/dev/null
  asset vk.tar b5d947b1660e6e9fed40b9cd2387e160aaab9e80b775c0cef7e14059405178c1 \
    https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-ios.tar
  tar -xf vk.tar -C mvk
  rm sdk.zip vk.tar
  # Only the integration layer and notices. No upstream app, icon, README or git history in this project.
  checkout "$port" ibuhs/CryiOS ade1c7e0a61b702711e73597b33d4c25afbf18df \
    '/crysis3_manifest.toml' '/disc-manifest.json' '/templates/' '/runtime-patches/' '/third-party/' \
    '/metal-driver/' '/ios-cpu/' '/ios-app/game_*' '/ios-app/guest_hooks.mm' '/ios-app/remoteio.mm'
  test ! -e "$port/ios-app/main.mm"
  test -s "$port/ios-app/guest_hooks.mm"
  checkout "$rx" rexglue/rexglue-sdk 0834472ee354e10b90555019c89a921dc14369f0
  for p in "$port"/runtime-patches/*.patch; do
    echo "Applying ${p##*/}"
    git -C "$rx" apply "$p"
  done
  df -h .
}
runtime() {
  local vk sdk
  vk=$(find "$work/mvk" -path '*/static/MoltenVK.xcframework/ios-arm64/libMoltenVK.a' -print -quit)
  test -f "$vk" || { echo 'MoltenVK iOS static library not found'; exit 1; }
  sdk=$(xcrun --sdk iphoneos --show-sdk-path)
  cmake -S "$rx" -B "$work/runtime" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_MACOSX_BUNDLE=OFF \
    -DREXGLUE_BUILD_TESTS=OFF -DREXGLUE_ENABLE_TRACY=OFF \
    -DIconv_IS_BUILT_IN=OFF -DIconv_LIBRARY="$sdk/usr/lib/libiconv.tbd" \
    -DREXGLUE_IOS_MOLTENVK_LIBRARY="$vk"
  cmake --build "$work/runtime" --parallel 3 --target \
    rexapp rexxam rexxbdm rexfilesystem rexapu rexhid rexui rexgpu-xenos-vulkan \
    rexapu-sdl3 rexhid-sdl3 rexui-sdl3
}
metal() {
  checkout "$XENIOS_SOURCE" xenios-jp/XeniOS 0761cac73829cbb7dc2b85ba4060fe01e6d4bb27
  (cd "$XENIOS_SOURCE" && python3 -c 'import runpy; runpy.run_path("xenia-build.py")["download_slang"]()')
  cmake -S "$XENIOS_SOURCE" -B "$XENIOS_BUILD" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DXENIA_ENABLE_LTO=OFF
  ninja -C "$XENIOS_BUILD" -j3 xenia-gpu xenia-gpu-metal \
    obj/iOS/lib{xenia-ui-metal,xenia-ui,xenia-base,spirv2air,airbc,mtlb,glslang-spirv,fmt,snappy,xxhash,zlib-ng}.a
  (cd "$port" && bash -eo pipefail metal-driver/build-ios.sh)
}
verify() {
  for m in rexbase rexppc rexapp rexkernel rexxam rexxbdm SDL3.0 rexgpu-xenos-vulkan \
      rexfilesystem rexhid rexapu rexui rexgpu rexapu-sdl3 rexhid-sdl3 rexui-sdl3; do
    xcrun lipo "$lib/lib$m.dylib" -verify_arch arm64
  done
  if [[ "${DRIVER:-metal}" == metal ]]; then
    xcrun lipo "$port/local/xenios-gpu/ios/librexgpu-xenos-metal.dylib" -verify_arch arm64
  fi
  echo "ARM64 libraries verified for ${DRIVER:-metal}"
}
case "${1:-}" in
  prepare|runtime|metal|verify) "$1" ;;
  *) echo 'Expected prepare, runtime, metal or verify'; exit 2 ;;
esac
 |
        xargs git submodule update --init --depth=1 --jobs 5 --
      git submodule update --init --recursive --depth=1 --jobs 4 -- third_party/wxWidgets
    elif [[ -e .gitmodules ]]; then
      git submodule update --init --recursive --jobs 4 --depth=1 ||
        git submodule update --init --recursive --jobs 3
    fi
  )
}
asset() {
  local name=$1 digest=$2 url=$3
  curl --fail --silent --show-error --location --retry 3 --proto '=https' "$url" -o "$name"
  echo "$digest  $name" | shasum -a 256 -c -
}
prepare() {
  [[ "$(uname -m)" == arm64 ]] || { echo "Use an Apple Silicon runner"; exit 1; }
  xcodebuild -version
  local version
  version=$(xcrun --sdk iphoneos --show-sdk-version)
  test "${version%%.*}" -ge 26
  command -v ninja || brew install ninja
  cmake --version
  mkdir -p "$work"/{sdk-files,mvk}
  cd "$work"
  asset sdk.zip 95f16657b5299140a8aabea1524bca9f0f6a8df6d97a002842225e958ac03578 \
    https://github.com/rexglue/rexglue-sdk/releases/download/v0.13.1/rexglue-sdk-0.13.1-mac-arm64.zip
  ditto -x -k sdk.zip sdk-files
  local tool
  tool=$(find "$work/sdk-files" -path '*/bin/rexglue' -print -quit)
  test -f "$tool"
  chmod +x "$tool"
  ln -s "${tool%/bin/rexglue}" "$REXGLUE_SDK"
  "$tool" --help >/dev/null
  asset vk.tar b5d947b1660e6e9fed40b9cd2387e160aaab9e80b775c0cef7e14059405178c1 \
    https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-ios.tar
  tar -xf vk.tar -C mvk
  rm sdk.zip vk.tar
  # Only the integration layer and notices. No upstream app, icon, README or git history in this project.
  checkout "$port" ibuhs/CryiOS ade1c7e0a61b702711e73597b33d4c25afbf18df \
    '/crysis3_manifest.toml' '/disc-manifest.json' '/templates/' '/runtime-patches/' '/third-party/' \
    '/metal-driver/' '/ios-cpu/' '/ios-app/game_*' '/ios-app/guest_hooks.mm' '/ios-app/remoteio.mm'
  test ! -e "$port/ios-app/main.mm"
  test -s "$port/ios-app/guest_hooks.mm"
  checkout "$rx" rexglue/rexglue-sdk 0834472ee354e10b90555019c89a921dc14369f0
  for p in "$port"/runtime-patches/*.patch; do
    echo "Applying ${p##*/}"
    git -C "$rx" apply "$p"
  done
  df -h .
}
runtime() {
  local vk sdk
  vk=$(find "$work/mvk" -path '*/static/MoltenVK.xcframework/ios-arm64/libMoltenVK.a' -print -quit)
  test -f "$vk" || { echo 'MoltenVK iOS static library not found'; exit 1; }
  sdk=$(xcrun --sdk iphoneos --show-sdk-path)
  cmake -S "$rx" -B "$work/runtime" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 -DCMAKE_MACOSX_BUNDLE=OFF \
    -DREXGLUE_BUILD_TESTS=OFF -DREXGLUE_ENABLE_TRACY=OFF \
    -DIconv_IS_BUILT_IN=OFF -DIconv_LIBRARY="$sdk/usr/lib/libiconv.tbd" \
    -DREXGLUE_IOS_MOLTENVK_LIBRARY="$vk"
  cmake --build "$work/runtime" --parallel 3 --target \
    rexapp rexxam rexxbdm rexfilesystem rexapu rexhid rexui rexgpu-xenos-vulkan \
    rexapu-sdl3 rexhid-sdl3 rexui-sdl3
}
metal() {
  checkout "$XENIOS_SOURCE" xenios-jp/XeniOS 0761cac73829cbb7dc2b85ba4060fe01e6d4bb27
  (cd "$XENIOS_SOURCE" && python3 -c 'import runpy; runpy.run_path("xenia-build.py")["download_slang"]()')
  cmake -S "$XENIOS_SOURCE" -B "$XENIOS_BUILD" "${ios[@]}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DXENIA_ENABLE_LTO=OFF
  ninja -C "$XENIOS_BUILD" -j3 xenia-gpu xenia-gpu-metal \
    obj/iOS/lib{xenia-ui-metal,xenia-ui,xenia-base,spirv2air,airbc,mtlb,glslang-spirv,fmt,snappy,xxhash,zlib-ng}.a
  (cd "$port" && bash -eo pipefail metal-driver/build-ios.sh)
}
verify() {
  for m in rexbase rexppc rexapp rexkernel rexxam rexxbdm SDL3.0 rexgpu-xenos-vulkan \
      rexfilesystem rexhid rexapu rexui rexgpu rexapu-sdl3 rexhid-sdl3 rexui-sdl3; do
    xcrun lipo "$lib/lib$m.dylib" -verify_arch arm64
  done
  if [[ "${DRIVER:-metal}" == metal ]]; then
    xcrun lipo "$port/local/xenios-gpu/ios/librexgpu-xenos-metal.dylib" -verify_arch arm64
  fi
  echo "ARM64 libraries verified for ${DRIVER:-metal}"
}
case "${1:-}" in
  prepare|runtime|metal|verify) "$1" ;;
  *) echo 'Expected prepare, runtime, metal or verify'; exit 2 ;;
esac
