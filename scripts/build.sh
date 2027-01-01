#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache
sparkle=""
profile=${1:-development}
case "${1:-}" in
  release)
    if [[ "${QV_FIRST_RELEASE:-0}" == 1 ]]; then
      [[ -z "${QV_PREVIOUS_APP:-}" ]] || { echo "Conflicting release baselines." >&2; exit 3; }
    elif [[ ! -d "${QV_PREVIOUS_APP:-}" ]]; then
      echo "BLOCK: provide QV_PREVIOUS_APP for upgrades. Only the initial signed baseline can use QV_FIRST_RELEASE=1." >&2
      exit 3
    fi
    sparkle=$(python3 scripts/sparkle.py prepare release)
    identity=$(bash scripts/release-identity.sh)
    if [[ -n "${QV_PREVIOUS_APP:-}" ]]; then
      scripts/verify-upgrade.sh --release "$QV_PREVIOUS_APP" "$QV_PREVIOUS_APP"
      old_plist="$QV_PREVIOUS_APP/Contents/Info.plist"
      if plutil -extract SUPublicEDKey raw "$old_plist" >/dev/null 2>&1; then
        [[ "$(plutil -extract SUPublicEDKey raw "$old_plist")" == "$(cat scripts/update-public-key.txt)" ]] || {
          echo 'BLOCK: update key changed. Plan key rotation separately.' >&2
          exit 3
        }
      fi
      prior=$(plutil -extract CFBundleVersion raw "$QV_PREVIOUS_APP/Contents/Info.plist")
      current=$(plutil -extract CFBundleVersion raw Info.plist)
      [[ "$prior" =~ ^[1-9][0-9]*$ && "$current" =~ ^[1-9][0-9]*$ && "$current" -gt "$prior" ]] || {
        echo 'BLOCK: increase CFBundleVersion before an update.' >&2; exit 3
      }
    fi
    ;;
  update-test)
    [[ "${WT_TEST_ID:-}" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]] || exit 3
    profile=test
    identity=-
    sparkle=$(python3 scripts/sparkle.py prepare test)
    ;;
  ""|test) ;;
  *) echo "Usage: $0 [test|update-test|release]" >&2; exit 2 ;;
esac
flags=()
if [[ -n "$sparkle" ]]; then
  flags+=(-D WINGTYPE_UPDATES -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
fi
base_id=studio.xianyue.wingtype
[[ "$(plutil -extract CFBundleIdentifier raw Info.plist)" == "$base_id" ]] || {
  echo "BLOCK: unexpected WingType release identity." >&2
  exit 3
}
# Keep development preferences and secrets separate from distributed builds.
case "${1:-}" in
  release) out=${QV_OUTPUT:-dist}; bundle_id=$base_id; label=WingType; flags+=(-D PUBLIC_RELEASE) ;;
  update-test) out=".build/update-$WT_TEST_ID"; bundle_id="$base_id.updatelab.$WT_TEST_ID"; label="WingType Test"; flags+=(-D FIXTURE Tests/Fixture.swift Tests/SpeechReplay.swift) ;;
  test) out=.build/wingtype-fixture; bundle_id=$base_id.fixture; label="WingType Test"; flags+=(-D FIXTURE Tests/Fixture.swift Tests/SpeechReplay.swift) ;;
  *) out=${QV_OUTPUT:-.build/development}; bundle_id=$base_id.dev; label="WingType Dev" ;;
esac
mkdir -p "$out"
target="$out/WingType.app"
# A display-name change must not evade the upgrade check or create two
# installations with the same bundle identifier in the delivery folder.
if [[ "${1:-}" != test && ( -e "$out/QuickVoice.app" || -L "$out/QuickVoice.app" ) ]]; then
  echo "BLOCK: legacy QuickVoice.app in output directory. Preserve it and use an isolated QV_OUTPUT pending identity migration." >&2
  exit 3
fi
if [[ -e "$target" || -L "$target" ]]; then
  [[ "${1:-}" != release ]] || { echo "BLOCK: choose a new QV_OUTPUT for this release." >&2; exit 3; }
  [[ ! -L "$target" && "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == "$bundle_id" ]] || {
    echo "BLOCK: incompatible output identity. Preserve the existing app and use a new directory." >&2
    exit 3
  }
fi
stage=$(mktemp -d "$out/.wingtype-stage.XXXXXXXX")
app="$stage/WingType.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -target arm64-apple-macosx13.0 -module-cache-path .build/ModuleCache -O Sources/*.swift ${flags[@]+"${flags[@]}"} -o "$app/Contents/MacOS/WingType"
cp Info.plist "$app/Contents/"
for lang in zh-Hans en; do
  mkdir -p "$app/Contents/Resources/$lang.lproj"
  cp "Resources/$lang.lproj/InfoPlist.strings" "$app/Contents/Resources/$lang.lproj/"
done
plutil -replace CFBundleIdentifier -string "$bundle_id" "$app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$label" "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "$label" "$app/Contents/Info.plist"
brand=Resources/Brand/WingType
for asset in WingType.icns WingType-MenuBarTemplate{,@2x,@3x}.png; do
  cp "$brand/$asset" "$app/Contents/Resources/"
done
swift -module-cache-path .build/ModuleCache scripts/render-mark.swift "$brand/WingType-Mark.svg" "$app/Contents/Resources/WingType-Mark.png" "$app/Contents/Resources/WingType.icns"
if [[ -n "$sparkle" ]]; then
  python3 scripts/sparkle.py embed "$profile" "$app" "$sparkle" "${identity:--}"
fi
plutil -lint "$app/Contents/Info.plist"
if [[ "${1:-}" == release ]]; then
  codesign --force --sign "$identity" --options runtime --timestamp --entitlements scripts/WingType.entitlements "$app"
else
  codesign --force --sign - "$app"
fi
codesign -v --strict "$app"
bash scripts/check-resources.sh "$app" "$profile"
if [[ "${1:-}" == release ]]; then
  scripts/verify-upgrade.sh --release "${QV_PREVIOUS_APP:-$app}" "$app"
fi
if [[ -e "$target" || -L "$target" ]]; then
  if [[ "${1:-}" == test ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == "$bundle_id" ]] || {
      echo "BLOCK: expected an isolated test target." >&2
      exit 3
    }
  else
    if [[ "${1:-}" == release ]]; then
      echo "BLOCK: release output already exists. Use a new QV_OUTPUT directory." >&2
      exit 3
    fi
    if ! scripts/verify-upgrade.sh "$target" "$app"; then
      echo "已保留原应用。候选包位于 ${app}，勿直接覆盖。日常验证请用 ./scripts/build.sh test。" >&2
      exit 3
    fi
  fi
  mv "$target" "$stage/previous.backup"
  if ! mv "$app" "$target"; then
    mv "$stage/previous.backup" "$target"
    exit 1
  fi
else
  mv "$app" "$target"
  rmdir "$stage"
fi
echo "$target"
