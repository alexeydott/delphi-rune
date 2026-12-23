"""Path-only regressions for worktrees and exported source trees; no GUI is opened."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from repo_paths import acceptance_helpers


class AcceptancePathTests(unittest.TestCase):
    def test_checked_in_checkout(self):
        self.assertTrue((acceptance_helpers() / "native_gui_probe.py").is_file())

    def test_nearest_checkout_owns_helpers(self):
        with TemporaryDirectory() as tmp:
            outer = Path(tmp) / "outer"
            inner = outer / "nested" / "worktree"
            for root in (outer, inner):
                (root / "sdk").mkdir(parents=True)
                (root / "sdk/rune_bridge_contract.json").write_text("{}", encoding="ascii")
                (root / "Cargo.toml").touch()
            helpers = outer / "tests" / "acceptance"
            helpers.mkdir(parents=True)
            for name in ("native_gui_probe.py", "isolated_win32.py"):
                (helpers / name).touch()
            source = inner / "elsewhere" / "probe.py"
            with self.assertRaisesRegex(FileNotFoundError, "Missing acceptance helper"):
                acceptance_helpers(origin=source)
            self.assertEqual(acceptance_helpers(helpers, origin=source), helpers.resolve())

    def test_missing_checkout(self):
        with TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(FileNotFoundError, "Pass --helpers"):
                acceptance_helpers(origin=Path(tmp) / "probe.py")

if __name__ == "__main__":
    unittest.main()
