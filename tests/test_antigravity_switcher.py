"""Tests for the antigravity-switcher script. Run: /usr/bin/python3 -m unittest discover tests"""

import argparse
import base64
import importlib.machinery
import importlib.util
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "antigravity-switcher"


def load_script():
    loader = importlib.machinery.SourceFileLoader("antigravity_switcher", str(SCRIPT))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("antigravity_switcher", loader))
    loader.exec_module(module)
    return module


def fake_login(email):
    payload = {"token": {"access_token": "x", "refresh_token": "y"}, "id_token_email": email}
    return "go-keyring-base64:" + base64.b64encode(json.dumps(payload).encode()).decode()


class SandboxTestCase(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.ag = load_script()
        self.ag.STATE_DIR = Path(self.temp.name) / "state"
        self.ag.ACCOUNTS_FILE = self.ag.STATE_DIR / "accounts.json"
        self.ag.LOG_FILE = self.ag.STATE_DIR / "switch.log"
        self.ag.LOCK_FILE = self.ag.STATE_DIR / "lock"
        self.ag.HUB_FILES = Path(self.temp.name) / "daemon"

    def tearDown(self):
        if self.ag._held_lock_file is not None:
            self.ag._held_lock_file.close()
        self.temp.cleanup()


class LoginParsingTests(SandboxTestCase):
    def test_reads_email(self):
        self.assertEqual(self.ag.login_email(fake_login("a@x.com")), "a@x.com")

    def test_garbage_is_unknown_not_a_crash(self):
        for value in [None, "", "plain", "go-keyring-base64:%%%", "go-keyring-base64:" + base64.b64encode(b"[1]").decode(),
                      "go-keyring-base64:" + base64.b64encode(b'{"id_token_email": ""}').decode()]:
            self.assertIsNone(self.ag.login_email(value), value)

    def test_unknown_login_blocks_switch_before_quitting(self):
        self.ag.save_accounts({"b@x.com": {"label": "b"}})
        with mock.patch.object(self.ag, "current_login", return_value=("go-keyring-base64:bad", None)), \
                mock.patch.object(self.ag, "keychain_read", return_value=fake_login("b@x.com")), \
                mock.patch.object(self.ag, "quit_apps") as quit_apps:
            with self.assertRaises(SystemExit):
                self.ag.command_use(argparse.Namespace(account="b@x.com"))
            with self.assertRaises(SystemExit):
                self.ag.command_add_account(argparse.Namespace())
        quit_apps.assert_not_called()


class KeychainTests(SandboxTestCase):
    def test_unsafe_values_are_refused_without_calling_security(self):
        with mock.patch.object(self.ag.subprocess, "run") as run:
            for account, secret in [("a b@x.com", "ok"), ("a@x.com", "has space"), ("a@x.com", 'quote"')]:
                with self.assertRaises(SystemExit):
                    self.ag.keychain_write("svc", account, secret)
        run.assert_not_called()

    @unittest.skipUnless(sys.platform == "darwin" and not os.environ.get("CI"), "needs an unlocked macOS login Keychain")
    def test_round_trip_with_throwaway_items(self):
        service = f"antigravity-switcher-test-{int(time.time())}"
        try:
            self.ag.keychain_write(service, "a@x.com", fake_login("a@x.com"))
            self.assertEqual(self.ag.login_email(self.ag.keychain_read(service, "a@x.com")), "a@x.com")
            self.ag.keychain_write(service, "a@x.com", fake_login("b@x.com"))  # -U updates in place
            self.assertEqual(self.ag.login_email(self.ag.keychain_read(service, "a@x.com")), "b@x.com")
        finally:
            self.ag.keychain_delete(service, "a@x.com")
        self.assertIsNone(self.ag.keychain_read(service, "a@x.com"))


class SwitchTests(SandboxTestCase):
    def test_use_reopens_apps_even_when_backend_will_not_stop(self):
        self.ag.save_accounts({"a@x.com": {"label": "a"}, "b@x.com": {"label": "b"}})
        with mock.patch.object(self.ag, "current_login", return_value=(fake_login("a@x.com"), "a@x.com")), \
                mock.patch.object(self.ag, "keychain_read", return_value=fake_login("b@x.com")), \
                mock.patch.object(self.ag, "keychain_write") as keychain_write, \
                mock.patch.object(self.ag, "quit_apps", return_value=["com.google.antigravity"]), \
                mock.patch.object(self.ag, "save_current_account", return_value="a@x.com"), \
                mock.patch.object(self.ag, "stop_backend", side_effect=SystemExit("stuck")), \
                mock.patch.object(self.ag, "launch_apps") as launch_apps:
            with self.assertRaises(SystemExit):
                self.ag.command_use(argparse.Namespace(account="b"))
        launch_apps.assert_called_once_with(["com.google.antigravity"])
        keychain_write.assert_not_called()  # the login was not swapped

    def test_use_writes_target_login_and_reopens(self):
        self.ag.save_accounts({"a@x.com": {"label": "a"}, "b@x.com": {"label": "b"}})
        with mock.patch.object(self.ag, "current_login", return_value=(fake_login("a@x.com"), "a@x.com")), \
                mock.patch.object(self.ag, "keychain_read", return_value=fake_login("b@x.com")), \
                mock.patch.object(self.ag, "keychain_write") as keychain_write, \
                mock.patch.object(self.ag, "quit_apps", return_value=[]), \
                mock.patch.object(self.ag, "save_current_account", return_value="a@x.com"), \
                mock.patch.object(self.ag, "stop_backend"), \
                mock.patch.object(self.ag, "launch_apps") as launch_apps, \
                mock.patch("builtins.print"):
            self.ag.command_use(argparse.Namespace(account="b"))
        keychain_write.assert_called_once_with("gemini", "antigravity", fake_login("b@x.com"))
        launch_apps.assert_called_once_with([])

    def test_stale_hub_files_are_ignored(self):
        self.ag.HUB_FILES.mkdir(parents=True)
        (self.ag.HUB_FILES / "hub_1.json").write_text('{"pid": 999999')  # half written
        (self.ag.HUB_FILES / "hub_2.json").write_text(json.dumps({"pid": 999999}))  # not running
        self.assertEqual(self.ag.hub_descriptors(), [])


class QuotaTests(SandboxTestCase):
    def status(self, configs, email="a@x.com"):
        return {"email": email, "userTier": {"name": "Pro"}, "cascadeModelConfigData": {"clientModelConfigs": configs}}

    def test_one_row_per_family_using_lowest_model_and_missing_fraction_as_zero(self):
        groups = self.ag.quota_groups(self.status([
            {"label": "Gemini 4 (High)", "quotaInfo": {"remainingFraction": 0.25, "resetTime": "2026-12-08T13:44:40Z"}},
            {"label": "Gemini 4 (Low)", "quotaInfo": {"remainingFraction": 0.6, "resetTime": "2026-12-06T13:44:40Z"}},
            {"label": "Orchestrator (Neon)", "quotaInfo": {"remainingFraction": 0.5, "resetTime": "2026-12-08T13:44:40Z"}},
            {"label": "Claude Opus", "quotaInfo": {"resetTime": "2026-12-05T22:33:28Z"}},
            {"label": "No quota model"},
        ]))
        self.assertEqual([(g["name"], round(g["leftPct"]), g["resetsAt"]) for g in groups],
                         [("Gemini", 25, 1796737480.0), ("Claude", 0, self.ag.parse_reset("2026-12-05T22:33:28Z"))])

    def test_parse_reset_formats(self):
        self.assertAlmostEqual(self.ag.parse_reset("2026-12-08T13:44:40Z"), 1796737480.0)
        self.assertAlmostEqual(self.ag.parse_reset("2026-12-08T13:44:40.123456789Z"), 1796737480.123456, places=5)
        self.assertIsNone(self.ag.parse_reset("not a date"))
        self.assertIsNone(self.ag.parse_reset(None))

    def test_refresh_stores_families_for_the_signed_in_account(self):
        reset = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 3600))
        status = self.status([{"label": "Gemini", "quotaInfo": {"remainingFraction": 0.1, "resetTime": reset}}])
        with mock.patch.object(self.ag, "current_login", return_value=(fake_login("a@x.com"), "a@x.com")), \
                mock.patch.object(self.ag, "fetch_user_status", return_value=status):
            self.ag.refresh_active_quota()
        stored = self.ag.load_accounts()["a@x.com"]
        self.assertEqual(stored["plan"], "Pro")
        self.assertEqual([(q["name"], round(q["leftPct"])) for q in stored["quotas"]], [("Gemini", 10)])

    def test_quota_from_a_different_account_is_not_stored(self):
        with mock.patch.object(self.ag, "current_login", return_value=(fake_login("a@x.com"), "a@x.com")), \
                mock.patch.object(self.ag, "fetch_user_status", return_value=self.status([], email="other@x.com")):
            self.ag.refresh_active_quota()
        self.assertEqual(self.ag.load_accounts(), {})

    def test_passed_reset_shows_full(self):
        entry = {"quotasFetchedAt": time.time() - 7200, "quotas": [
            {"name": "Claude", "leftPct": 0.0, "resetsAt": time.time() - 60},
            {"name": "Gemini", "leftPct": 40.0, "resetsAt": time.time() + 86400},
        ]}
        quotas = self.ag.current_quotas(entry)
        self.assertEqual([(q["leftPct"], q["hasReset"]) for q in quotas], [(100.0, True), (40.0, False)])

    def test_old_merged_pool_names_fold_into_families(self):
        entry = {"quotas": [
            {"name": "Gemini · Orchestrator", "leftPct": 5.0, "resetsAt": time.time() + 86400, "window": "weekly"},
            {"name": "Orchestrator", "leftPct": 50.0, "resetsAt": time.time() + 86400},
            {"name": "Claude", "leftPct": 100.0, "resetsAt": None},
        ]}
        self.assertEqual([(q["name"], q["leftPct"]) for q in self.ag.current_quotas(entry)],
                         [("Gemini", 5.0), ("Claude", 100.0)])


if __name__ == "__main__":
    unittest.main()
