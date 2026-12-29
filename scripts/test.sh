#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

cd "$PROJECT_ROOT"

if [[ "${STATUS_TRIO_ALLOW_VISIBLE_UI_TESTS:-0}" == "1" ]]; then
    echo "Visible AppKit UI tests enabled: this run may display windows and menu-bar items."
else
    echo "Visible AppKit UI tests are skipped; non-UI tests retain their normal assertions."
    echo "Live UI coverage requires a separately authorized session (STATUS_TRIO_ALLOW_VISIBLE_UI_TESTS=1)."
fi

# Enforce the AGENTS.md rule the CI toolchain needs: never pass an
# actor-isolated method as a function value (docs/swift-ci-compatibility.md).
# Unconditional, so a filtered run still enforces the rule even though
# ForbiddenPatternGuardTests is filtered out.
if [[ "${STATUS_TRIO_SKIP_FORBIDDEN_SCAN:-0}" != "1" ]]; then
    bash "$SCRIPT_DIR/check-forbidden-patterns.sh"
fi

# Enable process-level parallelism for XCTest by default; set
# STATUS_TRIO_TEST_PARALLEL=0 to force serial execution when diagnosing flake.
PARALLEL_ARGS=()
if [[ "${STATUS_TRIO_TEST_PARALLEL:-1}" == "1" ]]; then
    PARALLEL_ARGS+=(--parallel)
elif [[ "${STATUS_TRIO_TEST_PARALLEL:-1}" == "0" ]]; then
    # Explicit serial mode also avoids contention among Swift Testing suites.
    PARALLEL_ARGS+=(--no-parallel)
fi

# cfprefsd can re-create removed suites after test teardown. Include XCTest
# workers that do not inherit the runner's environment. Never sweep old files.
FILTER_LOG=""
suite_snapshot="$(mktemp "${TMPDIR:-/tmp}/StatusTrioSuites.XXXXXX")"
test_suites() {
    python3 - "$suite_snapshot" "$1" <<'PYTHON'
import re, subprocess, sys, time
from pathlib import Path
snapshot = Path(sys.argv[1])
prefs = Path.home() / "Library/Preferences"
pattern = re.compile(r"StatusTrioCoreTests\.[\w.-]+\.[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}(?:\.target)?\.plist")
def suites():
    return {p.name for p in prefs.glob("StatusTrioCoreTests.*.plist") if pattern.fullmatch(p.name)}
if sys.argv[2] == "before":
    snapshot.write_text("\n".join(suites()))
else:
    import os
    wait_seconds = float(os.environ.get("STATUS_TRIO_TEST_CLEANUP_WAIT", "1"))
    if wait_seconds > 0:
        time.sleep(wait_seconds)
    previous = set(snapshot.read_text().splitlines())
    running = subprocess.check_output(["ps", "-axo", "comm="], text=True)
    if not any(Path(line.strip()).name in {"xctest", "swiftpm-testing-helper", "StatusTrioPackageTests"}
               for line in running.splitlines()):
        for name in suites() - previous:
            path = prefs / name
            if not path.is_symlink() and path.is_file() and path.stat().st_birthtime >= snapshot.stat().st_birthtime:
                path.unlink(missing_ok=True)
PYTHON
}
test_suites before
cleanup_test_suites() {
    if [[ -n "$FILTER_LOG" ]]; then rm -f "$FILTER_LOG"; fi
    test_suites after
    rm -f "$suite_snapshot"
}
trap cleanup_test_suites EXIT

if [[ $# -gt 0 ]]; then
    FILTER_LOG="$(mktemp "${TMPDIR:-/tmp}/StatusTrioFilteredTest.XXXXXX")"
    set +e
    swift test ${PARALLEL_ARGS[@]+"${PARALLEL_ARGS[@]}"} --filter "$1" 2>&1 | tee "$FILTER_LOG"
    TEST_STATUS="${PIPESTATUS[0]}"
    set -e
    if [[ "$TEST_STATUS" -ne 0 ]]; then
        exit "$TEST_STATUS"
    fi
    if grep -Fq "No matching test cases were run" "$FILTER_LOG"; then
        echo "Error: Swift test filter matched no test cases: $1" >&2
        exit 1
    fi
else
    swift test ${PARALLEL_ARGS[@]+"${PARALLEL_ARGS[@]}"}
fi
