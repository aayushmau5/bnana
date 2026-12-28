"""Verify, optionally re-sign, and test a locked Wi-Fi reinstall of Bnana."""

import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

TEAM = "DW87AN8T7A"
APP = "com.aayushmau5.bnana"
GROUP = "group." + APP
WIDGET = Path("PlugIns/BnanaAnalyticsWidget.appex")
# Sign nested bundles first.
TARGETS = [(WIDGET, APP + ".widget"), (Path("."), APP)]
CODESIGN = "/usr/bin/codesign"
DEVICECTL = "/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def run(*args, timeout=60):
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(Path.home()),
           "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
    return subprocess.run(args, check=True, capture_output=True, timeout=timeout, env=env).stdout


def profile(path, bundle):
    data = plistlib.loads(run("/usr/bin/security", "cms", "-D", "-i", path))
    ent = data["Entitlements"]
    require(data["TeamIdentifier"] == [TEAM] and
            ent["application-identifier"] == TEAM + "." + bundle and
            ent["com.apple.developer.team-identifier"] == TEAM and
            ent["com.apple.security.application-groups"] == [GROUP] and
            ent["get-task-allow"] is True, "Unexpected profile for " + bundle)
    require(len(data["ProvisionedDevices"]) == 1, "Expected a single personal iPhone")
    return data


def verify(app):
    # Check the actual code signatures as well as the provisioning metadata.
    require(not any(f.is_symlink() for f in app.rglob("*")), "Symlink inside app")
    require(set((app / "PlugIns").iterdir()) == {app / WIDGET}, "Unexpected extensions")
    profiles = {}
    for relative, bundle in TARGETS:
        path = app / relative
        info = plistlib.loads((path / "Info.plist").read_bytes())
        require(info["CFBundleIdentifier"] == bundle, "Wrong bundle ID")
        requirement = (f'anchor apple generic and identifier "{bundle}" and '
                       f'certificate leaf[subject.OU] = "{TEAM}" and '
                       f'entitlement["application-identifier"] = "{TEAM}.{bundle}" and '
                       f'entitlement["com.apple.security.application-groups"] = "{GROUP}"')
        run(CODESIGN, "--verify", "--deep", "--strict", "-R=" + requirement, path)
        profiles[bundle] = profile(path / "embedded.mobileprovision", bundle)
    require(profiles[APP]["ProvisionedDevices"] == profiles[APP + ".widget"]["ProvisionedDevices"],
            "App and widget target different phones")
    return profiles


def validate_refresh(old, new):
    for _, bundle in TARGETS:
        a, b = old[bundle], new[bundle]
        require(a["ProvisionedDevices"] == b["ProvisionedDevices"] and
                a["Entitlements"] == b["Entitlements"], "Phone or entitlements changed")
        require(b["ExpirationDate"] > a["ExpirationDate"] and
                b["ExpirationDate"] > dt.datetime.now(dt.timezone.utc).replace(tzinfo=None),
                "Profile did not extend expiry for " + bundle)


def resign(app, old, provision):
    # Only copy profiles. Never run a project, load entitlements from the build
    # directory or sign unsigned code. Preserve the already verified entitlements.
    new = {}
    staged = {}
    for relative, bundle in TARGETS:
        staged[bundle] = app.parent / (bundle + ".mobileprovision")
        shutil.copyfile(provision / relative / "embedded.mobileprovision", staged[bundle])
        new[bundle] = profile(staged[bundle], bundle)
    validate_refresh(old, new)

    # SHA-1 is the certificate selector used by codesign. Require the exact
    # original signing certificate to be authorized in both new profiles.
    certs = set(new[APP]["DeveloperCertificates"]) & set(new[APP + ".widget"]["DeveloperCertificates"])
    for cert in certs:
        identity = hashlib.sha1(cert).hexdigest().upper()
        try:
            for relative, _ in TARGETS:
                run(CODESIGN, "--verify", "-R=certificate leaf = H\"" + identity + "\"", app / relative)
        except subprocess.CalledProcessError:
            continue
        break
    else:
        raise ValueError("No matching original signing identity in both profiles")

    for relative, bundle in TARGETS:
        shutil.copyfile(staged[bundle], app / relative / "embedded.mobileprovision")
        run(CODESIGN, "--force", "--sign", identity, "--timestamp=none",
            "--preserve-metadata=entitlements", "--generate-entitlement-der", app / relative)
    signed = verify(app)
    validate_refresh(old, signed)
    return signed


