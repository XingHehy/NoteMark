#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build/tests .build/clang-cache
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    -module-cache-path .build/clang-cache -o .build/tests/selection-text-style \
    Sources/NoteMark/Formatting/SelectionTextStyleTransform.swift Tests/SelectionTextStyleSmoke.swift
.build/tests/selection-text-style
