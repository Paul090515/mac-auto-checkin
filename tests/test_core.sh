#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out="$(/usr/bin/mktemp -d /private/tmp/mac-auto-checkin-core.XXXXXXXX)"
trap '/bin/rm -rf "$out"' EXIT
module_cache="$out/module-cache"
/bin/mkdir -m 700 "$module_cache"
native="scripts/native"
compile() {
    name="$1"
    entry="$2"
    shift 2
    /usr/bin/swiftc -warnings-as-errors -parse-as-library -module-cache-path "$module_cache" "$@" "tests/$entry.swift" -o "$out/$name"
    "$out/$name"
}
compile RulesTests RulesTests "$native/Rules.swift"
compile StatementParserTests StatementParserTests "$native/Rules.swift" "$native/StatementParser.swift"
compile StatementNavigationTests StatementNavigationTests \
    "$native/Rules.swift" "$native/EntryTrace.swift" "$native/StatementNavigation.swift" \
    "$native/StatementParser.swift" "$native/ReadOnlyAX.swift" "$native/Access.swift" \
    "$native/Ledger.swift" "$native/Engine.swift" "$native/Statement.swift"
core=(
    "$native/Rules.swift" "$native/EntryTrace.swift" "$native/StatementNavigation.swift"
    "$native/StatementParser.swift" "$native/ReadOnlyAX.swift" "$native/Access.swift"
    "$native/Ledger.swift" "$native/Engine.swift" "$native/Statement.swift"
)
compile EngineTests EngineTests "${core[@]}"
compile DoubaoFlowTests DoubaoFlowTests "${core[@]}"
compile SidebarTests SidebarTests "${core[@]}"
/usr/bin/swiftc -warnings-as-errors -parse-as-library -module-cache-path "$module_cache" -typecheck "${core[@]}"
echo "All isolated core tests passed"
