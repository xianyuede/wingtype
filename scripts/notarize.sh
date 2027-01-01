#!/bin/bash
# Submit only the signed disk image. Finishing a submission never uploads data.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
block(){ echo "BLOCK: $*" >&2; exit 3; }
[[ $# == 3 ]] || block 'Usage: bash scripts/notarize.sh submit|finish /path/to/WingType-version.dmg /path/to/receipts'
mode=$1
dmg=$2
receipts=$3
[[ "$mode" == submit || "$mode" == finish ]] || block 'Choose submit or finish.'
[[ "${QV_TEAM_ID:-}" =~ ^[A-Z0-9]{10}$ && -n "${QV_NOTARY_PROFILE:-}" ]] || block 'Set QV_TEAM_ID and QV_NOTARY_PROFILE.'
[[ "$dmg" = /* && -f "$dmg" && ! -L "$dmg" && "$receipts" = /* ]] || block 'Use absolute paths and a regular disk image.'
name=$(basename "$dmg" .dmg)
[[ "$name" =~ ^WingType-[0-9]+(\.[0-9]+){1,2}$ && "$dmg" = */"$name".dmg ]] || block 'Unexpected image name.'
src=$(dirname "$dmg")
out="$src/notarized"
[[ ! -e "$out" && ! -L "$out" ]] || block 'Output already exists. Preserve previous artifacts.'
[[ -f "$src/$name.zip" && ! -L "$src/$name.zip" ]] || block 'Missing companion ZIP.'
command -v jq >/dev/null || block 'jq is required.'
auth=(--keychain-profile "$QV_NOTARY_PROFILE")
verify_image(){
  codesign --verify --strict -R="identifier \"studio.xianyue.wingtype.dmg\" and anchor apple generic and certificate leaf[subject.OU] = \"$QV_TEAM_ID\"" "$1"
  hdiutil verify -quiet "$1"
}
verify_image "$dmg"
(cd "$src" && shasum -a 256 -c SHA256SUMS)
mkdir -p .build
work=$(mktemp -d "$PWD/.build/notary.XXXXXXXX")
mkdir "$work/result"
ditto -x -k "$src/$name.zip" "$work/zip"
app="$work/zip/WingType.app"
[[ "$name" == "WingType-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" ]] || block 'Version mismatch.'
bash scripts/verify-upgrade.sh --release "$app" "$app"
bash scripts/check-resources.sh "$app" release
receipt="$receipts/submission.json"
if [[ "$mode" == submit ]]; then
  mkdir "$receipts" || block 'Use a fresh receipt directory or finish the existing submission.'
  xcrun notarytool submit "$dmg" "${auth[@]}" --no-wait --output-format json >"$receipt"
  jq -er '.id' "$receipt"
  exit 0
fi
id=$(jq -er '.id' "$receipt")
[[ "$id" =~ ^[A-Fa-f0-9-]{36}$ ]] || block 'Invalid submission ID.'
log="$receipts/apple-log.json"
if [[ ! -s "$log" ]]; then
  xcrun notarytool wait "$id" "${auth[@]}" --timeout 20m --output-format json >"$work/wait.json"
  xcrun notarytool log "$id" "${auth[@]}" "$work/log.json"
  jq -e --arg id "$id" '.jobId == $id' "$work/log.json" >/dev/null || block 'Wrong receipt.'
  cp "$work/log.json" "$log"
fi
hash=$(shasum -a 256 "$dmg" | awk '{print $1}')
cdhash(){ codesign -dvvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
jq -e --arg id "$id" --arg sha "$hash" --arg app "$(cdhash "$app")" --arg disk "$(cdhash "$dmg")" '
  ($app | test("^[a-fA-F0-9]{40}$")) and ($disk | test("^[a-fA-F0-9]{40}$")) and
  .jobId == $id and .status == "Accepted" and .sha256 == $sha and
  any(.ticketContents[]; .cdhash == $app) and any(.ticketContents[]; .cdhash == $disk)
' "$log" >/dev/null || block 'Check the Apple log for acceptance, image digest and both signed identities.'
image="$work/result/$name.dmg"
cp "$dmg" "$image"
for item in "$image" "$app"; do
  xcrun stapler staple "$item"
  xcrun stapler validate "$item"
done
verify_image "$image"
spctl --assess --type open --context context:primary-signature --verbose=2 "$image"
ditto -c -k --keepParent "$app" "$work/result/$name.zip"
ditto -x -k "$work/result/$name.zip" "$work/reopened"
copy="$work/reopened/WingType.app"
bash scripts/verify-upgrade.sh --release "$app" "$copy"
bash scripts/check-resources.sh "$copy" release
xcrun stapler validate "$copy"
spctl --assess --type execute --verbose=2 "$copy"
if command -v syspolicy_check >/dev/null; then syspolicy_check distribution "$copy"; fi
(cd "$work/result" && shasum -a 256 "$name.dmg" "$name.zip" >SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mkdir "$out"
ditto "$work/result" "$out"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
echo "PASS: notarized DMG and ZIP with stapled app in $out"
