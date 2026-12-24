"""Compare application sources across hosts, or local preferences before/after.
Only code digests should travel between machines. Keep preference stamps local.
"""
import hashlib
from pathlib import Path
import plistlib
import subprocess
import sys


def stamp():
    root = Path(__file__).resolve().parents[1]
    digest = hashlib.sha256()
    for name in ("Sources", "Support", "Package.swift", "build.sh", "scripts"):
        base = root / name
        for p in sorted(base.rglob("*")) if base.is_dir() else [base]:
            if p.name == ".DS_Store" or "__pycache__" in p.parts or p.is_dir():
                continue
            digest.update(str(p.relative_to(root)).encode() + b"\0")
            digest.update(hashlib.sha256(p.read_bytes()).digest())
    return digest.hexdigest()


def local():
    data = subprocess.check_output(["defaults", "export", "com.lingsmbp.StatusTrio.dev.redmiair", "-"])
    prefs = {k: v for k, v in plistlib.loads(data).items() if not k.startswith(("NS", "Apple"))}
    digest = hashlib.sha256(plistlib.dumps(prefs, fmt=plistlib.FMT_BINARY))
    state = Path.home() / "Projects/mac-control/.state"
    for key in ("terminal-devices.json", "redmi-lan-uid", "redmi-usb.sha256"):
        path = state / key
        digest.update(key.encode())
        digest.update(hashlib.sha256(path.read_bytes()).digest() if path.is_file() else b"-")
    return digest.hexdigest()


if __name__ == "__main__":
    if sys.argv[1:] == ["source"]:
        print(stamp())
    elif sys.argv[1:] == ["local"]:
        print(local())
    else:
        sys.exit("usage: check-host-release.py source|local")
