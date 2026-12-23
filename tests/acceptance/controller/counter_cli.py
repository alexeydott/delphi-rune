"""Only a no-argument invocation of the counter may open a GUI."""
import os
from pathlib import Path
import subprocess


def check_counter_cli(executable, work):
    work = Path(work)
    work.mkdir(parents=True, exist_ok=False)
    # Existing incompatible image: argument-only operations must finish BEFORE a native call.
    sentinel = work / "not-a-rune-library"
    sentinel.write_bytes(b"not an executable")
    env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(sentinel.resolve()), DISPLAY="")
    receipt = {}
    invalid = {"missing-file": ["--headless-out"], "typo": ["--headles-out", "would.png"],
               "empty-file": ["--headless-out", ""], "extra": ["--headless-out", "would.png", "extra"],
               "unknown": ["--unknown"], "help-extra": ["--help", "extra"],
               "option-as-file": ["--headless-out", "--help"]}
    for kind, args in {"help": ["--help"], **invalid}.items():
        p = subprocess.run([executable, *args], cwd=work, env=env, capture_output=True, timeout=8,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        wanted, other = (p.stdout, p.stderr) if kind == "help" else (p.stderr, p.stdout)
        if p.returncode != (0 if kind == "help" else 2) or b"Usage: RuneControllerDemo" not in wanted or other:
            raise RuntimeError(f"{kind}: {p.returncode}; stdout={p.stdout!r}; stderr={p.stderr!r}")
        receipt["cli/" + kind] = p.returncode
    if list(work.iterdir()) != [sentinel]:
        raise RuntimeError("An argument-only invocation created an unintended output")
    return receipt
