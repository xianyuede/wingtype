#!/bin/bash
# D04. Default to the strict release profile for standalone audits.
set -euo pipefail
app=${1:?Usage: check-resources.sh WingType.app [release|development|test]}
profile=${2:-release}
root=$(cd "$(dirname "$0")/.." && pwd)
block(){ echo "BLOCK D04: $*" >&2; exit 3; }
case "$profile" in release|development|test) ;; *) block "Unknown profile";; esac
[[ -d "$app" && ! -L "$app" ]] || block "Expected a real app directory"
(cd "$root" && shasum -a 256 -c scripts/brand.sha256 >/dev/null) || block "Review changed brand assets"
updates=0
plist="$app/Contents/Info.plist"
if [[ -e "$app/Contents/Frameworks" ]] || plutil -extract SUFeedURL raw "$plist" >/dev/null 2>&1; then
  updates=1
  [[ ! -L "$app/Contents" && ! -L "$app/Contents/Frameworks" && ! -L "$app/Contents/Resources" ]] || block "Linked app directory"
  python3 "$root/scripts/sparkle.py" audit "$profile" "$app" || block "Sparkle audit failed"
elif [[ "$profile" == release && "$(plutil -extract CFBundleIdentifier raw "$plist")" == studio.xianyue.wingtype &&
        "$(plutil -extract CFBundleVersion raw "$plist")" -ge 37 ]]; then
  block "Missing update framework"
fi
shopt -s dotglob nullglob
inspect_dir(){
  local file name
  for file in "$1"/*; do
    name=${file#"$app"/}
    [[ ! -L "$file" ]] || block "Symlink: $name"
    if [[ -d "$file" ]]; then
      case "$name" in
        Contents/Frameworks) (( updates )) || block "Unexpected frameworks";;
        Contents/Frameworks/Sparkle.framework) (( updates )) || block "Unexpected framework"; continue;;
        Contents|Contents/MacOS|Contents/_CodeSignature|Contents/Resources|Contents/Resources/en.lproj|Contents/Resources/zh-Hans.lproj) ;;
        *) block "Unexpected folder: $name";;
      esac
      inspect_dir "$file"
      continue
    fi
    [[ -f "$file" ]] || block "Not a regular file: $name"
    case "$name" in
      Contents/Info.plist|Contents/MacOS/WingType|Contents/_CodeSignature/CodeResources) ;;
      Contents/CodeResources)
        # The optional notarization ticket is separate from the signature's resource seal.
        [[ "$profile" == release && -s "$file" && ! -x "$file" ]] || block "Unexpected ticket: $name"
        xcrun stapler validate "$app" || block "Invalid notarization ticket: $name";;
      Contents/Resources/Sparkle-LICENSE.txt) (( updates )) || block "Unexpected notice";;
      Contents/Resources/WingType-Mark.png) ;;
      Contents/Resources/WingType.icns|Contents/Resources/WingType-MenuBarTemplate.png|Contents/Resources/WingType-MenuBarTemplate@2x.png|Contents/Resources/WingType-MenuBarTemplate@3x.png)
        cmp -s "$file" "$root/Resources/Brand/WingType/${name##*/}" || block "Unexpected asset contents: $name";;
      Contents/Resources/en.lproj/InfoPlist.strings|Contents/Resources/zh-Hans.lproj/InfoPlist.strings)
        cmp -s "$file" "$root/${name#Contents/}" || block "Unexpected translation: $name";;
      *) block "Unexpected file: $name";;
    esac
  done
}
inspect_dir "$app"
for name in WingType.icns WingType-Mark.png WingType-MenuBarTemplate{,@2x,@3x}.png {en,zh-Hans}.lproj/InfoPlist.strings; do
  [[ -s "$app/Contents/Resources/$name" ]] || block "Missing $name"
done
codesign --verify --deep --strict "$app" || block "Signature mismatch"
echo "PASS D04: $profile bundle contents and signature"

