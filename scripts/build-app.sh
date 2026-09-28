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
if [[ ! -f Assets/NoteMark.icns ]]; then
    zsh scripts/build-icon.sh
fi

app="${PWD}/.build/NoteMark.app"
mkdir -p "${app}/Contents/MacOS"
mkdir -p "${app}/Contents/Resources"
cp .build/release/NoteMark "${app}/Contents/MacOS/NoteMark"
cp Resources/Info.plist "${app}/Contents/Info.plist"
cp -R Resources/en.lproj Resources/zh-Hans.lproj "${app}/Contents/Resources/"
cp Assets/NoteMark.icns "${app}/Contents/Resources/NoteMark.icns"

identity="${NOTEMARK_CODESIGN_IDENTITY:-}"
if [[ -z "${identity}" ]]; then
    identity="$(python3 - <<'PY'
import re
import subprocess

result = subprocess.run(
    ["security", "find-identity", "-v", "-p", "codesigning"],
    capture_output=True, text=True
)
matches = re.findall(r"\b[A-F0-9]{40}\b", result.stdout)
print(matches[0] if len(matches) == 1 else "")
PY
)"
fi

if [[ -n "${identity}" ]]; then
    codesign --force --sign "${identity}" "${app}"
else
    codesign --force --sign - "${app}"
    print -u2 "Warning: no stable code-signing identity found; macOS may require Accessibility permission again after a rebuild."
fi
print "Built ${app}"
