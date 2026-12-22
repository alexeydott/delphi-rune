from pathlib import Path
import os
HERE=Path(__file__).resolve().parent
PROJECT=next(p for p in HERE.parents if (p/"Cargo.toml").is_file() and (p/"tests/acceptance/native_gui_probe.py").is_file())
def get_work_path():
    root=(PROJECT/"target").resolve()
    value=Path(os.environ["RUNE_FEATURE_ACCEPTANCE_DIR"]) if os.environ.get("RUNE_FEATURE_ACCEPTANCE_DIR") else root/"feature-acceptance"
    value=value.resolve()
    if value==root or root not in value.parents:raise ValueError("RUNE_FEATURE_ACCEPTANCE_DIR must be a dedicated subdirectory of this repository's target")
    return value
WORK=get_work_path()
