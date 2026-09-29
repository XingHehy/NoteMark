#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
cache="${PWD}/.build/cache"
mkdir -p "${cache}" "${PWD}/.build/clang-cache"
export CLANG_MODULE_CACHE_PATH="${PWD}/.build/clang-cache"
# The macOS 27 SDK bundled with some Command Line Tools builds can be newer
# than their Swift compiler. An older installed SDK is sufficient for macOS 14+.
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
swift build --disable-sandbox --cache-path "${cache}" -c release --product NoteMark
zsh scripts/build-icon.sh

app="${PWD}/.build/NoteMark.app"
mkdir -p "${app}/Contents/MacOS"
mkdir -p "${app}/Contents/Resources"
cp .build/release/NoteMark "${app}/Contents/MacOS/NoteMark"
cp Resources/Info.plist "${app}/Contents/Info.plist"
cp -R Resources/en.lproj Resources/zh-Hans.lproj "${app}/Contents/Resources/"
cp Assets/NoteMark.icns "${app}/Contents/Resources/NoteMark.icns"
cp Assets/NoteMark-menu.png "${app}/Contents/Resources/NoteMark-menu.png"
cp Assets/github-mark.svg "${app}/Contents/Resources/github-mark.svg"

identity="${NOTEMARK_CODESIGN_IDENTITY:-NoteMark Local Development}"
codesign --force --sign "${identity}" "${app}"
print "Built ${app}"
