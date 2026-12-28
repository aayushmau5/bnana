"""Bnana personal iPhone renewal. Only 'enable' registers a per-user LaunchAgent."""
import argparse
import calendar
from contextlib import contextmanager
import datetime as dt
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("bnana_wifi", HERE / "bnana_wifi.py")
wifi = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wifi)
require = wifi.require
ROOT = Path.home() / "Library/Application Support/BnanaRenewal"
LABEL = "com.aayushmau5.bnana.renew"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
DOMAIN = "gui/" + str(os.getuid())
WINDOW = 48 * 3600
CACHE = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
INPUTS = (
    "ios/Provision.xcodeproj/project.pbxproj", "ios/MobProvision.swift",
    "ios/provision/Provision.entitlements", "ios/widget/BnanaWidget.entitlements",
    "ios/widget/Info.plist", "ios/widget/AnalyticsWidget.swift",
    "ios/widget/LastTimeStore.swift", "ios/widget/LastTimeWidget.swift",
    "priv/fonts/IBMPlexSans.ttf", "priv/fonts/FiraCode-Regular.ttf",
)
SCRIPTS = ("bnana_wifi.py", "bnana_renew.py", "bnana_due.zsh")


def write(name, data):
    # Publish whole files, so a crash can't turn a partial write into a deadline.
    with tempfile.NamedTemporaryFile(dir=ROOT, delete=False) as f:
        f.write(data if isinstance(data, bytes) else json.dumps(data).encode())
    os.replace(f.name, ROOT / name)


def read(name):
    return json.loads((ROOT / name).read_bytes())


def stamp(epoch):
    return dt.datetime.fromtimestamp(epoch).astimezone().isoformat(timespec="seconds")


def log(message):
    print(stamp(time.time()), message, flush=True)


