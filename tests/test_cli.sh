#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp="$(/usr/bin/mktemp -d /private/tmp/checkin-cli.XXXXXXXX)"
trap '/bin/rm -rf "$tmp"' EXIT
/bin/sh scripts/build-claim.sh "$tmp"
tool="$tmp/mac-checkin"
"$tool" --help
reject() {
    code=0
    "$tool" "$@" >/dev/null || code=$?
    test "$code" = 2 || { echo "Unexpected CLI exit $code" >&2; exit 1; }
}
reject
reject workbuddy --on-open
reject workbuddy --once --verify-receipt
reject other --once --confirm-free-claim
reject doubao --once --confirm-free-claim --unknown
unset MAC_CHECKIN_DOUBAO_NAME
reject doubao --once --confirm-free-claim
if /bin/sh scripts/build-claim.sh "$tmp" 2>/dev/null; then exit 1; fi
echo "CLI rejected missing authorization, invalid arguments, missing display name and nonempty destinations."
