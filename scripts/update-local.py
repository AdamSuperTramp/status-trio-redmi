"""Update the installed daily app only after full verification. macOS, Python 3."""
import argparse
import ctypes
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
APP = Path("/Applications/Status Trio Redmi.app")
BUILD = ROOT / "dist" / APP.name
BUNDLE = "com.lingsmbp.StatusTrio.dev.redmiair"
BACKUPS = ROOT / ".local/updates"


def output(*args):
    return subprocess.check_output(args).decode().strip()


def run(*args):
    subprocess.run(args, check=True)


def verify(app, pin=None):
    if app.is_symlink() or not app.is_dir():
        raise ValueError("Expected a real app directory")
    req = f'identifier "{BUNDLE}"'
    if pin:
        req += f' and certificate leaf = H"{pin}"'
    run("codesign", "--verify", "--strict", "--deep", "-R=" + req, app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != BUNDLE or info["CFBundleExecutable"] != "StatusTrio":
        raise ValueError("Unexpected app")
    return subprocess.check_output(["codesign", "-dr", "-", app],
                                   stderr=subprocess.STDOUT).decode().split("designated => ")[1].strip()


def pids():
    target = str(APP / "Contents/MacOS/StatusTrio")
    return [int(row.split()[0]) for row in output("ps", "-axo", "pid=,comm=").splitlines()
            if row.strip() and row.strip().partition(" ")[2].strip() == target]


def stop():
    for pid in pids():
        js = f'''ObjC.import("AppKit");
        var app = $.NSRunningApplication.runningApplicationWithProcessIdentifier({pid});
        if (app.bundleIdentifier.js !== "{BUNDLE}" || !app.terminate) throw Error("Quit failed")'''
        run("osascript", "-l", "JavaScript", "-e", js)
    for _ in range(50):
        if not pids():
            return
        time.sleep(.2)
    raise RuntimeError("App did not quit cleanly")


def swap(other):
    # Atomic exchange on the same APFS volume, including on rollback.
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    if rename(os.fsencode(APP), os.fsencode(other), 0x2):
        raise OSError(ctypes.get_errno(), "RENAME_SWAP failed")


def start():
    nonce = str(uuid.uuid4()).upper()
    report = Path.home() / "Library/Caches" / f"StatusTrio-{nonce}.json"
    flags = ["--enable-panel-low-power"] if os.environ.get("TRIO_ENABLE_LOW_POWER") == "1" else []
    run("open", APP, "--args", "--update-check", nonce, *flags)
    for _ in range(720 if flags else 100):
        if report.exists():
            status = json.loads(report.read_text())
            report.unlink()
            if pids() == [int(status["pid"])]:
                return status
            raise RuntimeError("Unexpected running app")
        time.sleep(.25)
    raise RuntimeError("No startup report")


def prefs():
    return subprocess.check_output(["defaults", "export", BUNDLE, "-"])


def check(status, before, previous):
    issues = []
    if "lowPower" in status:
        print("Low power service:", status["lowPower"])
        if status["lowPower"] != "verified":
            issues.append("lowPower")
    for key in ("location", "bluetooth", "login"):
        print(key, status[key])
        if key == "login":
            if status[key] == "requiresApproval" or (
                    previous == "enabled" and status[key] != "enabled"):
                issues.append(key)
        elif status[key] != "allowed":
            issues.append(key)
    after = plistlib.loads(prefs())
    changed = [k for k, v in plistlib.loads(before).items()
               if not k.startswith(("NS", "Apple")) and after.get(k) != v]
    if changed:
        print("Changed preference keys:", ", ".join(changed))
        issues.append("preferences")
    return issues


def install_verified(migrate):
    pin = (ROOT / ".local/signing-id").read_text().strip()
    if not re.fullmatch("[A-Fa-f0-9]{40}", pin):
        raise ValueError("Missing or invalid signing fingerprint")
    old = verify(APP)
    if migrate:
        if not old.startswith("cdhash "):
            raise ValueError("Migration is only for an ad hoc installation")
    else:
        verify(APP, pin)
    new = verify(BUILD, pin)
    if "certificate leaf" not in new or (not migrate and old != new):
        raise ValueError("Designated requirement changed")
    last = BACKUPS / "last-login"
    previous = last.read_text().strip() if last.exists() else None
    backup = Path(tempfile.mkdtemp(dir=BACKUPS, prefix=time.strftime("%Y%m%d-%H%M%S-")))
    print("Backup:", backup, flush=True)
    run("ditto", "-c", "-k", "--keepParent", APP, backup / "app.zip")
    before = prefs()
    (backup / "preferences.plist").write_bytes(before)
    with tempfile.TemporaryDirectory(dir=APP.parent, prefix=".trio-") as tmp:
        staged = Path(tmp) / APP.name
        run("ditto", BUILD, staged)
        if verify(staged, pin) != new or verify(APP) != old:
            raise ValueError("Installation changed during update")
        stop()
        exchanged = False
        try:
            swap(staged)
            exchanged = True
            verify(APP, pin)
            status = start()
        except BaseException:
            if exchanged:
                stop()
                swap(staged)
            run("open", APP)
            raise
    issues = check(status, before, previous)
    last.write_text(status["login"])
    # Limit storage to the latest three completed updates. Leave failed attempts alone.
    (backup / "complete").touch()
    for done in sorted(BACKUPS.glob("20??????-??????-*/complete"))[:-3]:
        folder = done.parent
        if folder.is_symlink() or {p.name for p in folder.iterdir()} != {
                "app.zip", "preferences.plist", "complete"}:
            continue
        for name in ("app.zip", "preferences.plist", "complete"):
            (folder / name).unlink()
        folder.rmdir()
    if issues:
        print("Installed. Review:", ", ".join(issues))
        return 2
    print("Installed and checked.")
    return 0


def verify_command(fast, test_filter):
    if fast:
        cmd = ["bash", "scripts/verify-local.sh", "fast"]
        if test_filter:
            cmd.append(test_filter)
        return cmd
    return ["bash", "scripts/verify-local.sh", "full"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--migrate-adhoc", action="store_true")
    parser.add_argument(
        "--fast",
        action="store_true",
        help="Incremental debug build + optional filtered tests; preserves signing, atomic swap, and startup checks.",
    )
    parser.add_argument(
        "--filter",
        dest="test_filter",
        default="",
        help="Optional swift test filter used with --fast (e.g. PocketCardTests).",
    )
    args = parser.parse_args()
    if args.test_filter and not args.fast:
        parser.error("--filter requires --fast")
    os.chdir(ROOT)
    BACKUPS.mkdir(parents=True, exist_ok=True, mode=0o700)
    started = time.monotonic()
    with (BACKUPS / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if not (ROOT / ".local/signing-id").is_file():
            parser.error("Configure .local/signing-id first")
        if not args.fast:
            run("python3", "scripts/test-update-local.py")
        run(*verify_command(args.fast, args.test_filter))
        code = install_verified(args.migrate_adhoc)
        mode = "fast" if args.fast else "full"
        print(f"Update ({mode}) finished in {time.monotonic() - started:.1f}s.")
        raise SystemExit(code)
