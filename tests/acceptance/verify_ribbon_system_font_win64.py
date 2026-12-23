"""Optional Win64 system-icon acceptance. No font install or redistribution."""
import argparse
import ctypes as C
import hashlib
import json
from pathlib import Path
import winreg


FAMILIES = ("Segoe Fluent Icons", "Segoe MDL2 Assets")
TREE = b'{"kind":"form","name":"Root","w":460,"h":180,"children":[{"kind":"ribbon","name":"Tools","w":460,"h":132}]}'


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--dll", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--require-both", action="store_true", help="Fail rather than skip if either Windows icon family is absent")
    opt = p.parse_args()
    lib, out = opt.dll.resolve(strict=True), opt.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    registry = set()
    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts") as key:
        for i in range(winreg.QueryInfoKey(key)[1]):
            name, _, _ = winreg.EnumValue(key, i)
            registry.add(name.casefold())
    installed = [name for name in FAMILIES if any(x.startswith(name.casefold() + " (") or x == name.casefold() for x in registry)]
    if opt.require_both and len(installed) != len(FAMILIES):
        raise RuntimeError(f"Missing optional system fonts: {set(FAMILIES) - set(installed)}")
    dll = C.CDLL(str(lib))
    ptr, text, num = C.c_void_p, C.c_char_p, C.c_uint32
    signatures = {"rune_host_create": ([ptr, ptr], ptr), "rune_host_destroy": ([ptr], C.c_int32),
                  "rune_bridge_load_tree": ([ptr, text], C.c_int),
                  "rune_bridge_ribbon_load_v1": ([ptr, text, text], C.c_int),
                  "rune_bridge_ribbon_patch_v1": ([ptr, text, text], C.c_int),
                  "rune_bridge_ribbon_get_v1": ([ptr, text, ptr, num, C.POINTER(num)], C.c_int),
                  "rune_bridge_render_headless_png": ([ptr, num, num, text], C.c_int)}
    for name, (args, ret) in signatures.items():
        f = getattr(dll, name)
        f.argtypes, f.restype = args, ret
    h = dll.rune_host_create(None, None)
    assert h and dll.rune_bridge_load_tree(h, TREE) == 0
    rows = []

    def snapshot():
        n = num()
        assert dll.rune_bridge_ribbon_get_v1(h, b"Tools", None, 0, C.byref(n)) == 0
        buf = C.create_string_buffer(n.value)
        assert dll.rune_bridge_ribbon_get_v1(h, b"Tools", buf, len(buf), C.byref(n)) == 0
        return json.loads(buf.value)

    def draw(name):
        path = out / (name + ".png")
        assert dll.rune_bridge_render_headless_png(h, 460, 180, str(path).encode()) == 0
        return hashlib.sha256(path.read_bytes()).hexdigest()

    try:
        for family in installed:
            # Documented assigned glyphs in both collections: Save E74E, More E712.
            xml = f'<customUI><ribbon><tabs><tab id="home" label="Home"><group id="actions" label="System font"><button id="system" label="System icon" size="large" imageFont="{family}" imageGlyph="&#xE74E;"/></group></tab></tabs></ribbon></customUI>'.encode()
            assert dll.rune_bridge_ribbon_load_v1(h, b"Tools", xml) == 0, family
            first = snapshot()
            assert first["controls"]["system"]["icon"]["family"].casefold() == family.casefold()
            key = family.replace(" ", "-")
            a = draw(key + "-save")
            patch = {"controls": [{"id": "system", "icon": {"kind": "font", "family": family, "glyph": "\ue712"}}]}
            assert dll.rune_bridge_ribbon_patch_v1(h, b"Tools", json.dumps(patch).encode()) == 0
            b = draw(key + "-more")
            assert a != b, f"Two distinct glyphs painted identically in {family}"
            before = snapshot()
            patch["controls"][0]["icon"]["glyph"] = "\U0010ffff"
            assert dll.rune_bridge_ribbon_patch_v1(h, b"Tools", json.dumps(patch).encode()) != 0
            assert snapshot() == before, "missing glyph replaced the active document"
            assert draw(key + "-after-rejection") == b
            rows.append({"family": family, "save_sha256": a, "more_sha256": b, "invalid_glyph_rejected": True})
            print("PASS", family, flush=True)
    finally:
        if dll.rune_host_destroy(h) != 0: raise RuntimeError("idle host was not consumed")
    (out / "report.json").write_text(json.dumps({"dll_sha256": hashlib.sha256(lib.read_bytes()).hexdigest(), "fonts": rows, "skipped": sorted(set(FAMILIES) - set(installed))}, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
