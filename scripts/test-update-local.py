"""Exercise update decisions without touching the installed application."""
import contextlib
import io
from pathlib import Path
import plistlib
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch

update = runpy.run_path(str(Path(__file__).with_name("update-local.py")))["install_verified"]
scope = update.__globals__


class UpdateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        local = root / ".local"
        local.mkdir()
        (local / "signing-id").write_text("1" * 40)
        self.status = dict(location="allowed", bluetooth="allowed", login="enabled")
        self.verify = Mock(return_value='identifier example and certificate leaf = H"11"')
        self.stop = Mock()
        self.swap = Mock()
        self.start = Mock(return_value=self.status)
        overrides = patch.dict(scope, ROOT=root, BACKUPS=local, APP=root / "app",
                               BUILD=root / "build", run=Mock(), verify=self.verify,
                               stop=self.stop, swap=self.swap, start=self.start,
                               prefs=Mock(return_value=plistlib.dumps({"appearance": 1})))
        overrides.start()
        self.addCleanup(overrides.stop)
        quiet = contextlib.redirect_stdout(io.StringIO())
        quiet.__enter__()
        self.addCleanup(quiet.__exit__, None, None, None)

    def test_changed_requirement_never_quits(self):
        self.verify.side_effect = ["old", "old", "new certificate leaf"]
        with self.assertRaises(ValueError):
            update(False)
        self.stop.assert_not_called()

    def test_migration_rejects_signed_app(self):
        with self.assertRaises(ValueError):
            update(True)
        self.stop.assert_not_called()

    def test_start_failure_swaps_back(self):
        self.start.side_effect = RuntimeError("timeout")
        with self.assertRaisesRegex(RuntimeError, "timeout"):
            update(False)
        self.assertEqual(self.swap.call_count, 2)
        self.assertEqual(self.swap.call_args_list[0], self.swap.call_args_list[1])

    def test_permission_review_keeps_new_version(self):
        self.status["location"] = "notDetermined"
        self.assertEqual(update(False), 2)
        self.swap.assert_called_once()

    def test_pending_power_approval_keeps_new_version(self):
        self.status["lowPower"] = "status-2"
        self.assertEqual(update(False), 2)
        self.swap.assert_called_once()

    def test_verified_power_service_passes(self):
        self.status["lowPower"] = "verified"
        self.assertEqual(update(False), 0)

    def test_power_helper_is_on_demand_only(self):
        name = "com.lingsmbp.StatusTrio.dev.redmiair.lowpower"
        path = Path(__file__).resolve().parents[1] / "Support/LowPower" / (name + ".plist")
        self.assertEqual(plistlib.loads(path.read_bytes()), {
            "Label": name, "BundleProgram": "Contents/Helpers/StatusTrioLowPower",
            "MachServices": {name: True}
        })

    def test_login_change_and_preferences(self):
        self.assertEqual(update(False), 0)
        self.status["login"] = "notRegistered"
        self.assertEqual(update(False), 2)
        scope["prefs"].side_effect = [plistlib.dumps({"appearance": 1}), plistlib.dumps({})]
        self.assertEqual(update(False), 2)

    def test_verify_command_supports_fast_mode(self):
        verify_cmd = scope["verify_command"]
        self.assertEqual(verify_cmd(False, ""), ["bash", "scripts/verify-local.sh", "full"])
        self.assertEqual(verify_cmd(True, ""), ["bash", "scripts/verify-local.sh", "fast"])
        self.assertEqual(
            verify_cmd(True, "PocketCardTests"),
            ["bash", "scripts/verify-local.sh", "fast", "PocketCardTests"],
        )


if __name__ == "__main__":
    unittest.main()
