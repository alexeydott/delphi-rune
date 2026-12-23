"""Locate this checkout's Win32 acceptance helpers independently of the current directory."""
from pathlib import Path


def acceptance_helpers(override: Path | None = None, *, origin: Path = Path(__file__)) -> Path:
    """An explicit directory wins; otherwise the nearest SDK checkout owns the tests."""
    if override is None:
        for root in origin.resolve().parents:
            if (root / "Cargo.toml").is_file() and (root / "sdk/rune_bridge_contract.json").is_file():
                candidate = root / "tests" / "acceptance"
                break
        else:
            raise FileNotFoundError("No delphi-rune checkout found. Pass --helpers PATH.")
    else:
        candidate = override.resolve()
    for name in ("native_gui_probe.py", "isolated_win32.py"):
        if not (candidate / name).is_file():
            raise FileNotFoundError(f"Missing acceptance helper: {candidate / name}")
    return candidate
