"""Check the matching packaged Win64 controller and VCL DFM projection without opening a window."""
import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import zlib

from counter_cli import check_counter_cli


def png(path, width, height):
    data = path.read_bytes()
    sig = b"\x89PNG\r\n\x1a\n"
    if (data[:8] != sig or len(data) < 45 or data[8:16] != b"\x00\x00\x00\rIHDR"
            or struct.unpack(">II", data[16:24]) != (width, height)
            or int.from_bytes(data[29:33], "big") != zlib.crc32(data[12:29])
            or data[-12:] != b"\x00\x00\x00\x00IEND\xaeB`\x82"):
        raise ValueError(f"Invalid or unexpected PNG: {path.name}")
    return data


def verify(bin_dir, out):
    dll = (bin_dir / "rune_bridge.dll").resolve(strict=True)
    env = dict(os.environ, RUNE_BRIDGE_LIB_PATH=str(dll))
    projection = out / "dfm"
    def launch(name, *args):
        exe = (bin_dir / (name + ".exe")).resolve(strict=True)
        p = subprocess.run([str(exe), *map(str,args)], cwd=out, env=env, capture_output=True,
                           timeout=60, creationflags=getattr(subprocess,"CREATE_NO_WINDOW",0))
        if p.returncode:
            reason = (projection / "failure.txt").read_text(encoding="utf-8-sig") if (projection / "failure.txt").is_file() else ""
            raise ValueError(f"{name} returned {p.returncode}: {reason or p.stderr[-2000:].decode(errors='replace')}")
    check_counter_cli(bin_dir / "RuneControllerDemo.exe", out / "counter-cli")
    launch("RuneControllerDemo", "--headless-out", out / "counter.png")
    unicode_output = out / "\u0441\u0447\u0451\u0442\u0447\u0438\u043a \u5de5.png"
    launch("RuneControllerDemo", "--headless-out", unicode_output)
    png(unicode_output, 480, 160)
    png(out / "counter.png", 480, 160)
    launch("RuneProjectionVcl", "--self-test", projection)
    if not (projection / "selftest.txt").read_text(encoding="utf-8-sig").startswith("PASS:"):
        raise ValueError("Missing Delphi DFM self-test result")
    state = json.loads((projection / "state.json").read_text(encoding="utf-8-sig"))
    if state["vcl_shows"] != 0 or state["vcl_window_visible"] or state["forbidden"] != 0:
        raise ValueError("The invisible source form was shown or a blocked callback was invoked")
    if png(projection/"before.png",510,300) == png(projection/"after.png",510,300):
        raise ValueError("The projection did not change after its model was edited")
    print("PASS: controller headless PNG; actual DFM state, hidden source form and changed projected output")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", type=Path, required=True, help="directory with both EXEs and the matching DLL")
    dest = parser.add_mutually_exclusive_group(required=True)
    dest.add_argument("--work-parent", type=Path, help="existing parent for self-cleaning temporary test output")
    dest.add_argument("--out", type=Path, help="new directory for keeping this run's output")
    args = parser.parse_args()
    bin_dir = args.bin.resolve(strict=True)
    if args.out:
        out = args.out.resolve()
        out.mkdir(parents=True, exist_ok=False)
        verify(bin_dir,out)
    else:
        with tempfile.TemporaryDirectory(prefix="win64-controller-check-",dir=args.work_parent.resolve(strict=True)) as tmp:
            verify(bin_dir,Path(tmp))
