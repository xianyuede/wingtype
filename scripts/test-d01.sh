#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/d01 .build/ModuleCache
swiftc -module-cache-path .build/ModuleCache Sources/{Core,Cloud,Credentials,Polish,PolishGuard}.swift Tests/PolishChecks.swift Tests/LightEdits.swift -o .build/d01/polish-tests
.build/d01/polish-tests
