"""Verify Field Atlas draft transitions through the ordinary Win64 RuneGuiDemo.exe.

Usage: python -B tests/acceptance/atlas_draft_transitions.py <RuneGuiDemo.exe>
Only the owned Rune window on an inactive private desktop receives input.
"""

import base64
import ctypes as C
import hashlib
import json
import sys
from pathlib import Path

import native_gui_probe as ng
from atlas_image_modes import new_run
from atlas_native_edges import PNG, Session
from feature_module_witness import witness
from isolated_win32 import TestDesktop

PATH = (190, 74)
TITLE = (801, 215)
CAPTION = (801, 284)
READY = (750, 343)
APPLY = (778, 388)
REVERT = (878, 388)
ALPINE = (68, 217)
DUNES = (68, 262)
STATUS = (14, 536, 770, 22)
PROOF_TITLE = (185, 447, 340, 26)
IMAGE = (195, 207, 240, 98)


def scenario(s, step):
    s.d.resize(940, 640)
    cwd = s.out / "window"

    def area(rect, sample=None):
        frame = sample if sample is not None else s.d.frame()
        return frame.region(*s.d.physical(*rect[:2]), *s.d.physical(*rect[2:]))

    def stable(rect, tag):
        return area(rect, s.d.stable_frame(rect, tag))

    def appearance():
        frame = s.d.frame()
        # Two interior points clear of text, corners, focus outlines and caret.
        return (s.pix(frame, 747, 397), s.pix(frame, 846, 397))

    def expect(func, value, label):
        ng.await_observed(label, lambda: func() == value, 4)

    def differs(func, value, label):
        ng.await_observed(label, lambda: func() != value, 4)

    initial_title = stable(PROOF_TITLE, "initial-proof")
    initial_status = area(STATUS)
    disabled = appearance()
    step("initial")

    s.text(*TITLE, " edited")
    differs(appearance, disabled, "first edit enables Apply and Revert")
    differs(lambda: area(PROOF_TITLE), initial_title, "draft title reaches proof")
    differs(lambda: area(STATUS), initial_status, "first edit posts pending status")
    pending = stable(STATUS, "pending-status")
    active = appearance()
    assert all(a != b for a, b in zip(disabled, active, strict=True))
    first_edit = area(PROOF_TITLE)
    step("first-edit")

    s.d.text(" twice")
    differs(lambda: area(PROOF_TITLE), first_edit, "second edit updates the proof")
    draft_title = stable(PROOF_TITLE, "twice-edited")
    expect(lambda: area(STATUS), pending, "ordinary second edit keeps status")
    expect(appearance, active, "ordinary second edit keeps both buttons enabled")
    step("repeat-edit")

    s.click(*DUNES)
    differs(lambda: area(STATUS), pending, "dirty card rejects selection")
    warning = stable(STATUS, "selection-warning")
    expect(
        lambda: area(PROOF_TITLE), draft_title, "dirty selection kept original draft"
    )
    step("blocked-select")
    s.click(*DUNES)
    expect(lambda: area(STATUS), warning, "repeated rejected selection stays a warning")
    expect(
        lambda: area(PROOF_TITLE), draft_title, "second rejected selection kept draft"
    )
    step("repeat-blocked-select")

    s.text(*TITLE, " again")
    expect(
        lambda: area(STATUS), pending, "new edit restores pending status over warning"
    )
    step("edit-after-warning")
    s.click(*REVERT)
    expect(lambda: area(PROOF_TITLE), initial_title, "Revert restores saved title")
    # Move to a neutral part of the window so hover does not alter
    # the sampled controls. The app still has to publish the disabled state.
    s.d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(*s.d.physical(600, 44)))
    expect(appearance, disabled, "Revert disables both actions")
    reverted = stable(STATUS, "reverted-status")
    assert reverted != pending and reverted != warning
    step("revert")

    s.click(*DUNES)
    differs(lambda: area(PROOF_TITLE), initial_title, "clean second-card selection")
    differs(lambda: area(STATUS), reverted, "clean second-card selection posts status")
    dunes_title = stable(PROOF_TITLE, "dunes-before-edit")
    expect(appearance, disabled, "selecting a clean card must not enable actions")
    step("clean-select")

    s.text(*CAPTION, " (proof)")
    expect(lambda: area(STATUS), pending, "caption edit marks pending")
    s.click(*READY)
    step("caption-and-ready")

    canvas_before = stable(IMAGE, "before-import")
    (cwd / "audit-art.png").write_bytes(PNG)
    s.text(*PATH, "audit-art.png")
    s.click(335, 111)
    differs(lambda: area(IMAGE), canvas_before, "import updated proof")
    differs(lambda: area(STATUS), pending, "import uses its own status")
    step("import")

    s.click(*APPLY)
    s.d.post(ng.WM_MOUSEMOVE, 0, ng.pack_pt(*s.d.physical(600, 44)))
    expect(appearance, disabled, "Apply disables both actions")
    expect(lambda: area(PROOF_TITLE), dunes_title, "Apply retains current card")
    step("apply")

    s.click(*ALPINE)
    expect(
        lambda: area(PROOF_TITLE), initial_title, "selection is available after Apply"
    )
    s.click(*DUNES)
    expect(lambda: area(PROOF_TITLE), dunes_title, "return to committed second card")
    step("select-after-apply")
    s.text(*TITLE, " saved")
    expect(lambda: area(STATUS), pending, "Save test begins with a live pending edit")
    step("edit-before-save")
    filename = cwd / "audit.atlas.json"
    s.text(*PATH, filename.name)
    s.click(234, 111)
    ng.await_observed("real Save As writes editable document", filename.is_file)
    saved = json.loads(filename.read_text(encoding="utf-8-sig"))
    assert [row["title"] for row in saved["cards"]] == [
        "Alpine dusk",
        "Copper dunes saved",
        "Tidal pool",
    ], saved
    dunes = saved["cards"][1]
    assert dunes["caption"].endswith(" (proof)") and dunes["ready"] is True, dunes
    assert base64.b64decode(dunes["png"]) == PNG
    expect(appearance, disabled, "Save disables both actions")
    step("save")


def main(exe):
    exe = exe.resolve(strict=True)
    out = new_run("atlas-draft-transitions-")
    evidence = {
        "ok": False,
        "exe_sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
        "steps": [],
    }
    print(out, flush=True)

    def step(v):
        evidence["steps"].append(v)
        print(v, flush=True)

    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        previous = win.set_dpi(C.c_void_p(-4))
        s = None
        try:
            s = Session(win, exe, out / "demo")
            evidence["dll"] = witness(s.d.process.pid, exe.with_name("rune_bridge.dll"))
            scenario(s, step)
            s.finished()
            s = None
            evidence["ok"] = True
        except BaseException as e:
            evidence["failure"] = repr(e)
            raise
        finally:
            if s:
                s.abort()
            if previous:
                win.set_dpi(previous)
            (out / "report.json").write_text(json.dumps(evidence, indent=2), "utf-8")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
