r"""Typed Pascal MFC resource round trip and independent headless pixel oracle.

The fixture is original synthetic MFC (no third-party bitmaps, network or fonts).
The probe supplies two original striped PNGs at the Delphi resolver boundary.
It imports the converted XML via both overloads of TRuneRibbon.LoadXml. Both
the gallery and a separate button use the blue tile; only the button is patched.

Build from the checkout root; use temporary output *in the project*. For FPC:

  mkdir -p target/mfc-probe/units
  fpc -Mdelphiunicode -B -Fudelphi -FUtarget/mfc-probe/units \
    -FEtarget/mfc-probe tests/acceptance/RuneMfcAssetBridgeProbe.dpr

For Delphi, run in a RAD Studio Win64 command prompt (after rsvars.bat):

  mkdir target\mfc-probe\units
  dcc64 -B -NSSystem;Winapi;System.Win;Data;Xml -Udelphi -Etarget\mfc-probe ^
    -N0target\mfc-probe\units tests\acceptance\RuneMfcAssetBridgeProbe.dpr

Run with Python 3 and Pillow. Use the actual library file, full SHA256 and an
empty output directory. Example on Windows (one command, split for display):

  python -B tests/acceptance/verify_mfc_asset_bridge.py
    --probe target/mfc-probe/RuneMfcAssetBridgeProbe.exe
    --library build/win64/rune_bridge.dll --sha256 <full-library-sha256>
    --out target/mfc-probe/result

On Linux omit .exe and pass the built librune_bridge.so. No display is needed.
The receipt records actual image dimensions, changed box, causal color counts
and byte hashes of the test executable, source and PNGs; not a GUI/scanout test.
"""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import subprocess

from PIL import Image, ImageChops


FIXTURE = Path(__file__).with_name("MfcOwnerTiles.mfcribbon-ms")
FIXTURE_SHA256 = "e46dacf512184ae17ebe2cb59ac0d17dd29de458a131b89e7fe2c616d18b54d7"
WARM_ENDPOINTS = ((254, 184, 100), (253, 45, 38))
COOL_ENDPOINTS = ((98, 204, 238), (20, 110, 220))


def digest(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def require(value, message):
    if not value:
        raise ValueError(message)


def pix(image):
    if hasattr(image, "get_flattened_data"):
        return image.get_flattened_data()
    return image.getdata()


def verify_pair(out, case):
    files = [out / f"{case}-{when}.png" for when in ("before", "after")]
    with Image.open(files[0]) as l, Image.open(files[1]) as r:
        require(l.format == r.format == "PNG", "unexpected screenshot format")
        require(l.size == r.size == (1120, 300), "wrong physical headless surface")
        before, after = l.convert("RGB"), r.convert("RGB")
    bbox = ImageChops.difference(before, after).getbbox()
    require(bbox is not None, f"{case}: patch produced no visible difference")
    x0, y0, x1, y1 = bbox
    require(4 <= x1 - x0 <= 32 and 4 <= y1 - y0 <= 32, f"{case}: broad or empty patch {bbox}")
    before_crop, after_crop = before.crop(bbox), after.crop(bbox)
    whole = Counter(pix(before))
    bc = Counter(pix(before_crop))
    ac = Counter(pix(after_crop))
    for rgb in WARM_ENDPOINTS + COOL_ENDPOINTS:
        require(whole[rgb] - bc[rgb] >= 8, f"{case}: tile endpoint missing outside patched button: {rgb}")
    for cool in COOL_ENDPOINTS:
        require(bc[cool] >= 4 and not ac[cool], f"{case}: old blue button pixels not replaced")
    for warm in WARM_ENDPOINTS:
        require(not bc[warm] and ac[warm] >= 4, f"{case}: new red button pixels absent")
    # Count original blue and interpolated blues now occupied by warm artwork.
    changed = sum((old[2] > old[0] + 70 and old[2] > 170
                  and new[0] > new[2] + 70 and new[0] > 230)
                  for old, new in zip(pix(before_crop), pix(after_crop)))
    require(changed >= 16, f"{case}: too few causal blue-to-red pixels ({changed})")
    return {"case": case, "before_sha256": digest(files[0]), "after_sha256": digest(files[1]),
            "changed_box": list(bbox), "blue_to_red": changed,
            "changed_pixels": sum(a != b for a, b in zip(pix(before_crop), pix(after_crop)))}


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for key in ("probe", "library", "out"):
        p.add_argument("--" + key, type=Path, required=True)
    p.add_argument("--sha256", required=True, help="exact expected SHA-256 of DLL/SO")
    args = p.parse_args()
    probe = args.probe.resolve(strict=True)
    lib = args.library.resolve(strict=True)
    pin = args.sha256.lower()
    require(re.fullmatch(r"[a-f0-9]{64}", pin) and digest(lib) == pin, "library pin mismatch")
    require(digest(FIXTURE) == FIXTURE_SHA256, "fixture bytes changed")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    require(not any(out.iterdir()), "output directory must be empty")
    run = subprocess.run([str(probe), str(lib), str(FIXTURE.resolve()), str(out)],
                         capture_output=True, timeout=60, check=False)
    require(run.returncode == 0 and b"PASS: typed Pascal" in run.stdout,
            f"Pascal probe failed ({run.returncode}): {(run.stdout + run.stderr)[-1500:]!r}")
    rows = [verify_pair(out, case) for case in ("equal", "different")]
    require(rows[0]["blue_to_red"] > rows[1]["blue_to_red"],
            "non-square source unexpectedly covers as many pixels as the square source")
    receipt = {"schema": 1, "library_sha256": pin, "library_file": lib.name,
               "probe_sha256": digest(probe), "fixture_sha256": FIXTURE_SHA256,
               "source_png_dimensions": [[[8, 8], [8, 8]], [[8, 8], [13, 9]]],
               "source_png_sha256": {
                   "warm": "e20397f54858b9c5d4b2c068ec2bb0f21c6ea67aec125cc128e42c772349dcc4",
                   "cool_equal": "021464562c26233daff19213a59b758014c290c7d91c00d92daa8ed82cbb1d0c",
                   "cool_different": "934b0c811cb9700a1104815b305522e023da47a52818e5d1096ca376f1d4cc59"},
               "negative_cases": ["no resolver", "same resource IDs in different source bytes"],
               "render": "headless 1120x300; same process, before/after command patch",
               "results": rows}
    (out / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, separators=(",", ":")))


if __name__ == "__main__":
    main()
