#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build/clang-cache
export CLANG_MODULE_CACHE_PATH="${PWD}/.build/clang-cache"
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
    Sources/NoteMark/AI/OpenAIStreamDecoder.swift \
    Sources/NoteMark/AI/DirectHTTPTransport.swift \
    Tests/AIStreamSmoke.swift -o .build/ai-stream-smoke
.build/ai-stream-smoke
