#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .build
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  -module-cache-path .build/clang-cache \
  Sources/NoteMark/App/Localization.swift \
  Sources/NoteMark/AI/AIKeychainNotice.swift \
  Sources/NoteMark/AI/AIProviderStore.swift \
  Sources/NoteMark/AI/AIRequestConfiguration.swift \
  Tests/AIConfigurationSmoke.swift \
  -o .build/ai-config-smoke
.build/ai-config-smoke
