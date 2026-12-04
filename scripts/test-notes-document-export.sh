#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
mkdir -p .build/tests
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    -module-cache-path .build/clang-cache \
    -o .build/tests/notes-document-export-smoke \
    Sources/NoteMark/Accessibility/AXHelpers.swift \
    Sources/NoteMark/Accessibility/NotesTableSelection.swift \
    Sources/NoteMark/Accessibility/EditingContext.swift \
    Sources/NoteMark/UI/NotesOutline.swift \
    Sources/NoteMark/UI/NotesDocumentActions.swift \
    Tests/NotesDocumentExportSmoke.swift
.build/tests/notes-document-export-smoke .build/tests
