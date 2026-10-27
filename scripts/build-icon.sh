#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source_svg="${PWD}/Assets/NoteMark-icon.svg"
iconset="${PWD}/.build/NoteMark.iconset"
mkdir -p "${iconset}"
python3 scripts/make-menu-icon.py "${source_svg}" .build/NoteMark-menu.svg

sdk="${SDKROOT:-$(xcrun --show-sdk-path)}"
clang -fobjc-arc -isysroot "${sdk}" -mmacosx-version-min=14.0 \
    -framework AppKit scripts/IconRasterizer.m -o .build/icon-rasterizer
.build/icon-rasterizer "${source_svg}" Assets/NoteMark-icon.png "${iconset}" \
    .build/NoteMark-menu.svg Assets/NoteMark-menu.png

if ! iconutil -c icns "${iconset}" -o Assets/NoteMark.icns; then
    # Some macOS builds reject valid iconsets. Pack the newly rendered PNGs
    # directly so a build can never silently retain an older icon.
    python3 scripts/make-icns.py "${iconset}" Assets/NoteMark.icns
    print -u2 "iconutil rejected the iconset; packed the current PNG representations"
fi
print "Built ${PWD}/Assets/NoteMark.icns"
