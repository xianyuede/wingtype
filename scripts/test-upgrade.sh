#!/bin/bash
# Takes copies or paths of signed historical artifacts. Never runs the app.
set -euo pipefail
cd "$(dirname "$0")/.."
old=$1
current=$2
mkdir -p .build
work=$(mktemp -d "$PWD/.build/upgrade.XXXXXXXX")
expect_block() {
    local code=0
    "$@" || code=$?
    [[ "$code" == 3 ]] || { echo "Expected an identity block, got $code" >&2; exit 1; }
}
scripts/verify-upgrade.sh "$current" "$current"
expect_block scripts/verify-upgrade.sh "$old" "$current"
expect_block scripts/verify-upgrade.sh --release "$current" "$current"
expect_block env QV_OUTPUT="$work" QV_FIRST_RELEASE=0 QV_PREVIOUS_APP= bash scripts/build.sh release
expect_block env QV_OUTPUT="$work" QV_FIRST_RELEASE=1 QV_PREVIOUS_APP="$old" bash scripts/build.sh release
binary=$(plutil -extract CFBundleExecutable raw "$current/Contents/Info.plist")
ditto "$current" "$work/QuickVoice.app"
expect_block env QV_SIGN_IDENTITY=- QV_OUTPUT="$work" bash scripts/build.sh
scripts/verify-upgrade.sh "$current" "$work/QuickVoice.app"
cmp "$current/Contents/MacOS/$binary" "$work/QuickVoice.app/Contents/MacOS/$binary"
[[ ! -e "$work/WingType.app" ]]
mkdir "$work/renamed"
ditto "$current" "$work/renamed/WingType.app"
expect_block env QV_SIGN_IDENTITY=- QV_OUTPUT="$work/renamed" bash scripts/build.sh
scripts/verify-upgrade.sh "$current" "$work/renamed/WingType.app"
cmp "$current/Contents/MacOS/$binary" "$work/renamed/WingType.app/Contents/MacOS/$binary"
echo "PASS: refused incompatible upgrade; original copy intact."
