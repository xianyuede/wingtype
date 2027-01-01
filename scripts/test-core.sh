#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache
swiftc -module-cache-path .build/ModuleCache Sources/{Core,WordBackup,Cloud,Target,ModifierTap}.swift Tests/main.swift -o .build/core-tests
.build/core-tests
