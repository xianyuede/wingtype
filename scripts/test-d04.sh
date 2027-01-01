#!/bin/bash
# Audit a local pack, including what survives an archive round trip.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:?Path to a release-profile app}
mkdir -p .build/d04
out=$(mktemp -d "$PWD/.build/d04/archive.XXXXXXXX")
profile=release
case "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" in
  studio.xianyue.wingtype.updatelab.*) profile=test ;;
esac
check(){ bash scripts/check-resources.sh "$1" "$profile"; }
check "$app"
ditto -c -k --keepParent "$app" "$out/app.zip"
ditto -x -k "$out/app.zip" "$out/extracted"
copy="$out/extracted/WingType.app"
check "$copy"
# check-resources already validated Sparkle and the executable's exact external links.
if [[ ! -d "$copy/Contents/Frameworks/Sparkle.framework" ]] && otool -L "$copy/Contents/MacOS/WingType" | tail -n +2 | grep -Ev '^[[:space:]]+(/System/Library/|/usr/lib/)'; then
  echo "Unexpected library; verify dependency license." >&2
  exit 1
fi
for name in Check.pcm preview.mp3 .hidden unexpected.py weights.safetensors extra.dat; do
  path="$out/$name.app"
  ditto "$copy" "$path"
  printf 'fixture' > "$path/Contents/Resources/$name"
  status=0
  check "$path" >"$out/$name.log" 2>&1 || status=$?
  [[ "$status" == 3 ]] && grep -Fq "Resources/$name" "$out/$name.log" || { cat "$out/$name.log"; exit 1; }
done
echo "PASS D04: ZIP, system links, rejected PCM, MP3, hidden file, script, model weights and undeclared resource"
echo "$out"
