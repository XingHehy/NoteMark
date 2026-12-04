#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  -module-cache-path .build/clang-cache \
  Sources/NoteMark/Accessibility/AXHelpers.swift \
  Sources/NoteMark/Accessibility/NotesTableSelection.swift \
  Sources/NoteMark/Accessibility/EditingContext.swift \
  Sources/NoteMark/UI/NotesOutline.swift \
  Sources/NoteMark/UI/NotesDocumentActions.swift \
  Tests/OutlineSmoke.swift \
  -o .build/outline-smoke
.build/outline-smoke
