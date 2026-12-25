#!/usr/bin/env python3
"""Keep separate daily submission records for Doubao and WorkBuddy."""

import argparse
import datetime as dt
import fcntl
import json
import os
import sys
import tempfile
from pathlib import Path
from zoneinfo import ZoneInfo

BEIJING = ZoneInfo("Asia/Shanghai")
LAST_ACTIVITY_DAY = dt.date(2026, 12, 31)
VALID_STATES = {"pending", "confirmed", "already"}


class GuardError(Exception):
    pass


def beijing_today():
    return dt.datetime.now(BEIJING).date()


def parse_day(value):
    try:
        result = dt.date.fromisoformat(value)
    except (TypeError, ValueError):
        raise GuardError("day must use YYYY-MM-DD")
    if result.isoformat() != value:
        raise GuardError("day must use YYYY-MM-DD")
    return result


def result(day, state):
    return {"day": day.isoformat(), "state": state}


def record_path(directory, day):
    return directory / (day.isoformat() + ".json")


def read_record(directory, day):
    path = record_path(directory, day)
    try:
        with path.open("r", encoding="utf-8") as file:
            record = json.load(file)
    except FileNotFoundError:
        return None
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise GuardError("cannot read record: " + str(exc))
    if (not isinstance(record, dict) or set(record) != {"day", "state"}
            or record.get("day") != day.isoformat()
            or not isinstance(record.get("state"), str)
            or record.get("state") not in VALID_STATES):
        raise GuardError("invalid record")
    return record["state"]


def current_state(directory, day, *, last_day=LAST_ACTIVITY_DAY):
    if last_day is not None and day > last_day:
        return "expired"
    saved = read_record(directory, day)
    return saved or "ready"


def write_record(directory, day, state):
    path = record_path(directory, day)
    fd, temporary = tempfile.mkstemp(prefix="." + day.isoformat() + ".", dir=str(directory))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            json.dump(result(day, state), file, ensure_ascii=False, separators=(",", ":"))
            file.write("\n")
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary, str(path))
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def mutate(directory, operation, day, *, last_day=LAST_ACTIVITY_DAY):
    if last_day is not None and day > last_day:
        raise GuardError("activity has expired")
    try:
        directory.mkdir(parents=True, exist_ok=True)
        lock_path = directory / ".guard.lock"
        with lock_path.open("a", encoding="utf-8") as lock:
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
            if day != beijing_today():
                raise GuardError("mutation day must match today's Asia/Shanghai date")
            state = current_state(directory, day, last_day=last_day)
            if operation == "reserve":
                if state == "ready":
                    write_record(directory, day, "pending")
                    return result(day, "reserved")
                return result(day, state)
            if operation == "confirm":
                if state != "pending":
                    raise GuardError("confirm requires pending state, found " + state)
                write_record(directory, day, "confirmed")
                return result(day, "confirmed")
            if operation == "already":
                if state in ("ready", "pending"):
                    write_record(directory, day, "already")
                    return result(day, "already")
                return result(day, state)
            raise GuardError("unknown operation")
    except OSError as exc:
        raise GuardError("cannot update record: " + str(exc))


def build_parser():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    for command in ("status", "reserve", "confirm", "already"):
        sub = subparsers.add_parser(command)
        sub.add_argument("--day", required=(command != "status"), help="Beijing date in YYYY-MM-DD")
        sub.add_argument("--service", choices=("doubao", "workbuddy"), default="doubao")
        sub.add_argument("--records-dir", type=Path, help="Custom root for isolated tests")
    return parser


def main(argv=None):
    os.umask(0o077)
    args = build_parser().parse_args(argv)
    try:
        day = parse_day(args.day) if args.day is not None else beijing_today()
        directory = args.records_dir or Path.home() / "Library/Application Support/DailyCheckin/records"
        last_day = LAST_ACTIVITY_DAY
        if args.service == "workbuddy":
            directory = directory / "workbuddy"
            last_day = None
        if args.command == "status":
            output = result(day, current_state(directory, day, last_day=last_day))
        else:
            output = mutate(directory, args.command, day, last_day=last_day)
        print(json.dumps(output, ensure_ascii=False, separators=(",", ":")))
        return 0
    except (GuardError, OSError) as exc:
        print(json.dumps({"error": str(exc)}, ensure_ascii=False, separators=(",", ":")), file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
