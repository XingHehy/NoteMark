#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
source_image="${PWD}/Assets/NoteMark-icon.png"
iconset="${PWD}/.build/NoteMark.iconset"
mkdir -p "${iconset}"

sdk="${SDKROOT:-$(xcrun --show-sdk-path)}"
clang -fobjc-arc -isysroot "${sdk}" -mmacosx-version-min=14.0 \
    -framework AppKit scripts/IconRasterizer.m -o .build/icon-rasterizer
.build/icon-rasterizer "${source_image}" "${iconset}"

iconutil -c icns "${iconset}" -o Assets/NoteMark.icns
print "Built ${PWD}/Assets/NoteMark.icns"