def dev(*args, timeout=20, receipt=None):
    raw = run(DEVICECTL, *args, "--timeout", str(timeout), "--json-output", "-", timeout=timeout + 10)
    doc = json.loads(raw)
    require(doc["info"]["outcome"] == "success", "Device command failed")
    if receipt is not None:
        receipt.write_bytes(raw)
    return doc["result"]


def wifi_device(udid):
    matches = [d for d in dev("list", "devices")["devices"]
               if d["hardwareProperties"].get("udid") == udid]
    require(len(matches) == 1, "Expected the profile's iPhone to be reachable")
    connection = matches[0]["connectionProperties"]
    require(connection.get("transportType") == "localNetwork" and
            connection.get("pairingState") == "paired", "Requires paired iPhone over Wi-Fi")
    return matches[0]["identifier"]


def check_lock(device):
    state = dev("device", "info", "lockState", "--device", device)
    require(state["deviceIdentifier"] == device and state["passcodeRequired"] is True and
            state["unlockedSinceBoot"] is True, "Requires locked iPhone, unlocked once since boot")


def installed_url(device):
    result = dev("device", "info", "apps", "--device", device, "--bundle-id", APP,
                 "--include-app-group-identifiers")
    apps = result["apps"]
    require(result["deviceIdentifier"] == device and len(apps) == 1 and
            apps[0]["bundleIdentifier"] == APP and GROUP in apps[0]["appGroupIdentifiers"],
            "Expected an existing Bnana installation with the shared App Group")
    return apps[0]["url"]


def install(app, udid, receipt=None):
    device = wifi_device(udid)
    previous = installed_url(device)
    check_lock(device)
    print("Locked iPhone on Wi-Fi. Installing Bnana…", flush=True)
    result = dev("device", "install", "app", str(app), "--device", device,
                 timeout=180, receipt=receipt)
    print("Install command completed. Checking lock, transport and receipt…", flush=True)
    check_lock(device)
    require(wifi_device(udid) == device, "Device changed during install")
    actual = installed_url(device)
    require(result["deviceIdentifier"] == device and actual != previous and
            any(a["bundleID"] == APP and a["installationURL"] == actual
                for a in result["installedApplications"]), "Could not confirm a new installation")
    print("Verified the reinstall and App Group. Phone still locked on Wi-Fi.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Previously signed Bnana.app")
    parser.add_argument("--resign-from", type=Path, metavar="MobProvision.app",
                        help="Re-sign a temporary copy using newer Xcode profiles")
    parser.add_argument("--install", action="store_true", help="Perform the locked Wi-Fi test")
    args = parser.parse_args()
    require(args.app.name == "Bnana.app" and not args.app.is_symlink(), "Expected Bnana.app")
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="bnana-wifi-") as folder:
        app = Path(folder) / "Bnana.app"
        shutil.copytree(args.app, app, symlinks=True)
        profiles = verify(app)
        if args.resign_from:
            profiles = resign(app, profiles, args.resign_from)
        expiry = min(p["ExpirationDate"] for p in profiles.values()).replace(tzinfo=dt.timezone.utc)
        require(expiry > dt.datetime.now(dt.timezone.utc), "Expired provisioning profile")
        print("Verified Bnana and widget. Earliest expiry:", expiry.astimezone().isoformat())
        if args.install:
            receipt = app.parent / "install.json"
            install(app, profiles[APP]["ProvisionedDevices"][0], receipt)
            if (Path.home() / "Library/LaunchAgents/com.aayushmau5.bnana.renew.plist").is_file():
                run("/usr/bin/python3", "-I", "-B", Path(__file__).with_name("bnana_renew.py"),
                    "track", app, receipt)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as exc:
        sys.exit(Path(exc.cmd[0]).name + " failed: " + exc.stderr.decode(errors="replace")[-600:])
    except (ValueError, KeyError, OSError, subprocess.TimeoutExpired) as exc:
        sys.exit(str(exc))
