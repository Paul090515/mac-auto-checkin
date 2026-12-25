#!/bin/sh
set -eu

script_dir="$(cd "$(dirname "$0")" && pwd -P)"
package_dir="$(cd "$script_dir/.." && pwd -P)"

if test "$#" -ne 1; then
    echo "Usage: build-discovery.sh EMPTY-OUTPUT-DIRECTORY" >&2
    exit 2
fi

requested_out="$1"
case "$requested_out" in
    /*) ;;
    *) requested_out="$(pwd -P)/$requested_out" ;;
esac
test -d "$requested_out" && test ! -L "$requested_out" || {
    echo "Output directory must already exist and must not be a symlink." >&2
    exit 2
}
out="$(cd "$requested_out" && pwd -P)"
case "$out/" in
    "$package_dir/"*)
        echo "Output must be outside the skill package." >&2
        exit 2
        ;;
esac
if test -n "$(/usr/bin/find "$out" -mindepth 1 -maxdepth 1 -print -quit)"; then
    echo "Output directory must be empty." >&2
    exit 2
fi

tmpdir="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/mac-auto-checkin.XXXXXXXX")"
app="$out/签到助手.app"
keep_app=0
cleanup() {
    code=$?
    trap - EXIT HUP INT TERM
    if test "$keep_app" -ne 1; then
        /bin/rm -rf "$app"
    fi
    /bin/rm -rf "$tmpdir"
    exit "$code"
}
trap cleanup EXIT HUP INT TERM

native="$package_dir/scripts/native"
mkdir -p "$app/Contents/MacOS"
PACKAGE_INFO="$app/Contents/Info.plist" /usr/bin/python3 -I -B - <<'PYTHON'
from pathlib import Path
import os
import plistlib

metadata = {
    "CFBundleIdentifier": "local.dailycheckin.helper",
    "CFBundleName": "签到助手",
    "CFBundleDisplayName": "签到助手",
    "CFBundlePackageType": "APPL",
    "CFBundleExecutable": "DailyCheckin",
    "CFBundleShortVersionString": "2.1.0",
    "CFBundleVersion": "10",
    "LSMinimumSystemVersion": "13.0",
    "LSUIElement": True,
    "NSHighResolutionCapable": True,
    "CFBundleDevelopmentRegion": "zh_CN",
    "NSAccessibilityUsageDescription":
        "仅读取你自行打开的其他应用当前窗口中的免费签到入口，供你查看。不会启动应用或点击签到。",
}
Path(os.environ["PACKAGE_INFO"]).write_bytes(plistlib.dumps(metadata, sort_keys=True))
PYTHON
mkdir -p "$tmpdir/modules"
export CLANG_MODULE_CACHE_PATH="$tmpdir/modules"
/usr/bin/swiftc -warnings-as-errors -parse-as-library -O \
    -module-cache-path "$tmpdir/modules" \
    "$native/Rules.swift" "$native/ReadOnlyAX.swift" "$native/RewardLabels.swift" \
    "$native/Rewards.swift" "$native/RewardAccess.swift" "$native/Menu.swift" "$native/Assistant.swift" \
    -o "$app/Contents/MacOS/DailyCheckin"
/usr/bin/codesign -s - --force --identifier local.dailycheckin.helper "$app"
/usr/bin/python3 -I -B "$package_dir/scripts/verify_discovery.py" "$app"
keep_app=1
echo "Built $app"
