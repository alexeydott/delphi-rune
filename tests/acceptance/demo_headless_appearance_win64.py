"""Verify the installed Win64 headless EXE on both real paths, without displaying a window.

Usage: python -B tests/acceptance/demo_headless_appearance_win64.py --bin build/win64 --out <new-directory>
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
from PIL import Image

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    ns = parser.parse_args()
    base = ns.bin.resolve(strict=True)
    out = ns.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    exe = (base / "RuneHeadlessDemo.exe").resolve(strict=True)
    dll = (base / "rune_bridge.dll").resolve(strict=True)
    env = {**os.environ, "RUNE_BRIDGE_LIB_PATH": str(dll)}
    def run(args, cwd):
        return subprocess.run([str(exe), *args], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=30)
    def digest(p):
        with p.open("rb") as f:
            return hashlib.file_digest(f, "sha256").hexdigest()
    results = {"exe_sha256": digest(exe), "dll_sha256": digest(dll), "paths": {}}
    expected = {"dark": (21, 26, 34), "light": (247, 248, 251)}
    for kind in ("headless", "fmx"):
        samples = {}
        for mode in ("light", "dark", "system"):
            dest = out / (kind + "-" + mode)
            dest.mkdir()
            r = run((["--fmx"] if kind == "fmx" else []) + ["--theme", mode], dest)
            assert r.returncode == 0, (kind, mode, r.returncode, r.stdout)
            p = dest / (kind + "_preview.png")
            with Image.open(p) as original:
                assert original.format == "PNG" and original.size == (640, 400), p
                im = original.convert("RGB")
                corner = im.getpixel((1,1))
                if mode in expected:
                    assert corner == expected[mode], (kind, mode, corner)
                else:
                    assert corner in expected.values(), (kind, mode, corner)
                header = im.getpixel((560,45))
                # Explicit FMX artwork is not a palette slot.
                if kind == "fmx":
                    assert header == (34,48,74), (kind, mode, header)
                samples[mode] = {"corner": corner, "header": header, "png_sha256": digest(p)}
        assert samples["light"]["png_sha256"] != samples["dark"]["png_sha256"], kind
        if kind == "headless":
            assert samples["light"]["header"] != samples["dark"]["header"], samples
        results["paths"][kind]=samples
    dest=out/"invalid"; dest.mkdir()
    for args in (["--theme"], ["--theme","typo"], ["--theme","light","--theme","dark"], ["--fmx","--fmx"]):
        r=run(args,dest)
        assert r.returncode != 0 and not list(dest.iterdir()), (args,r.returncode)
    results["invalid_arguments"]=4
    (out/"report.json").write_text(json.dumps(results,indent=2),encoding="utf-8")
    print("PASS 6 real PNG exports, authored FMX colour, palette change, 4 invalid arguments")

if __name__ == "__main__":
    main()
