"""Verify the document's real edit, action, rendered status and two OS close requests."""

import time

from hybrid_fmx import Windows, await_observed
from win_driver import get_modules


def document_run(desktop, exe, library, output, mode):
    process = desktop.spawn(exe, ["--document-" + mode, str(output)], exe.parent)
    win = Windows(desktop, process.pid)
    title = "Migration filename document"
    try:
        def lines():
            try:
                return (output / "actions.txt").read_text(encoding="utf-8-sig").splitlines()
            except (OSError, UnicodeDecodeError):
                return []

        def observed(line):
            def check():
                if process.poll() is not None:
                    raise AssertionError(f"{mode} exited before {line}: {lines()}")
                return line in lines()
            await_observed(line, check)

        def own(hwnd):
            assert process.poll() is None and win.sys.is_window(hwnd) and win.sys.owner(hwnd) == process.pid

        def post(hwnd, msg, wparam=0, lparam=0):
            own(hwnd)
            assert win.sys.post(hwnd, msg, wparam, lparam)

        def click(hwnd, x, y):
            scale = win.sys.get_dpi(hwnd) / 96
            x, y = round(x * scale), round(y * scale)
            width, height = win.client(hwnd)
            assert 0 <= x < width and 0 <= y < height
            point = (y << 16) | x
            # A retained Rune surface can complete a frame between pointer transitions.
            # Do not compress a move, press and release into one renderer input batch.
            post(hwnd, 0x200, 0, point)
            time.sleep(.055)
            post(hwnd, 0x201, 1, point)
            time.sleep(.045)
            post(hwnd, 0x202, 0, point)

        def end_and_type(hwnd, char):
            scan = (win.sys.map_key(0x23, 0) << 16) | (1 << 24) | 1
            post(hwnd, 0x100, 0x23, scan)
            post(hwnd, 0x101, 0x23, scan | (3 << 30))
            post(hwnd, 0x102, ord(char), 1)

        h = await_observed(mode + " own document window", lambda: next(
            (hwnd for hwnd, text in win.sys.windows(process.pid) if text == title), None), 20)
        assert win.sys.windows(process.pid) == [(h, title)]
        assert [p for p in get_modules(process) if p.name.lower() == "rune_bridge.dll"] == [library]
        observed("ready|memo.txt")
        own(h)
        size = win.client(h)
        dpi = win.sys.get_dpi(h)
        scale = dpi / 96
        label = tuple(round(n * scale) for n in (25, 240, 370, 23))

        def frame():
            own(h)
            f = win.sys.capture(h, *size)
            return f if f.is_nonblank() else None

        def changed(before):
            a = before.region(*label)

            def capture_change():
                f = frame()
                if not f:
                    return None
                b = f.region(*label)
                n = sum(a[i:i + 3] != b[i:i + 3] for i in range(0, len(a), 3))
                return (f, n) if n > 20 else None
            return await_observed("status label changed, excluding caret and focus", capture_change)

        ready = await_observed(mode + " first nonblank client", frame)
        if mode == "hybrid":
            assert win.class_name(h) == "TMigrationDocument"
            edit = win.child(h, "TEdit")
            button = win.child(h, "TButton")
            ribbon = win.child(h, "TRuneVclHost")
            assert edit and button and ribbon
            click(edit, 90, 10)
            end_and_type(edit, "s")
            observed("edit|Pending: memo.txts")
            post(edit, 0x102, ord(":"), 1)
            observed("filtered|:")
        else:
            assert win.class_name(h) == "RuneWindow" and win.child(h, "TEdit") is None
            click(h, 138, 162)
            end_and_type(h, "x")
            observed("edit|Pending: memo.txtx")

        source_visible = "True" if mode == "hybrid" else "False"
        veto = "close|False|sourceVisible=" + source_visible + "|sourceSender=True"
        allowed = "close|True|sourceVisible=" + source_visible + "|sourceSender=True"
        post(h, 0x10)
        observed(veto)
        win.message(h, 0)  # close-query trace is written inside the callback; wait for WndProc to return
        own(h)
        pending, edit_pixels = changed(ready)
        pending.save(output / "status-pending.png")
        if mode == "hybrid":
            click(button, 45, 11)
            observed("apply|vcl|Saved: memo.txts")
            click(edit, 95, 10)
            end_and_type(edit, "n")
            observed("edit|Pending: memo.txtsn")
            click(ribbon, 36, 60)
            observed("apply|ribbon|Saved: memo.txtsn")
            expected = ["ready|memo.txt", "edit|Pending: memo.txts", "filtered|:", veto,
                        "apply|vcl|Saved: memo.txts", "edit|Pending: memo.txtsn",
                        "apply|ribbon|Saved: memo.txtsn", allowed, "normal-exit"]
        else:
            click(h, 83, 208)
            observed("apply|vcl|Saved: memo.txtx")
            expected = ["ready|memo.txt", "edit|Pending: memo.txtx", veto,
                        "apply|vcl|Saved: memo.txtx", allowed, "normal-exit"]
        saved, apply_pixels = changed(pending)
        saved.save(output / "status-saved.png")
        post(h, 0x10)
        assert process.wait(12) == 0 and lines() == expected, (mode, lines(), expected)
        return dict(pid=process.pid, hwnd=h, dpi=dpi, client_px=size, sole_top_level=True,
                    same_hwnd_survived_veto=True, exact_dll=True, normal_exit=True, actions=expected,
                    status_changed_pixels=[edit_pixels, apply_pixels])
    finally:
        if process.poll() is None:
            process.kill()  # only this disposable test child
        process.close()
