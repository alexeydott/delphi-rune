"""Check an ordinary release starter's embedded surface diagnostic and explicit native retry."""
import ctypes as C
import ctypes.wintypes as W
import json
import os
import sys

from binding_probe_support import ROOT, Windows, TestDesktop, await_observed, artifact, parse_args
sys.path.insert(0, str(ROOT / "benchmarks/rune-compare"))
from win_driver import get_modules
from isolated_win32 import api


def run(opts):
    fmx = opts.toolkit == "fmx"
    prefix = opts.toolkit.upper() + " document: "
    os.environ["RUNE_BRIDGE_LIB_PATH"] = str(opts.lib)
    proof = dict(toolkit=opts.toolkit, exe=artifact(opts.exe), bridge=artifact(opts.lib),
                 input="PID-scoped Win32 messages on a private desktop")
    with TestDesktop() as desktop:
        app = desktop.spawn(opts.exe, [], opts.out)
        try:
            win = Windows(desktop, app.pid)
            form = await_observed("ordinary form", lambda: next((h for h, t in win.sys.windows(app.pid)
                                  if t == prefix + "Untitled"), None), 20)
            edit = await_observed("native edit", lambda: win.child(form, "TWinNativeEdit" if fmx else "TEdit"))

            def slot():
                return win.child(form, "TRuneFmxPresentation" if fmx else "TRuneVclHost")
            await_observed("live Rune slot", slot)
            loaded = [p for p in get_modules(app) if p.name.lower() == "rune_bridge.dll"]
            assert len(loaded) == 1 and loaded[0].samefile(opts.lib), loaded

            def edited():
                buf = C.create_unicode_buffer(256)
                win.message(edit, 0xD, len(buf), C.addressof(buf))
                return buf.value

            def apply_if_live():
                if edited() != "Applied in Rune":
                    view_now = slot()
                    if view_now:
                        win.click(view_now, 32, 62)
                return edited() == "Applied in Rune"

            await_observed("initial live Rune command", apply_if_live, 15)
            resize = api(win.u, "SetWindowPos", W.BOOL, W.HWND, W.HWND, C.c_int, C.c_int,
                         C.c_int, C.c_int, W.UINT)
            keep_position_zorder_focus = 0x0002 | 0x0004 | 0x0010
            cycles = []
            for cycle in (1, 2):
                view = await_observed("current Rune slot", slot)
                width, height = win.client(view)
                # Trigger the bridge's documented geometry rejection before allocation.
                # Only the child of this test process is touched, not the desktop or GPU setup.
                assert resize(view, None, 0, 0, 40000, 16, keep_position_zorder_focus)
                assert win.client(view)[0] > 32768
                detail = await_observed("specific native resize diagnostic", lambda: (
                    win.sys.title(form) if "Rune view unavailable:" in win.sys.title(form)
                    and "resize" in win.sys.title(form) and "-6" in win.sys.title(form) else None))
                assert [(h, t) for h, t in win.sys.windows(app.pid) if h != form] == []
                assert resize(view, None, 0, 0, width, height, keep_position_zorder_focus)
                win.click(edit, 10, 8)
                win.message(edit, 0xB1, 0, -1)
                draft = f"Still editable {cycle}"
                for char in draft:
                    win.message(edit, 0x102, ord(char), 1)
                await_observed("native edit works while fault remains visible", lambda:
                               edited() == draft and win.sys.title(form).startswith(prefix + draft + " | Rune"))
                win.click(view, 32, 62)
                assert edited() == draft, "resize back must not silently recover the stopped binding"
                if fmx:
                    # The native toolkit form owns this windowless FMX button, aligned at the bottom.
                    fw, fh = win.client(form)
                    scale = win.sys.get_dpi(form) / 96.0
                    win.click(form, round(fw / (2 * scale)), round(fh / scale - 18))
                else:
                    button = await_observed("native Retry button", lambda: win.child(form, "TButton"))
                    assert win.sys.title(button) == "Retry Rune view"
                    win.click(button, 40, 16)
                await_observed("native retry preserves draft and clears error", lambda:
                               edited() == draft and win.sys.title(form) == prefix + draft)
                await_observed("new live Rune Ribbon still calls owner's original handler", apply_if_live, 15)
                assert win.sys.title(form) == prefix + "Applied in Rune"
                assert len(win.sys.windows(app.pid)) == 1
                cycles.append(dict(original_pixels=[width, height], rejected_pixels=[40000, 16],
                                   diagnostic=detail, preserved_draft=draft))
            assert win.sys.post(form, 0x10, 0, 0)
            assert app.wait(12) == 0
            proof.update(cycles=cycles, no_modal=True, original_rune_action_restored_after_explicit_retry=True,
                         normal_exit=True)
        finally:
            if app.poll() is None:
                app.kill()
            app.close()
    (opts.out / "surface-recovery.json").write_text(json.dumps(proof, indent=2), encoding="utf-8")
    print("PASS:", opts.toolkit.upper(), "nonmodal surface diagnostic, native edit and explicit rebind")


if __name__ == "__main__":
    run(parse_args(__doc__, autopilot=False,
                   configure=lambda p: p.add_argument("--toolkit", choices=("fmx", "vcl"), required=True)))
