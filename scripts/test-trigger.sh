#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
mkdir -p .build/clang-cache
export CLANG_MODULE_CACHE_PATH="${PWD}/.build/clang-cache"
sdk="$(xcrun --show-sdk-path)"
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi

swiftc -sdk "${sdk}" -target arm64-apple-macos14.0 \
    Sources/NoteMark/Accessibility/AXHelpers.swift \
    Sources/NoteMark/Accessibility/NotesTableSelection.swift \
    Sources/NoteMark/Accessibility/EditingContext.swift \
    Sources/NoteMark/Formatting/FormattingCommand.swift \
    Sources/NoteMark/Markdown/MarkdownTrigger.swift \
    Sources/NoteMark/Markdown/MarkdownTriggerEngine.swift \
    Sources/NoteMark/Markdown/InlineMarkdownTrigger.swift \
    Sources/NoteMark/Markdown/InlineMarkdownEngine.swift \
    Tests/TriggerSmoke.swift \
    -o .build/trigger-smoke
.build/trigger-smoke
