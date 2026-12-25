#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
/usr/bin/python3 -I -B tests/test_guard.py
/usr/bin/python3 -I -B tests/test_status.py
/bin/bash tests/test_core.sh
/bin/sh tests/test_discovery.sh
/bin/sh tests/test_cli.sh
out="$(/usr/bin/mktemp -d /private/tmp/checkin-discovery.XXXXXXXX)"
trap '/bin/rm -rf "$out"' EXIT
/bin/sh scripts/build-discovery.sh "$out"
echo "All tests and both build checks passed."
