"""Tests for the scheduler, signing cache and install recovery. Runs entirely offline."""
import datetime as dt
import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("renew", Path(__file__).with_name("bnana_renew.py"))
r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)
NOW = 1_800_000_000


class Renewal(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        for name, value in (("ROOT", root), ("CACHE", root / "cache"), ("log", lambda *args: None)):
            change = patch.object(r, name, value)
            change.start()
            self.addCleanup(change.stop)
        r.CACHE.mkdir()
        self.state = dict(build="build-old", device="phone", udid="udid", url="old",
                          expires=NOW + r.WINDOW)
        self.app = r.bundle(self.state)
        self.app.mkdir(parents=True)
        r.promote(self.state)

    def test_exact_boundary_and_hourly_retry(self):
        with patch.object(r, "refresh", side_effect=ValueError("offline")) as refresh, \
                patch.object(r.time, "time", side_effect=[NOW-1, NOW, NOW+3600]):
            r.tick()
            refresh.assert_not_called()
            for i in range(2):
                with self.assertRaisesRegex(ValueError, "offline"):
                    r.tick()
                self.assertEqual(r.read("failure.json")["count"], i+1)
        self.assertEqual(refresh.call_count, 2)

    def test_calendar_and_idle_gate(self):
        agent = r.agent()
        self.assertEqual(agent["StartCalendarInterval"], {"Minute": 5})
        self.assertFalse(agent.get("KeepAlive"))
        gate = r.ROOT / "bnana_due.zsh"
        gate.write_bytes((r.HERE / gate.name).read_bytes())
        r.write("due", b"9999999999\n")
        subprocess.run(agent["ProgramArguments"], check=True)

    def test_alert_threshold_and_throttle(self):
        end = self.state["expires"]
        with patch.object(r, "notify") as notify:
            for delta in (90000, 87000, 86400, 85000):
                r.failed(self.state, "offline", end-delta)
            notify.assert_called_once()
            r.failed(self.state, "offline", end-43200)
            self.assertEqual(notify.call_count, 2)

    def test_only_matching_cache_entries_moved_and_restored_after_failure(self):
        profiles = {}
        files = []
        for i, (rel, name) in enumerate(r.wifi.TARGETS):
            folder = self.app / rel
            folder.mkdir(exist_ok=True, parents=True)
            (folder / "embedded.mobileprovision").write_bytes(name.encode())
            uuid = str(i) * 36
            profiles[name] = {"UUID": uuid}
            path = r.CACHE / (uuid + ".mobileprovision")
            path.write_bytes(name.encode() if not i else b"other")
            files.append(path)
        with self.assertRaises(RuntimeError):
            with r.set_aside(self.app, profiles):
                self.assertFalse(files[0].exists())
                self.assertEqual(files[1].read_bytes(), b"other")
                raise RuntimeError()
        self.assertEqual(files[0].read_bytes(), r.wifi.TARGETS[0][1].encode())
        self.assertEqual(files[1].read_bytes(), b"other")

    def test_superseded_profiles_only_for_this_device(self):
        profiles = {}
        for rel, key in r.wifi.TARGETS:
            (self.app / rel).mkdir(parents=True, exist_ok=True)
            (self.app / rel / "embedded.mobileprovision").write_bytes(key.encode())
            profiles[key] = dict(UUID="current", Entitlements={}, ProvisionedDevices=["phone"],
                                 ExpirationDate=dt.datetime.utcfromtimestamp(NOW + 600))
        path = r.CACHE / "older.mobileprovision"
        path.write_text(f"<string>{r.wifi.TEAM}.{r.wifi.APP}</string>")
        old = dict(profiles[r.wifi.APP], UUID="older", ExpirationDate=dt.datetime.utcfromtimestamp(NOW+300))
        with patch.object(r.time, "time", return_value=NOW), patch.object(r.wifi, "profile", return_value=old):
            self.assertEqual(list(r.cached_profiles(self.app, profiles)), [path])
            old["ProvisionedDevices"] = ["another phone"]
            self.assertEqual(list(r.cached_profiles(self.app, profiles)), [])
            old.update(ProvisionedDevices=["phone"], ExpirationDate=dt.datetime.utcfromtimestamp(NOW+1200))
            self.assertEqual(list(r.cached_profiles(self.app, profiles)), [])

    def test_deployment_receipt_replaces_snapshot_and_deadline(self):
        source = r.ROOT / "deployment/Bnana.app"
        source.mkdir(parents=True)
        receipt = r.ROOT / "deploy.json"
        import json
        receipt.write_text(json.dumps({
            "info": {"arguments": [str(source)], "commandType": "devicectl.device.install.app",
                     "outcome": "success"},
            "result": {"deviceIdentifier": "phone", "installedApplications": [
                {"bundleID": r.wifi.APP, "installationURL": "latest"}]}}))
        end = NOW + 604800
        profile = {"ProvisionedDevices": ["udid"], "ExpirationDate": dt.datetime.utcfromtimestamp(end)}
        with patch.object(r.time, "time", return_value=NOW), patch.object(r.wifi, "verify",
                                                                       return_value={r.wifi.APP: profile}):
            r.track(source, receipt)
        self.assertEqual(r.read("active.json")["url"], "latest")
        self.assertEqual(int((r.ROOT / "due").read_text()), end - r.WINDOW)
        self.assertFalse(self.app.exists())

    def test_refuse_untracked_install_and_different_device(self):
        with patch.object(r, "phone", return_value="newer"), patch.object(r, "renew_profiles") as sign:
            with self.assertRaisesRegex(ValueError, "Different installation"):
                r.refresh(self.state)
            sign.assert_not_called()
        with self.assertRaisesRegex(ValueError, "paired phone"):
            r.promote(dict(self.state, device="other"))

    def test_success_after_lost_connection_does_not_reinstall(self):
        future = NOW + 7 * 86400

        def profiles(when):
            return {r.wifi.APP: {"ProvisionedDevices": ["udid"],
                                 "ExpirationDate": dt.datetime.utcfromtimestamp(when)}}

        receipt = {"deviceIdentifier": "phone", "installedApplications": [
            {"bundleID": r.wifi.APP, "installationURL": "new"}]}
        with patch.object(r, "phone", side_effect=["old","old",ValueError("lost"),"new"]), \
                patch.object(r.wifi, "verify", side_effect=[profiles(self.state["expires"]),profiles(future)]), \
                patch.object(r, "renew_profiles", return_value=profiles(future)), \
                patch.object(r.time, "time", return_value=NOW), \
                patch.object(r.wifi, "dev", return_value=receipt) as dev:
            with self.assertRaisesRegex(ValueError, "lost"):
                r.tick()
            self.assertEqual(r.read("active.json"), self.state)
            r.tick()
            dev.assert_called_once()
            self.assertEqual(r.read("active.json")["url"], "new")
            self.assertFalse((r.ROOT / "failure.json").exists())
            self.assertEqual(int((r.ROOT / "due").read_text()), future - r.WINDOW)


if __name__ == "__main__":
    unittest.main()
