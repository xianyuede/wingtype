#!/bin/bash
# Select exactly one Developer ID Application identity for the requested team.
set -euo pipefail
block() { echo "BLOCK: $*" >&2; exit 3; }
[[ "${QV_TEAM_ID:-}" =~ ^[A-Z0-9]{10}$ ]] || block 'Set QV_TEAM_ID for signing.'
wanted=${QV_SIGN_IDENTITY:-}
[[ -z "$wanted" || "$wanted" =~ ^[A-Fa-f0-9]{40}$ ]] || block 'Use a certificate SHA-1 fingerprint for QV_SIGN_IDENTITY.'
identities=$(/usr/bin/security find-identity -v -p codesigning) || block "Cannot list signing identities."
matches=$(awk -v team="$QV_TEAM_ID" -v wanted="$wanted" '
    /"Developer ID Application: / && $NF == "(" team ")\"" && (!length(wanted) || toupper(wanted)==$2) { print $2 }
' <<<"$identities")
[[ "$matches" =~ ^[A-F0-9]{40}$ ]] || block 'Expected one valid Developer ID Application for this team. For renewals select its SHA-1 fingerprint explicitly.'
printf '%s\n' "$matches"
