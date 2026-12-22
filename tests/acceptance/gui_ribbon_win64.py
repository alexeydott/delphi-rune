"""Exercise the actual Rune ribbon HWND through the Delphi demo callback.

No physical pointer or keyboard use; only owned-window messages on an isolated
Win32 desktop. The trace is an oracle for real delivered events and Delphi's
reentrant owner updates, while screenshots witness layout and popup visuals.
"""
import argparse
import ctypes as C
import hashlib
import json
from pathlib import Path
import time

import native_gui_probe as ng
from isolated_win32 import TestDesktop


def trace_rows(path):
    if not path.exists():
        return []
    # Ignore an incomplete trailing record in a concurrently written trace.
    raw = path.read_bytes()
    return [dict(token.split("=", 1) for token in line.decode("utf-8").split())
            for line in raw.split(b"\n")[:-1] if line]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bin", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    base, out = args.bin.resolve(strict=True), args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    evidence = out / "window"
    trace = evidence / "actions.txt"
    checks = []
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        ctx = win.set_dpi(C.c_void_p(-4))
        try:
            with ng.Demo(win, base / "RuneRibbonDemo.exe", "Ribbon UI - Delphi / Rune",
                         evidence, ["--trace", str(trace)]) as demo:
                demo.start()
                ng.await_observed("painted ribbon", demo.visible_frame, 10)
                demo.stable_frame((0, 0, 918, 132), "01-home")
                assert not trace_rows(trace), "owner XML/refresh echoed events"

                def expect(action, ident, **wanted):
                    before = len(trace_rows(trace))
                    action()
                    def observed():
                        rows = trace_rows(trace)
                        if len(rows) <= before:
                            return None
                        if len(rows) != before + 1:
                            raise AssertionError(f"unexpected event sequence: {rows[before:]}")
                        row = rows[-1]
                        assert row["id"] == ident, row
                        assert all(row[k] == str(v) for k, v in wanted.items()), row
                        return row
                    row = ng.await_observed(f"real Ribbon event {ident}", observed, 5)
                    checks.append(row)
                    return row

                # Large Save occupies the first column; three compact commands stack beside it.
                expect(lambda: demo.click(115, 44), "editing", pressed=1, save_enabled=0)
                demo.stable_frame((0, 0, 918, 132), "02-read-only")
                before = len(trace_rows(trace))
                demo.click(35, 70)
                time.sleep(.25)
                assert len(trace_rows(trace)) == before, "disabled Save must not emit"
                expect(lambda: demo.click(115, 44), "editing", pressed=0, save_enabled=1)
                expect(lambda: demo.click(35, 70), "save", callback="SaveDocument")

                # Real keyboard menu traversal against the dynamic dropdown.
                demo.click(115, 70)
                time.sleep(.25)
                demo.save_frame("03-format-menu")
                demo.key(0x24)  # Home
                demo.key(0x28)  # Down
                demo.key(0x28)
                expect(lambda: demo.key(0x0D), "format", callback="PickFormat", item="html")

                demo.click(115, 96)
                time.sleep(.25)
                demo.save_frame("04-more-menu")
                demo.key(0x24)
                expect(lambda: demo.key(0x0D), "rename", save_renamed=1)
                demo.stable_frame((0, 0, 918, 132), "05-renamed")
                expect(lambda: demo.click(80, 16), "view", active="view")
                demo.stable_frame((0, 0, 918, 132), "06-view")
                expect(lambda: demo.click(165, 44), "showextra", export_visible=0)
                demo.stable_frame((0, 0, 918, 132), "07-hidden-group")
                expect(lambda: demo.click(165, 44), "showextra", export_visible=1)
                # A genuine split: primary executes export; arrow opens without
                # executing it; the menu item emits only export_copy.
                expect(lambda: demo.click(272, 64), "export", callback="Export")
                before = len(trace_rows(trace))
                demo.click(272, 98)
                time.sleep(.25)
                assert len(trace_rows(trace)) == before, "split arrow must not invoke primary"
                demo.save_frame("07b-export-choices")
                demo.key(0x24)
                expect(lambda: demo.key(0x0D), "export_copy", callback="ExportCopy")
                expect(lambda: demo.click(50, 44), "back", active="home")

                demo.resize(320, 490)
                time.sleep(.45)
                demo.stable_frame((0, 0, 318, 132), "08-narrow")
                demo.resize(920, 490)
                time.sleep(.45)
                demo.stable_frame((0, 0, 918, 132), "09-restored")
                demo.close()
        finally:
            if ctx:
                win.set_dpi(ctx)
    (out / "report.json").write_text(json.dumps({
        "checks": checks, "exe_sha256": hashlib.sha256((base / "RuneRibbonDemo.exe").read_bytes()).hexdigest(),
        "dll_sha256": hashlib.sha256((base / "rune_bridge.dll").read_bytes()).hexdigest(),
        "no_physical_input": True, "ok": True,
    }, indent=2), encoding="utf-8")
    print("PASS", len(checks), "real user events; disabled Save does not echo; Delphi owner updates; resize")


if __name__ == "__main__":
    main()
