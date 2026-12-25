#!/usr/bin/env python3
"""Check a built read-only discovery app without opening its GUI."""
from pathlib import Path
import plistlib
import subprocess
import sys


FORBIDDEN = (
    b"AXUIElementPerformAction",
    b"AXUIElementSetAttributeValue",
    b"AXIsProcessTrustedWithOptions",
    b"CGEventPost",
    b"openApplicationAtURL:",
    b"activateIgnoringOtherApps:",
    b"activateWithOptions:",
    b"launchApplication:",
    b"openURL:",
    b"runModal",
    b"DailySchedule",
    b"DailyBatch",
    b"runReward",
    b"scheduledTimer",
    b"dispatch_source_type_timer",
    b"09:10",
    b"guard.py",
    b"NSTask",
    b"URLSession",
    b"posix_spawn",
)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: verify_discovery.py APP")
    app = Path(sys.argv[1]).resolve(strict=True)
    binary = app / "Contents" / "MacOS" / "DailyCheckin"
    info_path = app / "Contents" / "Info.plist"
    if not binary.is_file() or binary.is_symlink():
        raise SystemExit("Expected a regular app executable")
    info = plistlib.loads(info_path.read_bytes())
    if info.get("CFBundleIdentifier") != "local.dailycheckin.helper":
        raise SystemExit("Unexpected bundle identifier")
    if info.get("CFBundleShortVersionString") != "2.1.0":
        raise SystemExit("Unexpected release version")
    if info.get("CFBundleExecutable") != binary.name or info.get("LSUIElement") is not True:
        raise SystemExit("App metadata is incomplete")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(app)], check=True)
    program = binary.read_bytes()
    for symbol in FORBIDDEN:
        if symbol in program:
            raise SystemExit(f"Forbidden automation symbol: {symbol.decode(errors='replace')}")
    for symbol in (b"AXObserverCreate", b"AXUIElementCopyMultipleAttributeValues"):
        if symbol not in program:
            raise SystemExit(f"Read-only inspection symbol missing: {symbol.decode(errors='replace')}")
    result = subprocess.check_output([str(binary), "--self-test"], text=True).strip()
    if result != "discovery-only 2.1.0":
        raise SystemExit("Unexpected self-test response")
    print("Verified code signature, read-only discovery symbols, and no app launch, click, permission prompt, or daily timer")


if __name__ == "__main__":
    main()
