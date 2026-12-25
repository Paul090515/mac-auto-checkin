#!/usr/bin/env python3
"""Print a privacy-preserving summary of the local check-in helper."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from typing import Any, Callable
from zoneinfo import ZoneInfo


BEIJING = ZoneInfo("Asia/Shanghai")
MAX_STATUS_BYTES = 16 * 1024
MAX_CANDIDATE_BYTES = 256 * 1024
MAX_RECORD_BYTES = 16 * 1024
MAX_CANDIDATES = 100
SERVICE_STATES = {"pending", "confirmed", "already"}
OUTCOME_STATES = SERVICE_STATES | {"stopped", "expired"}
VERIFICATION_STATES = {"verified", "unavailable", "interrupted", "conflict"}
APP_KEYS = {"bundle", "team", "path"}
BUTTON_KEYS = {"title", "fingerprint"}
GRANT_KEYS = {"app", "button", "choice"}
STATUS_KEYS = {
    "autoClaim", "autoLaunch", "catchUp", "discovery", "enabled", "listening",
    "mode", "pid", "running", "scheduled", "trusted", "version",
}
OUTCOME_KEYS = {"amount", "day", "detail", "state", "timestamp", "verification"}
VERIFY_KEYS = {
    "attempts", "checkedAt", "originalAmount", "readerVersion", "reason",
    "route", "status", "statementAmount", "time",
}
VERIFY_REQUIRED_KEYS = {"attempts", "checkedAt", "reason", "route", "status"}


class InvalidData(ValueError):
    """An unexpected or unsafe local status record."""


def _json_file(path: Path, byte_limit: int) -> Any:
    try:
        if path.is_symlink():
            raise InvalidData("link")
        with path.open("rb") as stream:
            raw = stream.read(byte_limit + 1)
    except FileNotFoundError:
        raise
    except (OSError, InvalidData):
        raise InvalidData("read") from None
    if len(raw) > byte_limit:
        raise InvalidData("size")
    try:
        return json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError, RecursionError):
        raise InvalidData("json") from None


def _integer(value: Any, minimum: int = 0) -> bool:
    return isinstance(value, int) and not isinstance(value, bool) and value >= minimum


def _date(value: Any) -> dt.date:
    if not isinstance(value, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
        raise InvalidData("date")
    try:
        parsed = dt.date.fromisoformat(value)
    except ValueError:
        raise InvalidData("date") from None
    if parsed.isoformat() != value:
        raise InvalidData("date")
    return parsed


def _timestamp(value: Any) -> bool:
    if not isinstance(value, str) or len(value) > 40:
        return False
    try:
        parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return False
    return parsed.tzinfo is not None and parsed.utcoffset() is not None


def _ledger(path: Path, day: str) -> str:
    try:
        value = _json_file(path, MAX_RECORD_BYTES)
    except FileNotFoundError:
        return "missing"
    except InvalidData:
        return "invalid"
    if not isinstance(value, dict) or set(value) != {"day", "state"}:
        return "invalid"
    try:
        saved_day = _date(value["day"])
    except InvalidData:
        return "invalid"
    state = value["state"]
    if not isinstance(state, str) or state not in SERVICE_STATES:
        return "invalid"
    if saved_day != _date(day):
        return "wrong_day"
    return state


def _validate_verification(value: Any) -> dict[str, Any] | None:
    if value is None:
        return None
    if (not isinstance(value, dict) or not VERIFY_REQUIRED_KEYS.issubset(value)
            or not set(value).issubset(VERIFY_KEYS)):
        raise InvalidData("verification")
    if not isinstance(value["status"], str) or value["status"] not in VERIFICATION_STATES:
        raise InvalidData("verification")
    if not _timestamp(value["checkedAt"]):
        raise InvalidData("verification")
    if not _integer(value["attempts"]) or value["attempts"] > 1000:
        raise InvalidData("verification")
    version = value.get("readerVersion")
    if version is not None and (not _integer(version, 1) or version > 1000):
        raise InvalidData("verification")
    for key in ("originalAmount", "statementAmount"):
        number = value.get(key)
        if number is not None and (not _integer(number) or number > 10**12):
            raise InvalidData("verification")
    route = value["route"]
    if not isinstance(route, list) or len(route) > 20 or any(
        not isinstance(part, str) or len(part) > 100 for part in route
    ):
        raise InvalidData("verification")
    for key, limit in (("reason", 4096), ("time", 100)):
        item = value.get(key)
        if item is not None and (not isinstance(item, str) or len(item) > limit):
            raise InvalidData("verification")
    return value


def _receipt(path: Path, day: str) -> dict[str, Any] | None:
    try:
        value = _json_file(path, MAX_RECORD_BYTES)
    except FileNotFoundError:
        return None
    except InvalidData:
        return {"kind": "invalid"}
    if not isinstance(value, dict) or not set(value).issubset(OUTCOME_KEYS) or not {
        "day", "state", "detail", "timestamp"
    }.issubset(value):
        return {"kind": "invalid"}
    try:
        receipt_day = _date(value["day"])
    except InvalidData:
        return {"kind": "invalid"}
    if not isinstance(value["state"], str) or value["state"] not in OUTCOME_STATES:
        return {"kind": "invalid"}
    if not isinstance(value["detail"], str) or len(value["detail"]) > 2048:
        return {"kind": "invalid"}
    if not _timestamp(value["timestamp"]):
        return {"kind": "invalid"}
    amount = value.get("amount")
    if amount is not None and (not _integer(amount) or amount > 10**12):
        return {"kind": "invalid"}
    try:
        verification = _validate_verification(value.get("verification"))
    except InvalidData:
        return {"kind": "invalid"}
    if receipt_day != _date(day):
        return {"kind": "wrong_day"}
    state = value["state"]
    if state not in SERVICE_STATES:
        return {"kind": "not_completed", "state": state}
    result = {"kind": "completed", "state": state, "verification": verification}
    if verification is None:
        result["amount_kind"] = "unknown"
        return result
    receipt_amount = verification.get("statementAmount")
    original_amount = verification.get("originalAmount")
    verified_amount = receipt_amount if receipt_amount is not None else amount
    verified_values = [number for number in (amount, receipt_amount) if number is not None]
    if verification["status"] == "conflict" or (
        original_amount is not None and any(number != original_amount for number in verified_values)
    ) or (amount is not None and receipt_amount is not None and amount != receipt_amount):
        result["kind"] = "conflict"
        return result
    if verification["status"] == "verified" and verified_amount is not None:
        result["amount_kind"] = "verified"
        result["amount"] = verified_amount
        return result
    result["amount_kind"] = "unverified"
    return result


def _candidate(path: Path) -> dict[str, int | list[str]]:
    try:
        value = _json_file(path, MAX_CANDIDATE_BYTES)
    except FileNotFoundError:
        return {"count": 0, "pending": [], "ignored": []}
    except InvalidData:
        return {"count": 0, "pending": [], "ignored": [], "invalid": True}
    if not isinstance(value, list) or len(value) > MAX_CANDIDATES:
        return {"count": 0, "pending": [], "ignored": [], "invalid": True}
    pending: list[str] = []
    ignored: list[str] = []
    identities: set[str] = set()
    try:
        for grant in value:
            if not isinstance(grant, dict) or set(grant) != GRANT_KEYS:
                raise InvalidData("candidate")
            app, button, choice = grant["app"], grant["button"], grant["choice"]
            if (not isinstance(app, dict) or set(app) != APP_KEYS
                    or any(not isinstance(app[key], str) or len(app[key]) > 512 for key in APP_KEYS)):
                raise InvalidData("candidate")
            bundle, team, path = app["bundle"], app["team"], app["path"]
            if (not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]{1,159}", bundle)
                    or ".." in bundle or not re.fullmatch(r"[A-Z0-9]{10}", team)
                    or not path.startswith(("/Applications/", str(Path.home() / "Applications/") ))
                    or not path.endswith(".app") or ".app/" in path
                    or "/../" in path or Path(path).as_posix() != path
                    or any(ord(char) < 32 or ord(char) == 127 for char in path)):
                raise InvalidData("candidate")
            lower_bundle = bundle.casefold()
            lower_name = Path(path).name.casefold()
            if (lower_bundle in {"com.bot.pc.doubao", "com.tencent.workbuddy.mac"}
                    or lower_bundle.startswith(("com.bot.pc.doubao.", "com.work.pc.doubao.",
                                                "com.tencent.workbuddy."))
                    or lower_name in {"doubao.app", "豆包.app", "豆包工作.app", "workbuddy.app"}):
                raise InvalidData("candidate")
            if bundle in identities:
                raise InvalidData("candidate")
            identities.add(bundle)
            if (not isinstance(button, dict) or set(button) != BUTTON_KEYS
                    or not isinstance(button["title"], str) or len(button["title"]) > 72
                    or not isinstance(button["fingerprint"], str)
                    or not re.fullmatch(r"[a-f0-9]{64}", button["fingerprint"])):
                raise InvalidData("candidate")
            if not isinstance(choice, str) or choice not in {"pending", "enabled", "ignored"}:
                raise InvalidData("candidate")
            if choice == "ignored":
                ignored.append(app["path"])
            else:
                # Older 2.1 grants marked enabled are discovery candidates only.
                pending.append(app["path"])
    except InvalidData:
        return {"count": 0, "pending": [], "ignored": [], "invalid": True}

    def safe_name(raw_path: str) -> str:
        name = Path(raw_path).name
        if name.endswith(".app"):
            name = name[:-4]
        name = "".join(char for char in name if char.isalnum() or char in " ._-")[:80].strip()
        return name or "其他应用"

    pending_names = sorted({safe_name(path) for path in pending}, key=str.casefold)
    ignored_names = sorted({safe_name(path) for path in ignored}, key=str.casefold)
    return {"count": len(pending_names), "pending": pending_names, "ignored": ignored_names}


def _process_is_live(pid: Any, expected: Path, probe: Callable[[int], tuple[int, str] | None]) -> bool | None:
    if not _integer(pid, 2) or pid > 2**31 - 1:
        return False
    try:
        observed = probe(pid)
    except (OSError, subprocess.SubprocessError):
        return None
    if observed is None:
        return False
    uid, command = observed
    try:
        expected_resolved = expected.resolve(strict=True)
    except (OSError, RuntimeError):
        return False
    executable = str(expected_resolved)
    # macOS `ps command` may include argv after the executable and the host
    # volume can be case-insensitive. Require the exact expected path prefix.
    command = command.strip()
    folded_command = command.casefold()
    folded_executable = executable.casefold()
    suffix = folded_command[len(folded_executable):] if folded_command.startswith(folded_executable) else None
    same_path = suffix is not None and (not suffix or suffix[0].isspace())
    return uid == os.getuid() and same_path


def _ps_probe(pid: int) -> tuple[int, str] | None:
    result = subprocess.run(
        ["/bin/ps", "-ww", "-p", str(pid), "-o", "uid=,command="],
        check=False, capture_output=True, text=True, timeout=3,
    )
    if result.returncode != 0:
        if result.stderr.strip():
            raise PermissionError("process metadata unavailable")
        return None
    fields = result.stdout.strip().split(maxsplit=1)
    if len(fields) != 2:
        return None
    try:
        return int(fields[0]), fields[1]
    except ValueError:
        return None


def _helper_status(root: Path, probe: Callable[[int], tuple[int, str] | None] = _ps_probe,
                   expected_executable: Path | None = None) -> dict[str, Any]:
    try:
        status = _json_file(root / "helper.json", MAX_STATUS_BYTES)
    except FileNotFoundError:
        status = None
    except InvalidData:
        status = None
    shape_valid = isinstance(status, dict) and set(status) == STATUS_KEYS
    if shape_valid:
        shape_valid = (
            status["mode"] == "discovery-only"
            and status["version"] == "2.1.0"
            and all(isinstance(status[key], bool) for key in (
                "autoClaim", "autoLaunch", "catchUp", "discovery", "enabled",
                "listening", "running", "scheduled", "trusted",
            ))
            and _integer(status["pid"], 2)
        )
    config_valid = bool(shape_valid)
    if config_valid:
        config_valid = (
            status["running"] == status["listening"]
            and status["scheduled"] is False
            and status["catchUp"] is False
            and status["autoLaunch"] is False
            and status["autoClaim"] is False
            and status["discovery"] == (status["running"] and status["enabled"] and status["trusted"])
        )
    executable = expected_executable or (
        Path.home() / "Applications/签到助手.app/Contents/MacOS/DailyCheckin"
    )
    live = _process_is_live(status["pid"], executable, probe) if shape_valid else None
    verified = bool(config_valid and live is True and status["running"])
    helper_state = (
        "unverified" if not config_valid or live is None or (live is True and not status["running"])
        else "running" if live is True and status["running"]
        else "not-running"
    )
    return {
        "mode": "discovery-only",
        "helper": helper_state,
        "accessible": bool(verified and status["trusted"]),
        "discovery_enabled": bool(verified and status["enabled"] and status["discovery"]),
        "automatic_checkin": False if verified or helper_state == "not-running" else "unverified",
        "scheduled": False if verified or helper_state == "not-running" else "unverified",
        "catch_up": False if verified or helper_state == "not-running" else "unverified",
    }


def summarize(root: Path, now: dt.datetime | None = None,
              probe: Callable[[int], tuple[int, str] | None] = _ps_probe) -> dict[str, Any]:
    current = now or dt.datetime.now(BEIJING)
    if current.tzinfo is None or current.utcoffset() is None:
        raise ValueError("now must be timezone-aware")
    day = current.astimezone(BEIJING).date().isoformat()
    reports: dict[str, Any] = {}
    for service in ("doubao", "workbuddy"):
        ledger = _ledger(root / "records" / ("workbuddy/" if service == "workbuddy" else "") / f"{day}.json", day)
        receipt = _receipt(root / "receipts" / f"{day}-{service}.json", day)
        if receipt is None:
            summary: dict[str, Any] = {"state": ledger, "amount": "unknown", "evidence": "none"}
        elif receipt["kind"] == "invalid":
            summary = {"state": "invalid_record", "amount": "unknown", "evidence": "invalid"}
        elif receipt["kind"] == "wrong_day":
            summary = {"state": "date_mismatch", "amount": "unknown", "evidence": "invalid"}
        elif receipt["kind"] == "not_completed":
            summary = {"state": receipt["state"], "amount": "unknown", "evidence": "receipt_only"}
        elif receipt["kind"] == "conflict":
            summary = {"state": "conflict", "amount": "unknown", "evidence": "conflicting"}
        else:
            if ledger in SERVICE_STATES and ledger != receipt["state"]:
                summary = {"state": "conflict", "amount": "unknown", "evidence": "conflicting"}
            else:
                summary = {"state": receipt["state"], "amount": "unknown", "evidence": "confirmed"}
                if receipt["amount_kind"] == "verified":
                    summary["amount"] = receipt["amount"]
                    summary["evidence"] = "verified"
                elif receipt["amount_kind"] == "unverified":
                    summary["evidence"] = "unverified_amount"
        reports[service] = summary
    candidates = _candidate(root / "reward-apps.json")
    result = {"day": day, "helper": _helper_status(root, probe), "today": reports,
              "candidates": candidates}
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / "Library/Application Support/DailyCheckin")
    args = parser.parse_args(argv)
    try:
        result = summarize(args.root)
    except (OSError, ValueError):
        print(json.dumps({"error": "status_unavailable"}, separators=(",", ":")))
        return 2
    print(json.dumps(result, ensure_ascii=False, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
