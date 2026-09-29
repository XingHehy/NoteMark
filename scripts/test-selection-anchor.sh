#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
mkdir -p .build/tests .build/clang-cache
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    -module-cache-path .build/clang-cache \
    Sources/NoteMark/AI/SelectionResultAnchor.swift \
    Tests/SelectionResultAnchorSmoke.swift \
    -o .build/tests/selection-anchor-smoke
.build/tests/selection-anchor-smoke
