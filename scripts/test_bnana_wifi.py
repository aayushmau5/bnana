"""Offline checks for the Bnana Wi-Fi test. No signing or device access."""
import copy
import datetime as dt
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("bnana_wifi", Path(__file__).with_name("bnana_wifi.py"))
wifi = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wifi)


class Renewal(unittest.TestCase):
    def test_both_profiles_must_advance_and_keep_device_and_entitlements(self):
        now = dt.datetime.now(dt.timezone.utc).replace(tzinfo=None)
        old = {bundle: {"ExpirationDate": now + dt.timedelta(days=2),
                        "ProvisionedDevices": ["phone"], "Entitlements": {"group": wifi.GROUP}}
               for _, bundle in wifi.TARGETS}
        new = copy.deepcopy(old)
        for profile in new.values():
            profile["ExpirationDate"] += dt.timedelta(days=5)
        wifi.validate_refresh(old, new)
        for bundle in old:
            for key, value in [("ExpirationDate", old[bundle]["ExpirationDate"]),
                               ("ProvisionedDevices", ["other"]), ("Entitlements", {})]:
                with self.subTest(bundle=bundle, key=key), self.assertRaises(ValueError):
                    bad = copy.deepcopy(new)
                    bad[bundle][key] = value
                    wifi.validate_refresh(old, bad)


class LockedWifi(unittest.TestCase):
    def setUp(self):
        self.device = {"identifier": "paired", "hardwareProperties": {"udid": "phone"},
                       "connectionProperties": {"transportType": "localNetwork", "pairingState": "paired"}}
        self.lock = {"deviceIdentifier": "paired", "passcodeRequired": True, "unlockedSinceBoot": True}
        self.app = {"bundleIdentifier": wifi.APP, "appGroupIdentifiers": [wifi.GROUP], "url": "old"}
        self.receipt = {"bundleID": wifi.APP, "installationURL": "new"}
        self.installs = 0

    def command(self, *args, **kwargs):
        if args[:2] == ("list", "devices"):
            return {"devices": [self.device]}
        self.assertEqual(args[args.index("--device") + 1], "paired")
        if args[:3] == ("device", "info", "lockState"):
            return self.lock
        if args[:3] == ("device", "info", "apps"):
            return {"deviceIdentifier": "paired", "apps": [self.app]}
        self.assertEqual(args[:3], ("device", "install", "app"))
        self.installs += 1
        self.app["url"] = "new"
        return {"deviceIdentifier": "paired", "installedApplications": [self.receipt]}

    def attempt(self):
        with patch.object(wifi, "dev", side_effect=self.command), patch("builtins.print"):
            wifi.install(Path("Bnana.app"), "phone")

    def test_locked_wifi_install(self):
        self.attempt()
        self.assertEqual(self.installs, 1)

    def test_refuse_before_install(self):
        for data, key, value in [
            (self.device["connectionProperties"], "transportType", "wired"),
            (self.device["connectionProperties"], "pairingState", "unpaired"),
            (self.device["hardwareProperties"], "udid", "other"),
            (self.lock, "passcodeRequired", False),
            (self.lock, "unlockedSinceBoot", False),
            (self.app, "appGroupIdentifiers", []),
        ]:
            with self.subTest(key=key), patch.dict(data, {key: value}), self.assertRaises(ValueError):
                self.attempt()
            self.assertEqual(self.installs, 0)

    def test_wrong_receipt_cannot_report_success(self):
        self.receipt["installationURL"] = "different"
        with self.assertRaises(ValueError):
            self.attempt()
        self.assertEqual(self.installs, 1)


if __name__ == "__main__":
    unittest.main()
