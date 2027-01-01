#!/bin/bash
# Verify the exact designated requirement of the installed app against
# the replacement. This is a prerequisite, not a test of the user's TCC state.
set -euo pipefail
export LC_ALL=C
release=0
if [[ "${1:-}" == "--release" ]]; then release=1; shift; fi
if [[ $# -ne 2 ]]; then
    echo "Usage: $0 [--release] installed.app candidate.app" >&2
    exit 2
fi
old=$1
new=$2
block() { echo "BLOCK: $*" >&2; exit 3; }
inspect() {
    local app=$1 details bid signed team entitlements
    /usr/bin/codesign --verify --strict --deep "$app" || block "Invalid signature: $app"
    bid=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") || block "Missing Bundle ID"
    details=$(/usr/bin/codesign -dvv "$app" 2>&1) || block "No signing metadata"
    signed=$(sed -n 's/^Identifier=//p' <<<"$details")
    team=$(sed -n 's/^TeamIdentifier=//p' <<<"$details")
    [[ -n "$bid" && "$bid" == "$signed" ]] || block "Bundle and signing identifiers differ: $app"
    if ((release)); then
        [[ "$bid" == studio.xianyue.wingtype ]] || block "Unexpected release Bundle ID: $app"
        [[ -n "$team" && "$team" != "not set" ]] || block "Missing Team ID: $app"
        [[ -z "${QV_TEAM_ID:-}" || "$team" == "$QV_TEAM_ID" ]] || block "Unexpected signing team: $app"
        grep -q '^Timestamp=' <<<"$details" || block "Secure timestamp required"
        grep -Eq '^CodeDirectory .*flags=.*runtime' <<<"$details" || block "Hardened Runtime required"
        entitlements=$(/usr/bin/codesign -d --entitlements - --xml "$app" 2>/dev/null) || block "Missing entitlements"
        [[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.device.audio-input' /dev/stdin <<<"$entitlements" 2>/dev/null || true)" == true ]] || block "Missing audio input entitlement"
        grep -q '^Authority=Developer ID Application:' <<<"$details" || block "Developer ID Application required"
        /usr/bin/codesign --verify -R='anchor apple generic' "$app" || block "Untrusted certificate chain"
    fi
    printf '%s|%s\n' "$bid" "$team"
}
old_identity=$(inspect "$old")
new_identity=$(inspect "$new")
[[ "$old_identity" == "$new_identity" ]] || block "Bundle ID or Team ID changed ($old_identity -> $new_identity)"
matches() {
    local from=$1 to=$2 req
    req=$(/usr/bin/codesign -d -r- "$from" 2>&1 | sed -n 's/^#* *designated => //p')
    [[ -n "$req" ]] || block "Missing designated requirement: $from"
    /usr/bin/codesign --verify --strict -R="$req" "$to" ||
        block "Identity discontinuity: $to does not satisfy the designated requirement of $from. Do not overwrite or reset permissions."
}
matches "$old" "$new"
matches "$new" "$old"
echo "PASS: matching bundle, team and mutual code requirements ($new_identity). Verify real permission retention separately."
