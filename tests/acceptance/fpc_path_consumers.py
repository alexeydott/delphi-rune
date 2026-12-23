"""Exercise the real controller and isolate the FPC environment/argv boundary."""
import os
from pathlib import Path
import struct
import subprocess

from controller.counter_cli import check_counter_cli


def compile_program(source, sdk, folder, *flags):
    units = folder / "units"
    units.mkdir(parents=True)
    cmd = ["fpc", "-B", "-O2", *flags, "-Fu" + str(sdk / "delphi"), "-Fi" + str(sdk / "delphi"),
           "-FU" + str(units), "-FE" + str(folder), str(source)]
    p = subprocess.run(cmd, cwd=folder, capture_output=True, timeout=90)
    if p.returncode:
        raise RuntimeError((p.stdout + p.stderr).decode("utf-8", "replace"))
    return os.fsencode(folder / source.stem)


def check_controller_paths(sdk, ascii_lib, work):
    # The preexisting hard-link and our two distinct absolute names refer to the same genuine leaf.
    unicode_dir = work / "Rune Ж 工 space"
    unicode_dir.mkdir()
    module = unicode_dir / "librune_bridge.so"
    os.link(ascii_lib, module)
    filename, directory = os.fsencode(module), os.fsencode(unicode_dir)
    ascii_filename = os.fsencode(ascii_lib)
    probe_source = Path(__file__).with_name("RunePosixPathProbe.dpr")
    probes = {"bare": compile_program(probe_source, sdk, work / "probe-bare"),
              "wide": compile_program(probe_source, sdk, work / "probe-wide", "-dTEST_WIDE_MANAGER")}
    controller = compile_program(sdk / "examples/pascal/RuneControllerDemo/RuneControllerDemo.dpr",
                                 sdk, work / "controller")
    bad = os.fsencode(work) + b"/bad-\xff"
    wrong_so = work / "existing-not-a-library.so"
    wrong_so.write_bytes(b"not an ELF")
    cases = {
        # API, RUNE_BRIDGE_LIB_PATH, PATH, expected loaded name, expected failure (if any).
        "env-file": ("auto", filename, b"", filename, None),
        "env-directory": ("auto", directory, b"", filename, None),
        "env-before-path": ("auto", filename, os.fsencode(ascii_lib.parent), filename, None),
        "path": ("auto", b"", directory, filename, None),
        "invalid-path-element-then-valid": ("auto", b"", b".::" + bad + b":" + directory, filename, None),
        "missing-env-then-valid-path": ("auto", os.fsencode(work / "absent.so"), directory, filename, None),
        "direct-before-invalid-env": ("direct", bad, b"", filename, None),
        "invalid-env-no-fallback": ("auto", bad, directory, filename, b"not valid UTF-8"),
        "wrong-existing-env-no-fallback": ("auto", os.fsencode(wrong_so), directory, filename, b"status 126"),
        "ascii": ("auto", ascii_filename, b"", ascii_filename, None),
    }
    receipt = check_counter_cli(controller, work / "counter-cli")
    for locale in ("C", "C.UTF-8"):
        env = dict(os.environb)
        env.update({b"LC_ALL": locale.encode(), b"LANG": locale.encode()})
        env.pop(b"LD_LIBRARY_PATH", None)
        for label, probe in probes.items():
            for case, (mode, var, paths, expected, error) in cases.items():
                env.update({b"RUNE_BRIDGE_LIB_PATH": var, b"PATH": paths})
                p = subprocess.run([probe, mode.encode(), expected], env=env, cwd=work, capture_output=True, timeout=25)
                transcript = (p.stdout + p.stderr).strip()
                ok = (p.returncode == 0 and transcript == b"OK: exact module") if error is None else (
                    p.returncode != 0 and error in transcript)
                if not ok:
                    raise RuntimeError(f"{locale}/{label}/{case}: {p.returncode} {transcript!r}")
                receipt[f"{locale}/{label}/{case}"] = p.returncode
        env.update({b"RUNE_BRIDGE_LIB_PATH": filename, b"PATH": b"/usr/bin:/bin"})
        out = work / ("controller-output-" + locale)
        out.mkdir()
        name = "счётчик 工.png".encode()
        p = subprocess.run([controller, b"--headless-out", name], env=env, cwd=out, capture_output=True, timeout=30)
        listing = os.listdir(os.fsencode(out))
        if p.returncode or listing != [name]:
            raise RuntimeError(f"{locale}: counter returned {p.returncode}; exact filenames {listing!r}; {p.stderr!r}")
        data = (out / os.fsdecode(name)).read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24 or struct.unpack(">II", data[16:24]) != (480, 160):
            raise RuntimeError(f"{locale}: not a 480x160 PNG")
        receipt[f"{locale}/counter/unicode-output"] = 0
        # Reject malformed byte sequences without creating a lossy substitute, even if writable.
        for category, token in {"invalid": b"\xff", "overlong": b"\xc0\xaf", "surrogate": b"\xed\xa0\x80",
                                "truncated": b"\xe2\x82", "out-of-range": b"\xf4\x90\x80\x80"}.items():
            p = subprocess.run([controller, b"--headless-out", token + b".png"], env=env, cwd=out,
                               capture_output=True, timeout=30)
            if p.returncode == 0 or b"must be valid UTF-8" not in p.stderr or os.listdir(os.fsencode(out)) != [name]:
                raise RuntimeError(f"{locale}/{category}: return {p.returncode}; {p.stderr!r}")
            receipt[f"{locale}/counter/{category}"] = p.returncode
    return receipt
