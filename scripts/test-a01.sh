#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
umask 077
mkdir -p .build/a01 .build/ModuleCache
out=$(mktemp -d "$PWD/.build/a01/run.XXXXXXXX")
echo "$out"
for version in A B; do
    swiftc -module-cache-path .build/ModuleCache -suppress-warnings -D "BUILD_$version" Tests/KeychainProbe.swift -o "$out/Probe$version"
    codesign -s - --force --identifier studio.xianyue.wingtype.a01test "$out/Probe$version"
    codesign -d -r- "$out/Probe$version" 2>&1 | grep designated
done
"$out/ProbeA" > "$out/result.log" || { cat "$out/result.log"; exit 1; }
cat "$out/result.log"
grep -q '^temporary-keychain-cleanup=0$' "$out/result.log"
