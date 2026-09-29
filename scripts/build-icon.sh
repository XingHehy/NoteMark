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
    # Some macOS builds reject even an iconset extracted from a valid icns.
    # Reuse the previously generated icon only when it is newer than the SVG.
    if [[ ! -f Assets/NoteMark.icns || Assets/NoteMark.icns -ot "${source_svg}" ]]; then
        print -u2 "iconutil failed and no current NoteMark.icns is available"
        exit 1
    fi
    print -u2 "iconutil rejected the iconset; reusing the current NoteMark.icns"
fi
print "Built ${PWD}/Assets/NoteMark.icns"
