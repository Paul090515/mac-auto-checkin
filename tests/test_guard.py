import concurrent.futures
import contextlib
import datetime as dt
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import guard


class GuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)
        self.today = dt.date(2026, 12, 23)

    def tearDown(self):
        self.temp.cleanup()

    def call(self, command, day=None, service=None):
        args = [command, "--records-dir", str(self.directory)]
        if service is not None:
            args += ["--service", service]
        if day is not None:
            args += ["--day", day]
        stdout = io.StringIO()
        stderr = io.StringIO()
        with patch.object(guard, "beijing_today", return_value=self.today):
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                try:
                    code = guard.main(args)
                except SystemExit as exc:
                    code = exc.code
        return code, stdout.getvalue().strip(), stderr.getvalue().strip()

    def test_status_and_transitions(self):
        self.assertEqual(json.loads(self.call("status")[1])["state"], "ready")
        self.assertEqual(json.loads(self.call("reserve", "2026-12-23")[1])["state"], "reserved")
        self.assertEqual(json.loads(self.call("status")[1])["state"], "pending")
        self.assertEqual(json.loads(self.call("reserve", "2026-12-23")[1])["state"], "pending")
        self.assertEqual(json.loads(self.call("confirm", "2026-12-23")[1])["state"], "confirmed")
        self.assertEqual(json.loads(self.call("already", "2026-12-23")[1])["state"], "confirmed")

    def test_already_from_ready_or_pending(self):
        self.assertEqual(json.loads(self.call("already", "2026-12-23")[1])["state"], "already")
        self.assertEqual(json.loads(self.call("already", "2026-12-23")[1])["state"], "already")
        self.directory.joinpath("2026-12-23.json").unlink()
        self.call("reserve", "2026-12-23")
        self.assertEqual(json.loads(self.call("already", "2026-12-23")[1])["state"], "already")

    def test_mutations_reject_cross_day_and_missing_day(self):
        self.assertEqual(self.call("reserve", "2026-12-22")[0], 2)
        self.assertEqual(self.call("reserve", "")[0], 2)
        self.assertEqual(self.call("reserve", "2026-13-35")[0], 2)
        self.assertEqual(self.call("confirm")[0], 2)
        self.assertFalse(self.directory.joinpath("2026-12-23.json").exists())

    def test_new_day_does_not_reuse_yesterdays_reservation(self):
        self.call("reserve", "2026-12-23")
        self.today += dt.timedelta(days=1)
        self.assertEqual(self.call("confirm", "2026-12-23")[0], 2)
        self.assertEqual(json.loads(self.call("status")[1])["state"], "ready")
        self.assertEqual(json.loads(self.call("reserve", "2026-12-24")[1])["state"], "reserved")

    def test_expiration_boundary(self):
        self.today = dt.date(2026, 12, 31)
        self.assertEqual(json.loads(self.call("status")[1])["state"], "ready")
        self.assertEqual(json.loads(self.call("reserve", "2026-12-31")[1])["state"], "reserved")
        self.today = dt.date(2027, 1, 1)
        self.assertEqual(json.loads(self.call("status")[1])["state"], "expired")
        self.assertEqual(self.call("reserve", "2027-01-01")[0], 2)

    def test_concurrent_reservations_have_single_winner(self):
        def reserve_once(_):
            return guard.mutate(self.directory, "reserve", self.today)["state"]

        with patch.object(guard, "beijing_today", return_value=self.today):
            with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
                outcomes = list(pool.map(reserve_once, range(24)))
        self.assertEqual(outcomes.count("reserved"), 1)
        self.assertEqual(outcomes.count("pending"), 23)

    def test_invalid_command_usage_and_bad_record(self):
        self.assertEqual(self.call("confirm", "2026-12-23")[0], 2)
        self.directory.joinpath("2026-12-23.json").write_text("{bad", encoding="utf-8")
        self.assertEqual(self.call("status")[0], 2)
        self.assertEqual(self.call("reserve", "2026-12-23")[0], 2)
        self.directory.joinpath("2026-12-23.json").write_text(
            '{"day":"2026-12-23","state":"unknown"}', encoding="utf-8")
        self.assertEqual(self.call("status")[0], 2)
        self.directory.joinpath("2026-12-23.json").write_text(
            '{"day":"2026-12-23","state":[]}', encoding="utf-8")
        self.assertEqual(self.call("reserve", "2026-12-23")[0], 2)

    def test_distinct_services_and_pending_replay(self):
        day = self.today.isoformat()
        self.call("already", day)
        for op, state in [("status", "ready"), ("reserve", "reserved"), ("reserve", "pending"),
                          ("confirm", "confirmed"), ("reserve", "confirmed")]:
            code, out, _ = self.call(op, day, "workbuddy")
            self.assertEqual(code, 0)
            self.assertEqual(json.loads(out)["state"], state)
            self.assertEqual(json.loads(self.call("status")[1])["state"], "already")

    def test_workbuddy_independent_deadline_and_invalid_service(self):
        self.today = dt.date(2027, 1, 1)
        day = self.today.isoformat()
        self.assertEqual(self.call("reserve", day)[0], 2)
        self.assertEqual(self.call("reserve", day, "other")[0], 2)
        self.assertEqual(self.call("reserve", "2026-12-31", "workbuddy")[0], 2)
        self.assertEqual(json.loads(self.call("already", day, "workbuddy")[1])["state"], "already")
        self.assertEqual(json.loads(self.call("status")[1])["state"], "expired")


if __name__ == "__main__":
    unittest.main()