@contextmanager
def exclusive():
    require(not ROOT.is_symlink() and ROOT.stat().st_uid == os.getuid()
            and ROOT.stat().st_mode & 0o077 == 0, "Expected private, user-owned renewal directory")
    with (ROOT / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def project_files(source, dest):
    # No workspace settings, shared schemes, build outputs or repository hooks.
    hashes = {}
    for name in INPUTS:
        src = source / name
        require(src.is_file() and not src.is_symlink(), "Invalid provisioning input")
        data = src.read_bytes()
        if name.endswith("pbxproj"):
            require(b"PBXShellScriptBuildPhase" not in data and b"XCRemoteSwiftPackage" not in data,
                    "Unexpected executable build phase or package")
        hashes[name] = hashlib.sha256(data).hexdigest()
        (dest / name).parent.mkdir(parents=True, exist_ok=True)
        (dest / name).write_bytes(data)
    return hashes


def bundle(state):
    name = state["build"]
    require(re.fullmatch("build-[a-z0-9_]+", name), "Invalid snapshot name")
    folder = ROOT / name
    app = folder / "Bnana.app"
    require(not folder.is_symlink() and not app.is_symlink(), "Unexpected snapshot link")
    return app


def snapshot(source):
    require(source.name == "Bnana.app" and not source.is_symlink(), "Expected Bnana.app")
    folder = Path(tempfile.mkdtemp(prefix="build-", dir=ROOT))
    try:
        return shutil.copytree(source, folder / "Bnana.app", symlinks=True)
    except Exception:
        shutil.rmtree(folder)
        raise


def metadata(app, profiles, device, url):
    expiry = min(calendar.timegm(p["ExpirationDate"].timetuple()) for p in profiles.values())
    return dict(build=app.parent.name, expires=expiry, device=device, url=url,
                udid=profiles[wifi.APP]["ProvisionedDevices"][0])


def promote(state):
    previous = read("active.json") if (ROOT / "active.json").exists() else None
    if previous:
        require((previous["device"], previous["udid"]) == (state["device"], state["udid"]),
                "Refusing to change the paired phone")
    write("active.json", state)
    write("due", ("%d\n" % (state["expires"] - WINDOW)).encode())
    for name in ("pending.json", "failure.json", "renew-now"):
        (ROOT / name).unlink(missing_ok=True)
    if previous and previous["build"] != state["build"]:
        shutil.rmtree(bundle(previous).parent)
    log("Tracking verified install. Expires " + stamp(state["expires"]))


def receipt_url(result, device):
    require(result["deviceIdentifier"] == device, "Wrong device in receipt")
    entries = [a for a in result["installedApplications"] if a["bundleID"] == wifi.APP]
    require(len(entries) == 1 and entries[0]["installationURL"], "Missing Bnana receipt")
    return entries[0]["installationURL"]


def track(source, receipt):
    doc = json.loads(receipt.read_bytes())
    require(doc["info"]["outcome"] == "success" and
            doc["info"]["commandType"] == "devicectl.device.install.app" and
            str(source.absolute()) in doc["info"]["arguments"], "Receipt does not match signed build")
    device = doc["result"]["deviceIdentifier"]
    url = receipt_url(doc["result"], device)
    app = snapshot(source)
    try:
        state = metadata(app, wifi.verify(app), device, url)
        require(state["expires"] > time.time(), "Expired build")
        promote(state)
    except Exception:
        if not (ROOT / "active.json").exists() or read("active.json")["build"] != app.parent.name:
            shutil.rmtree(app.parent)
        raise


def cached_profiles(app, profiles):
    # Xcode may retain more than one valid generation after a refresh.
    # Never touch a profile for another app, team or phone, or a fresh
    # profile that could be reused after an interrupted install.
    embedded = {(app / rel / "embedded.mobileprovision").read_bytes(): key
                for rel, key in wifi.TARGETS}
    for path in CACHE.glob("*.mobileprovision"):
        if path.is_symlink() or not path.is_file():
            continue
        data = path.read_bytes()
        if data in embedded:
            if path.stem == profiles[embedded[data]]["UUID"]:
                yield path
            continue
        for key, current in profiles.items():
            app_id = (wifi.TEAM + "." + key).encode()
            if b"<string>" + app_id + b"</string>" not in data:
                continue
            try:
                other = wifi.profile(path, key)
            except (ValueError, KeyError, subprocess.CalledProcessError):
                continue
            if (other["UUID"] == path.stem and
                    other["ProvisionedDevices"] == current["ProvisionedDevices"] and
                    other["Entitlements"] == current["Entitlements"] and
                    other["ExpirationDate"] <= current["ExpirationDate"] and
                    calendar.timegm(other["ExpirationDate"].timetuple()) > time.time() and
                    path.read_bytes() == data):
                yield path
            break


@contextmanager
def set_aside(app, profiles):
    parked = ROOT / "parked"
    parked.mkdir(exist_ok=True)
    restore_cache()
    try:
        for path in list(cached_profiles(app, profiles)):
            path.rename(parked / path.name)
        yield
    finally:
        restore_cache()


def restore_cache():
    for saved in (ROOT / "parked").glob("*.mobileprovision"):
        target = CACHE / saved.name
        if not target.exists():
            os.link(saved, target)
        require(target.read_bytes() == saved.read_bytes(), "Xcode changed a parked profile")
        saved.unlink()


def renew_profiles(app, old):
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        build = Path(tmp)
        require(project_files(ROOT / "inputs", build) == read("inputs.json"),
                "Provisioning inputs changed. Review and enable again.")
        with set_aside(app, old):
            wifi.run("/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild",
                     "-project", build / "ios/Provision.xcodeproj", "-target", "MobProvision",
                     "-configuration", "Debug", "-sdk", "iphoneos",
                     "SYMROOT=" + str(build / "products"), "OBJROOT=" + str(build / "objects"),
                     "-allowProvisioningUpdates", "build", timeout=240)
        return wifi.resign(app, old, build / "products/Debug-iphoneos/MobProvision.app")


def phone(state):
    matches = [d for d in wifi.dev("list", "devices")["devices"]
               if d["identifier"] == state["device"] and
               d["hardwareProperties"].get("udid") == state["udid"]]
    require(len(matches) == 1, "Waiting for the saved iPhone")
    connection = matches[0]["connectionProperties"]
    require(connection.get("pairingState") == "paired" and
            connection.get("transportType") in ("localNetwork", "wired"),
            "Waiting for paired Wi-Fi or USB connection")
    lock = wifi.dev("device", "info", "lockState", "--device", state["device"])
    require(lock["deviceIdentifier"] == state["device"] and lock["unlockedSinceBoot"],
            "Unlock iPhone once after reboot")
    log("Connection " + connection["transportType"] + ", locked " + str(lock["passcodeRequired"]))
    return wifi.installed_url(state["device"])


def refresh(state):
    actual = phone(state)
    if (ROOT / "pending.json").exists():
        pending = read("pending.json")
        require(actual == pending["url"], "Pending receipt differs from the phone")
        wifi.verify(bundle(pending))
        promote(pending)
        return
    require(actual == state["url"], "Different installation on phone. Track the latest build.")
    app = snapshot(bundle(state))
    try:
        old = wifi.verify(app)
        require(metadata(app, old, state["device"], actual) == dict(state, build=app.parent.name),
                "Snapshot does not match the registered installation")
        log("Requesting app and widget profiles")
        profiles = renew_profiles(app, old)
        candidate = metadata(app, profiles, state["device"], "")
        require(candidate["expires"] > time.time() + WINDOW, "New profiles expire too soon")
        require(phone(state) == actual, "Installation changed during signing")
        log("Installing verified build with expiry " + stamp(candidate["expires"]))
        result = wifi.dev("device", "install", "app", str(app), "--device", state["device"], timeout=180)
        candidate["url"] = receipt_url(result, state["device"])
        require(candidate["url"] != actual, "Install receipt did not change")
        # If Wi-Fi drops here, retry verification without another install.
        write("pending.json", candidate)
        require(phone(state) == candidate["url"], "Waiting for device to confirm installation")
        promote(candidate)
    finally:
        if not (ROOT / "pending.json").exists() and read("active.json")["build"] != app.parent.name:
            shutil.rmtree(app.parent)


def notify(test=False):
    # Static AppleScript, never interpolated command output or device input.
    text = ("Test notification. Automatic renewal alerts are enabled." if test else
            "Renewal needs attention. Connect your iPhone and check Bnana renewal status.")
    wifi.run("/usr/bin/osascript", "-e",
             'display notification "' + text + '" with title "Bnana renewal"', timeout=15)


def failed(state, message, now):
    record = read("failure.json") if (ROOT / "failure.json").exists() else {}
    count = record.get("count", 0) + 1
    record.update(count=count, error=message, time=now)
    write("failure.json", record)
    log("Attempt %d failed. %s" % (count, message))
    if (count >= 2 and now >= state["expires"] - 86400 and
            now - record.get("notified", 0) >= 12 * 3600):
        notify()
        record["notified"] = now
        write("failure.json", record)


def tick():
    state = read("active.json")
    request = ROOT / "renew-now"
    now = int(time.time())
    if (not request.exists() and not (ROOT / "pending.json").exists()
            and now < state["expires"] - WINDOW):
        return
    request.unlink(missing_ok=True)
    try:
        restore_cache()
        refresh(state)
    except Exception as exc:
        failed(state, reason(exc), now)
        raise


def reason(exc):
    if isinstance(exc, subprocess.CalledProcessError):
        return Path(exc.cmd[0]).name + " failed (exit %s)" % exc.returncode
    if isinstance(exc, ValueError):
        return str(exc)[:200]
    return type(exc).__name__


def agent():
    return dict(Label=LABEL, ProgramArguments=["/bin/zsh", "-df", str(ROOT / "bnana_due.zsh")],
                RunAtLoad=True, StartCalendarInterval={"Minute": 5}, ProcessType="Background",
                StandardOutPath=str(ROOT / "renewal.log"), StandardErrorPath=str(ROOT / "renewal.log"))


def enable(app, receipt):
    require(not PLIST.exists(), "Already enabled. Disable before updating the job.")
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    with exclusive():
        if app is None and receipt is None:
            state = read("active.json")
            saved = bundle(state)
            require(metadata(saved, wifi.verify(saved), state["device"], state["url"]) == state,
                    "Snapshot does not match saved state")
        else:
            require(app and receipt, "Supply both app and receipt")
            track(app, receipt)
        for name in SCRIPTS:
            write(name, (HERE / name).read_bytes())
            (ROOT / name).chmod(0o500)
        write("inputs.json", project_files(HERE.parent, ROOT / "inputs"))
        PLIST.parent.mkdir(parents=True, exist_ok=True)
        with PLIST.open("xb") as f:
            plistlib.dump(agent(), f)
        try:
            wifi.run("/bin/launchctl", "bootstrap", DOMAIN, PLIST)
        except Exception:
            PLIST.unlink()
            raise
    log("Enabled " + LABEL)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("enable", "track"):
        cmd = commands.add_parser(name)
        cmd.add_argument("app", type=Path, nargs="?" if name == "enable" else None)
        cmd.add_argument("receipt", type=Path, nargs="?" if name == "enable" else None)
    for name in ("tick", "renew-now", "status", "disable", "test-notification"):
        commands.add_parser(name)
    args = parser.parse_args()
    if args.command == "enable":
        enable(args.app, args.receipt)
    elif args.command == "status":
        print("LaunchAgent:", "configured" if PLIST.exists() else "disabled")
        if (ROOT / "active.json").exists():
            state = read("active.json")
            print("Snapshot:", bundle(state))
            print("Expires:", stamp(state["expires"]))
            print("Window starts:", stamp(state["expires"] - WINDOW))
            if (ROOT / "pending.json").exists():
                print("Waiting for installation confirmation")
            if (ROOT / "failure.json").exists():
                print("Last failure:", read("failure.json")["error"])
    elif args.command == "test-notification":
        notify(test=True)
    else:
        with exclusive():
            if args.command == "disable":
                wifi.run("/bin/launchctl", "bootout", DOMAIN, PLIST)
                PLIST.unlink()
                (ROOT / "renew-now").unlink(missing_ok=True)
                log("Disabled. Private snapshots retained.")
            elif args.command == "renew-now":
                write("renew-now", b"")
                wifi.run("/bin/launchctl", "kickstart", DOMAIN + "/" + LABEL)
            elif args.command == "track":
                track(args.app, args.receipt)
            else:
                tick()


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        sys.exit(reason(exc))
