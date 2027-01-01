#!/bin/bash
# Create local, signed artifacts only. No upload, notarization or installation.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $# == 2 ]] || { echo "Usage: bash scripts/package.sh /path/WingType.app /new/output" >&2; exit 2; }
app=$1
out=$2
block(){ echo "BLOCK: $*" >&2; exit 3; }
[[ "$app" = /*/WingType.app && "$out" = /* && ! -e "$out" && ! -L "$out" ]] || block "Use absolute paths and a fresh output directory."
identity=$(bash scripts/release-identity.sh)
bash scripts/verify-upgrade.sh --release "$app" "$app"
bash scripts/check-resources.sh "$app" release
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || block "Invalid version."
name="WingType-$version"
mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
mkdir "$work/disk" "$work/result"
ditto "$app" "$work/disk/WingType.app"
ln -s /Applications "$work/disk/Applications"
dmg="$work/result/$name.dmg"
hdiutil create -quiet -fs HFS+ -format UDZO -volname WingType -srcfolder "$work/disk" "$dmg"
codesign --sign "$identity" --timestamp --identifier studio.xianyue.wingtype.dmg "$dmg"
codesign --verify --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$QV_TEAM_ID\"" "$dmg"
metadata=$(codesign -dvv "$dmg" 2>&1)
grep -q '^Timestamp=' <<<"$metadata" || block "DMG requires a secure timestamp."
hdiutil verify -quiet "$dmg"
ditto -c -k --keepParent "$app" "$work/result/$name.zip"
ditto -x -k "$work/result/$name.zip" "$work/unpacked"
bash scripts/verify-upgrade.sh --release "$app" "$work/unpacked/WingType.app"
bash scripts/check-resources.sh "$work/unpacked/WingType.app" release
# Compare the links themselves. BSD diff follows framework aliases repeatedly.
python3 -B - "$app" "$work/unpacked/WingType.app" <<'PYTHON'
from pathlib import Path
import filecmp, sys
sys.path.insert(0, "scripts")
from sparkle import inventory
original, extracted = (Path(path).resolve(strict=True) for path in sys.argv[1:])
items = inventory(original)
if items != inventory(extracted):
    sys.exit("BLOCK: archive paths, symlink targets or executable permissions changed")
for name, kind in items.items():
    if kind[0] == "file" and not filecmp.cmp(original/name, extracted/name, shallow=False):
        sys.exit("BLOCK: archive contents changed: " + name)
print("PASS archive contents and links:", len(items), "entries")
PYTHON
mkdir "$out"
mv "$work/result/$name.zip" "$dmg" "$out/"
(cd "$out" && shasum -a 256 "$name.dmg" "$name.zip" > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
echo "Signed package only. Not notarized. $out"
