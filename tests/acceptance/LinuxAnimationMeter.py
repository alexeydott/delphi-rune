#!/usr/bin/env python3
"""Check the real opt-in animation frame export on a process-owned, CPU X11 window."""
from __future__ import annotations

import ctypes as C
import hashlib
import json
from pathlib import Path
import sys
import threading

from LinuxRibbonX11 import Window, private_x11
from verify_controls_wave4 import Host

TITLE = "Rune SDK X11 frame meter"
ABI_NO_SCOPE = 1
CONTROL = "rune_bridge_animation_bench_stats_v1"
QUERY = C.CFUNCTYPE(C.c_int32, C.c_void_p)
RED = 0xff3851
BLUE = 0x3278df


def need(ok, message):
    if not ok:
        raise AssertionError(message)


def app(library, trace):
    # The driver first verifies the exact current ABI exports and fingerprint
    # without creating a host. This process then maps the same absolute ELF.
    owner = Host(library, {})
    stats = owner.bind(CONTROL, C.c_int32, C.POINTER(C.c_uint64), C.c_void_p,
                       C.c_uint32, C.POINTER(C.c_uint32))
    drawn, n = C.c_uint64(123456), C.c_uint32(654321)
    def inactive():
        count, needed = C.c_uint64(123456), C.c_uint32(654321)
        rc = stats(C.byref(count), None, 0, C.byref(needed))
        need((rc, count.value, needed.value) == (ABI_NO_SCOPE, 123456, 654321),
             "inactive or foreign-thread meter returned fabricated measurements")
        return rc
    def write(value):
        with trace.open("a", encoding="utf-8") as f:
            print(json.dumps(value), file=f, flush=True)
    write({"before": inactive()})
    ui_thread = threading.get_ident()
    calls = []
    errors = []
    with owner, Host(library, {}) as idle:
        root = {"kind": "form", "name": "RuneAnimationBridge", "w": 360, "h": 190,
                "children": [{"kind": "rect", "name": "Patch", "x": 20, "y": 30, "w": 94, "h": 54,
                              "fill": "#ff3851"},
                             {"kind": "label", "name": "Info", "x": 115, "y": 34, "w": 220, "h": 30,
                              "text": "The frame observer reads presented Rune frames"}]}
        need(owner.load(owner.h, json.dumps(root).encode()) == 0, "could not load test form")
        patch = owner.bind("rune_bridge_patch_fill", C.c_int32, C.c_void_p, C.c_char_p)
        run = owner.bind("rune_bridge_run_window_checked", C.c_int32, C.c_void_p, C.c_char_p,
                         C.c_uint32, C.c_uint32, QUERY, C.c_void_p)
        @QUERY
        def close(_):
            try:
                rc = idle.destroy(idle.h)
                if rc == 0:
                    idle.h = None  # Never call destroy twice even if this negative gate fails.
                need(rc == -9, f"real WM_DELETE callback consumed or failed to protect idle sibling host: {rc}")
                need(threading.get_ident() == ui_thread, "close query was not on the GUI owner thread")
                m = []
                off = threading.Thread(target=lambda: m.append(inactive()))
                off.start()
                off.join(2)
                need(not off.is_alive() and m == [ABI_NO_SCOPE], "meter leaked into another thread")
                need(stats(C.byref(drawn), None, 0, C.byref(n)) == -8, "size query must report BUFFER_SHORT")
                expected = b"SoftwareCpu\0"
                need(n.value == len(expected), "unobserved or wrong CPU render tier")
                read = C.create_string_buffer(b"Q" * (len(expected) + 2), len(expected) + 2)
                rc = stats(C.byref(drawn), C.byref(read, 1), len(expected) - 1, C.byref(n))
                need(rc == -8 and read.raw == b"Q" * len(read), "short output wrote bytes")
                rc = stats(C.byref(drawn), C.byref(read, 1), len(expected), C.byref(n))
                need(rc == 0 and read.raw == b"Q" + expected + b"Q" and drawn.value > 0,
                     f"bad native meter data {rc} {drawn.value} {read.raw!r}")
                calls.append(drawn.value)
                write({"drawn": drawn.value, "backend": "SoftwareCpu", "foreign": m[0]})
                if len(calls) == 1:
                    need(patch(owner.h, b'[{"name":"Patch","fill":"#3278df"}]') == 0, "repaint failed")
                    return 0  # First genuine WM_DELETE deliberately defers close.
                need(len(calls) == 2 and calls[1] > calls[0], "no new frame counted after a visible repaint")
                return 1
            except BaseException as ex:
                errors.append(repr(ex)); write({"error": repr(ex)})
                return 1
        need(run(owner.h, TITLE.encode(), 360, 190, close, None) == 0, "real window failed")
        if not errors:
            need(idle.load(idle.h, b'{"kind":"form","name":"StillOwned"}') == 0, "idle sibling not usable after callback")
    need(not errors and len(calls) == 2, f"GUI meter failed: {errors}")
    write({"after": inactive()})


def test(library, evidence, scratch):
    # The failure on the predecessor is a genuinely absent ELF definition, not
    # a fabricated ABI client, a hash allowlist, or instrumentation inside Rust.
    sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
    from verify_native_contract import verify
    match = verify(library)
    win = Window(Path(sys.executable), ["-B", str(Path(__file__).resolve()), "--app", str(library)],
                 TITLE, library, scratch, {"RUNE_ANIMATION_BENCH_V1": "1", "RUNE_CPU_FIRST": "only",
                                         "RUNE_COMPARE_TRACE": ""})
    def center(color):
        p = win.pixels(40, 45, 28, 16, 2)
        return bool(p) and all(v & 0xFFFFFF == color for v in p)
    with win:
        win.wait(lambda: center(RED), "actual red rectangle")
        win.request_close()
        win.wait(lambda: center(BLUE), "owner patch presented after deferred close")
        win.close()
    records = [json.loads(line) for line in win.trace.read_text("utf-8").splitlines()]
    stats = [r for r in records if "drawn" in r]
    need(len(stats) == 2 and stats[1]["drawn"] > stats[0]["drawn"] >= 1 and
         records[0] == {"before": ABI_NO_SCOPE} and records[-1] == {"after": ABI_NO_SCOPE},
         f"incoherent native frame receipts: {records}")
    receipt = dict(binary_sha256=match["binary_sha256"], contract_sha256=match["abi_sha256"],
                   xid=hex(win.xid), observed_pixels=[hex(RED), hex(BLUE)],
                   observations=records, clean_exit=True)
    payload = (json.dumps(receipt, sort_keys=True, indent=2) + "\n").encode()
    report = evidence / "linux-animation-meter.json"
    with report.open("xb") as f: f.write(payload)
    print(hashlib.sha256(payload).hexdigest(), report, stats)


if __name__ == "__main__":
    if len(sys.argv) == 5 and sys.argv[1] == "--app" and sys.argv[3] == "--trace":
        app(Path(sys.argv[2]), Path(sys.argv[4]))
    else:
        sys.exit(private_x11(__file__, 2, test, "usage: LinuxAnimationMeter.py exact.so existing-evidence-dir"))
