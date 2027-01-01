#!/bin/bash
# Run only the isolated fixture. Never launch the installed or release app.
set -euo pipefail
cd "$(dirname "$0")/.."

for suite in core d01 d03; do
  echo "==> scripts/test-$suite.sh"
  bash "scripts/test-$suite.sh"
done

echo '==> Build the test app and check the archive'
bash scripts/build.sh test
app="$PWD/.build/wingtype-fixture/WingType.app"
id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
[[ "$id" == studio.xianyue.wingtype.fixture ]] || {
  echo "Unexpected test app identity: $id" >&2
  exit 1
}
bash scripts/test-d04.sh "$app"
echo '==> Run isolated preferences, speech replays and dictation regressions'
bin="$app/Contents/MacOS/WingType"
unset QV_PAGES QV_EDIT_CHECK QV_SETTINGS_CHECK QV_C01_CHECK QV_REPLAY_CHECK
QV_OFFLINE_RUN=$(uuidgen)
export QV_OFFLINE_RUN
export NSUnbufferedIO=YES
# A normal early exit (e.g. an app quit) must not count as a test pass.
run_fixture() {
  local output
  output=$(env "$1" "$bin") || { printf '%s\n' "$output"; return 1; }
  printf '%s\n' "$output"
  grep -Fqx "$2" <<< "$output" || { echo "Incomplete test: $1" >&2; return 1; }
}
run_fixture QV_SETTINGS_CHECK=write "OK isolated settings write"
run_fixture QV_SETTINGS_CHECK=read "OK isolated settings read"
run_fixture QV_REPLAY_CHECK=1 "PASS 32 offline speech replays"
run_fixture QV_C01_CHECK=1 "PASS dictation fixture"
echo 'PASS: offline tests, simulated dictation, isolated build and archive checks'
