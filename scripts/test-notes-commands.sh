#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
mkdir -p .build/tests
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    -module-cache-path .build/clang-cache \
    -o .build/tests/notes-commands-smoke \
    Sources/NoteMark/Accessibility/AXHelpers.swift \
    Sources/NoteMark/Accessibility/NotesTableSelection.swift \
    Sources/NoteMark/Accessibility/EditingContext.swift \
    Sources/NoteMark/Markdown/SlashCommandEngine.swift \
    Sources/NoteMark/AI/NotesMention.swift \
    Tests/NotesCommandsSmoke.swift
.build/tests/notes-commands-smoke
