#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/d03 .build/ModuleCache
swiftc -module-cache-path .build/ModuleCache Sources/{Core,Cloud,Credentials,Polish,PolishGuard}.swift Tests/PolishExamples.swift -o .build/d03/polish-examples
.build/d03/polish-examples
