#!/bin/sh
set -eu
umask 077
if test "$#" -ne 1 || ! test -d "$1" || test -L "$1"; then
    echo "Usage: build-claim.sh EMPTY-OUTPUT-DIRECTORY" >&2
    exit 2
fi
out="$(cd "$1" && pwd -P)"
cd "$(dirname "$0")"
case "$out/" in "$(cd .. && pwd -P)/"*) echo 'Select a directory outside this skill.' >&2; exit 2;; esac
test -z "$(/usr/bin/find "$out" -mindepth 1 -maxdepth 1 -print -quit)" || { echo "Output is not empty" >&2; exit 2; }
tmpdir="$(/usr/bin/mktemp -d /private/tmp/mac-checkin-build.XXXXXXXX)"
trap '/bin/rm -rf "$tmpdir"' EXIT
/usr/bin/swiftc -parse-as-library -O -warnings-as-errors -module-cache-path "$tmpdir" \
    native/Rules.swift native/ReadOnlyAX.swift native/Access.swift native/EntryTrace.swift \
    native/Ledger.swift native/Engine.swift native/Statement.swift native/StatementNavigation.swift \
    native/StatementParser.swift native/Claim.swift -o "$out/mac-checkin"
/usr/bin/install -m 600 guard.py "$out/guard.py"
/usr/bin/codesign -s - --force --identifier local.mac-auto-checkin.claim "$out/mac-checkin"
/usr/bin/codesign --verify --strict "$out/mac-checkin"
echo "Built $out/mac-checkin"
