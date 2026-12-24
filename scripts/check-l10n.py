#!/usr/bin/env python3
"""Check key alignment across LocalizationKey.swift and Localizable.strings."""
from collections import Counter
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
ENUM_FILE = ROOT / "Sources/StatusTrioCore/Localization/LocalizationKey.swift"
STRINGS_FILES = {
    "zh-Hans": ROOT / "Sources/StatusTrioCore/Resources/zh-Hans.lproj/Localizable.strings",
    "en": ROOT / "Sources/StatusTrioCore/Resources/en.lproj/Localizable.strings",
}

ENUM_RE = re.compile(r'^\s*case\s+\w+\s*=\s*"([^"]+)"', re.MULTILINE)
STR_RE = re.compile(r'^\s*"((?:\\.|[^"\\])*)"\s*=', re.MULTILINE)


def parse_keys(path: Path, pattern: re.Pattern[str]) -> tuple[set[str], list[str]]:
    text = path.read_text(encoding="utf-8")
    keys = pattern.findall(text)
    dups = sorted(k for k, c in Counter(keys).items() if c > 1)
    return set(keys), dups


def main() -> int:
    enum_keys, enum_dups = parse_keys(ENUM_FILE, ENUM_RE)
    issues: list[str] = []

    if enum_dups:
        issues.append(f"DUPLICATE [LocalizationKey]: {', '.join(enum_dups)}")

    for lang, path in STRINGS_FILES.items():
        keys, dups = parse_keys(path, STR_RE)
        if dups:
            issues.append(f"DUPLICATE [{lang}]: {', '.join(dups)}")
        missing = sorted(enum_keys - keys)
        extra = sorted(keys - enum_keys)
        if missing:
            issues.append(f"MISSING in {lang} ({len(missing)}): {', '.join(missing[:20])}{' ...' if len(missing) > 20 else ''}")
        if extra:
            issues.append(f"EXTRA in {lang} ({len(extra)}): {', '.join(extra[:20])}{' ...' if len(extra) > 20 else ''}")

    if not issues:
        print(f"OK: l10n aligned ({len(enum_keys)} keys across enum, zh-Hans, en)")
        return 0

    print(f"DIFF: {len(issues)} l10n issue(s):")
    for item in issues:
        print("  " + item)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
