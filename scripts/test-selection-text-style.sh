#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build/tests .build/clang-cache
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    -module-cache-path .build/clang-cache -o .build/tests/selection-text-style \
    Sources/NoteMark/Accessibility/AXHelpers.swift \
    Sources/NoteMark/Formatting/FormattingCommand.swift \
    Sources/NoteMark/Formatting/NotesHighlightAction.swift \
    Sources/NoteMark/Formatting/SelectionFormattingShortcut.swift \
    Sources/NoteMark/Formatting/SelectionFormatState.swift \
    Sources/NoteMark/Formatting/SelectionItalicStyle.swift \
    Sources/NoteMark/UI/SelectionPaletteConfiguration.swift \
    Tests/SelectionTextStyleSmoke.swift
.build/tests/selection-text-style
