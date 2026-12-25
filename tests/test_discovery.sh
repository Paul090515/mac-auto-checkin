#!/bin/sh
set -eu
here="$(cd "$(dirname "$0")/.." && pwd -P)"
tmpdir="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/mac-auto-checkin-tests.XXXXXXXX")"
cleanup() {
    code=$?
    trap - EXIT HUP INT TERM
    /bin/rm -rf "$tmpdir"
    exit "$code"
}
trap cleanup EXIT HUP INT TERM
native="$here/scripts/native"
cache="$tmpdir/modules"
mkdir -p "$cache"
compile() {
    name="$1"
    shift
    /usr/bin/swiftc -warnings-as-errors -parse-as-library -module-cache-path "$cache" \
        "$@" "$here/tests/$name.swift" -o "$tmpdir/$name"
    "$tmpdir/$name"
}
compile RewardLabelsTests "$native/RewardLabels.swift"
compile DiscoveryTests "$native/Rules.swift" "$native/RewardLabels.swift" "$native/Rewards.swift"
