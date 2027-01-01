#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
umask 077
mkdir -p .build/c01 .build/ModuleCache
out=$(mktemp -d "$PWD/.build/c01/run.XXXXXXXX")
echo "$out"
swiftc -module-cache-path .build/ModuleCache -suppress-warnings Sources/{Core,Cloud,Credentials}.swift Tests/CredentialFlow.swift -o "$out/flow"
"$out/flow"
for version in A B; do
    swiftc -module-cache-path .build/ModuleCache -suppress-warnings -D CREDENTIAL_TEST -D "BUILD_$version" Sources/{Core,Cloud,Credentials}.swift Tests/CredentialChecks.swift -o "$out/check$version"
    codesign -s - --force --identifier studio.xianyue.wingtype.c01test "$out/check$version"
done
"$out/checkA" > "$out/result.log" || { cat "$out/result.log"; exit 1; }
cat "$out/result.log"
grep -q '^cleanup 0$' "$out/result.log"
