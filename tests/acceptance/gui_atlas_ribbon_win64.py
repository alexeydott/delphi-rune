"""Field Atlas acceptance against a pinned, unmodified RuneGuiDemo.exe package.

Owned private Win32 HWND only. UIA is read-only and inputs are targeted messages;
no desktop switching, clipboard, registry writes, or injected owner callbacks.
A CSV or a source check is not substituted for a visible user action.
"""
from __future__ import annotations

import argparse
import base64
import ctypes as C
import ctypes.wintypes as W
import io
import json
import re
import subprocess
import threading
import time
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops

import demo_appearance_win64 as appearance
import native_gui_probe as ng
import theme_native_win64 as ui
from atlas_content_theme_win64 import box_in_client
from atlas_native_edges import PNG, TESTTITLE, doc, record
from atlas_selected_detail_win64 import SELECTED, sample as sample_contrast
from feature_module_witness import witness
from gui_ribbon_surfaces_wave3_win64 import owned_keyboard
from isolated_win32 import TestDesktop, api, check_os
from visual_probe import require

TITLE = "Rune FMX - Field Atlas"
MODES = ("System", "Light", "Dark")
KEYS = ("alpine", "dunes", "tidal", "midnight", "mesa", "polar")
ACTIONS = {"Button", "CheckBox", "MenuItem", "ComboBox", "Hyperlink", "RadioButton", "SplitButton"}
TABS = {"TabItem", "RadioButton"}
TEXT = {"Edit", "Document"}
CELL = {"DataItem", "ListItem"}
ESC, ENTER, END = 0x1B, 0x0D, 0x23
# Scoped Windows native common-file/confirmation dialog resource IDs.
CANCEL, YES, NO = 2, 6, 7
ORIGINAL_INK = ((234,18,47), (22,49,224))
OTHER_INK = ((188,39,109), (234,125,34), (31,188,144))
IMPORT_INK = ((19,151,92), (210,62,165), (240,177,23))


def marker_png(colors):
    # Three independently verifiable colours and three unequal widths; the
    # last strip has real zero alpha, not an already-composited background.
    im = Image.new("RGBA", (40,20), (17,95,241,0))
    for rgb, (left,right) in zip(colors, ((0,6),(6,19),(19,31)), strict=True):
        im.paste(rgb + (255,), (left,0,right,20))
    dst = io.BytesIO()
    im.save(dst, format="PNG")
    return dst.getvalue()


def roles(row):
    return row["role"].rsplit(".", 1)[-1]


def shown(row):
    return bool(row["box"] and not row["offscreen"] and min(row["box"][2:]) > 0)


def rowid(row):
    return tuple(row["runtime_id"])


def descendant(row, parent, index):
    rid = rowid(parent)
    path = set()
    for _ in range(64):
        key = tuple(row.get("parent_runtime_id") or ())
        if key == rid:
            return True
        if key in path or key not in index:
            return False
        path.add(key)
        row = index[key]
    raise AssertionError("Unexpected UIA parent chain depth")


def body_id(row, ident):
    # The exposed Rune resource key is UTF-8 encoded in UIA's AutomationId.
    # Select the actual declaration, not just another Edit/label with nearby coordinates.
    raw = row["id"] or ""
    needle = ident.encode().hex()
    return raw == ident or bool(re.search(rf"(?:^|[-/]){needle}(?:[-/]|$)", raw, re.I))


def paint(d, tag, frame=None):
    f = frame if frame is not None else ng.await_observed(tag, d.visible_frame)
    f.save(d.evidence / (tag + ".png"))
    return Image.frombytes("RGB", (f.width, f.height), f.rgb)


def checked(row):
    if row["toggle"] is not None:
        require(row["toggle"] in ("On", "Off"), f"unexpected tri-state: {row}")
        return row["toggle"] == "On"
    require(row["selected"] is not None, f"real checked semantics unavailable: {row}")
    return row["selected"] is True


def stable_png(path):
    if not path.is_file():
        return None
    try:
        with Image.open(path) as im:
            im.load()
            return im.size, im.convert("RGB")
    except OSError:
        return None


class Atlas:
    def __init__(self, win, exe, dll, client, out, renderer="cpu"):
        self.labels = {n.get("id"): n.get("label") for n in
                       ET.parse(exe.parent / "atlas-samples/atlas-ribbon.xml").iter()
                       if n.get("id") and n.get("label")}
        if not {"studyGallery", "AtlasUtilities", "atlas_file", *KEYS} <= self.labels.keys():
            raise AssertionError("The package does not contain the authored Atlas Ribbon")
        self.sequence = 0
        self.last = []
        self.evidence = out
        self.trace = out / "ribbon.jsonl"
        switches = [f"--{renderer}"] if renderer else []
        self.d = ng.Demo(win, exe, TITLE, out, [*switches, "--trace", str(self.trace)])
        self.d.watchdog.cancel()
        self.d.watchdog = threading.Timer(240, self.d.abort_if_own_process_alive)
        self.d.watchdog.daemon = True
        self.d.watchdog.start()
        self.client = client
        try:
            self.d.start()
            self.module = witness(self.d.process.pid, dll)
        except BaseException:
            self.d.__exit__(None, None, None)
            raise
        u = C.WinDLL("user32", use_last_error=True)
        self.child_item = api(u, "GetDlgItem", W.HWND, W.HWND, C.c_int)
        self.wnd_owner = api(u, "GetWindow", W.HWND, W.HWND, W.UINT)

    def close(self):
        self.d.__exit__(None, None, None)

    def rows(self):
        def settled():
            self.sequence += 1
            try:
                return ui.ui_snapshot(self.d, self.client, f"state-{self.sequence:03}", tree=True)
            except RuntimeError as err:
                if "ElementNotAvailableException" not in str(err):
                    raise
                return None  # The underlying accessibility tree was replaced, not a result.
        self.last = ng.await_observed("live owned Atlas UIA tree", settled, 3)
        return self.last

    def choose(self, rows, *, kinds=None, name=None, ident=None, enabled=None,
               parent=None, where=lambda r: True):
        idx = {rowid(r): r for r in rows}

        def stable_body(r):
            if ident is None or body_id(r, ident):
                return True
            if (r["id"] or "").startswith("node-"):
                return False
            # Actual UIA exposes the nested editor as AutomationId "field".
            # Its first authored Rune ancestor carries the stable FMX ID.
            # Do not let a different authored control borrow a distant ID.
            for _ in range(64):
                p = idx.get(tuple(r["parent_runtime_id"] or ()))
                if p is None:
                    return False
                if body_id(p, ident):
                    return True
                if (p["id"] or "").startswith("node-"):
                    return False
                r=p
            raise AssertionError("Unexpected editor parent chain")
        return [r for r in rows if shown(r)
                and (kinds is None or roles(r) in kinds)
                and (name is None or r["name"] == name)
                and stable_body(r)
                and (enabled is None or r["enabled"] is enabled)
                and (parent is None or descendant(r, parent, idx))
                and where(r)]

    def one(self, hint, *, timeout=4.5, **selectors):
        def read():
            hits = self.choose(self.rows(), **selectors)
            return hits[0] if len(hits) == 1 else None
        try:
            return ng.await_observed(hint, read, timeout)
        except AssertionError as exc:
            roles_and_names = [(roles(r), r["name"], r["id"]) for r in self.last if shown(r)]
            raise AssertionError(f"{exc}; actual live nodes: {roles_and_names[:110]}") from exc

    def expect_absent(self, **selectors):
        require(not self.choose(self.rows(), **selectors), f"unexpected visible node {selectors}")

    def click(self, row):
        require(row["enabled"], f"refused to click disabled control {row['name']!r}")
        previous, since = None, 0.0
        def ready():
            nonlocal previous,since
            hits=self.choose(self.rows(),kinds={roles(row)},name=row["name"],enabled=True,
                             where=lambda r:r["id"]==row["id"])
            if len(hits)>1:
                hits=[r for r in hits if rowid(r)==rowid(row)]
            if len(hits)!=1:
                previous=None
                return None
            fresh=hits[0]
            current=(box_in_client(self.d,fresh),self.d.client())
            if previous!=current:
                previous,since=current,time.monotonic()
                return None
            return fresh if time.monotonic()-since>=.20 else None
        # The tab/context display can move by more than half a button
        # after its selection flags are already visible to UIA. Resolve the
        # *same* node at settled software geometry, then click exactly once.
        row=ng.await_observed(f"settled bounds for {row['name']!r} ({row['id']})",ready,5)
        x, y, right, bottom = box_in_client(self.d, row)
        w, h = self.d.client()
        cx, cy = (x + right) / 2, (y + bottom) / 2
        require(0 <= cx < w and 0 <= cy < h, f"target outside the owned client: {row}")
        xy = (cx / self.d.scale(), cy / self.d.scale())
        self.d.click(*xy)
        return xy

    def act(self, ident, *, parent=None, kinds=ACTIONS):
        name = self.labels[ident]
        return self.click(self.one(f"enabled {ident}", name=name, kinds=kinds, enabled=True,
                                   parent=parent))

    def key(self, code):
        with owned_keyboard(self):
            self.d.key(code)

    def events(self):
        if not self.trace.exists():
            return []
        contents = self.trace.read_bytes()
        # The producer may be appending the last line concurrently; ignore only
        # an incomplete suffix. Malformed complete telemetry is a broken gate.
        lines = contents.splitlines()
        if contents and not contents.endswith(b"\n"):
            lines = lines[:-1]
        return [json.loads(s.decode("utf-8-sig")) for s in lines]

    def count_event(self, before, ident, kind=None, **facts):
        def locate():
            return [r for r in self.events()[before:] if r.get("id") == ident] or None
        ng.await_observed(f"callback for {ident}", locate, 4)
        time.sleep(.16)
        hits = locate()
        require(bool(hits) and len(hits) == 1, f"expected one {ident} callback: {hits}")
        hit = hits[0]
        if kind is not None:
            require(hit.get("event") == kind, f"wrong callback: {hit}")
        require(all(hit.get(k) == v for k, v in facts.items()), f"wrong callback witness: {hit}")
        return hit

    def tab(self, ident):
        name = self.labels[ident]
        row = self.one(f"real Ribbon tab {ident}", kinds=TABS, name=name)
        if row["selected"] is not True:
            self.click(row)
        return self.one(f"selected Ribbon tab {ident}", kinds=TABS, name=name,
                        where=lambda v: v["selected"] is True)

    def sheet(self, ident):
        self.tab("features")
        self.act("featureSheet")
        option=self.one("real authored worksheet",kinds={"MenuItem","RadioButton","ListItem","DataItem"},name=self.labels[ident],enabled=True)
        a=len(self.events())
        self.click(option)
        used=self.count_event(a,"featureSheet","ribbon_action",item_id=ident)
        self.one("active real worksheet",kinds=TABS,name=self.labels[ident],
                 where=lambda r:r["id"]=="t-"+ident and r["selected"] is True)
        return used

    def file_open(self):
        dialog = self.choose(self.rows(), kinds={"Window", "Pane"}, name=self.labels["atlas_file"])
        if not dialog:
            self.act("atlas_file")
        node = self.one("the real File dialog", kinds={"Window", "Pane"},
                        name=self.labels["atlas_file"])
        x, y, right, bottom = box_in_client(self.d, node)
        w, h = self.d.client()
        require((right-x) >= .86*w and (bottom-y) >= .86*h,
                f"File is not a full client dialog: {(x,y,right,bottom)} vs {(w,h)}")
        return node

    def file_close(self):
        if self.choose(self.rows(), kinds={"Window", "Pane"}, name=self.labels["atlas_file"]):
            self.key(ESC)
        return self.one("File closed and Ribbon restored", kinds=ACTIONS, enabled=True,
                        name=self.labels["atlas_file"],
                        where=lambda _: not self.choose(
                            self.last, kinds={"Window", "Pane"}, name=self.labels["atlas_file"]))

    def file_page(self, ident):
        dlg = self.file_open()
        page = self.one(f"File page {ident}", kinds=TABS, name=self.labels[ident], parent=dlg)
        if page["selected"] is not True:
            self.click(page)
        return self.one(f"selected File page {ident}", kinds=TABS, name=self.labels[ident],
                        parent=dlg, where=lambda r: r["selected"] is True)

    def file_command(self, ident):
        self.file_page("atlas_media" if ident in ("btnImport", "btnExport") else "atlas_files")
        dialog = self.one("live File modal", kinds={"Window", "Pane"}, name=self.labels["atlas_file"])
        self.act(ident, parent=dialog)

    def body(self, ident, *, kinds=None, expected=None):
        def matches(row):
            return expected is None or row["value"] == expected
        return self.one(f"body control {ident}, expected {expected!r}", ident=ident,
                        kinds=kinds, where=matches)

    def edit(self, ident, value, *, verify=True):
        field = self.body(ident, kinds=TEXT)
        require(field["value"] is not None, f"{ident} exposes no real Edit text")
        if field["value"] == value:
            return
        with owned_keyboard(self):
            self.click(field)
            time.sleep(.17)
            self.d.key(END)
            time.sleep(.08)
            for _ in field["value"]:
                self.d.key(0x08)
                time.sleep(.012)
            self.d.text(value)
            if verify:
                # The inactive private desktop can legitimately expose no
                # UIA HasKeyboardFocus anywhere. Actually verify reception
                # by this exact field before any subsequent input/action.
                self.body(ident, kinds=TEXT, expected=value)

    def path(self, value):
        self.file_close()
        # Keep normal, round-trippable relative paths inside this disposable CWD.
        if value and (Path(value).is_absolute() or ".." in Path(value).parts):
            raise AssertionError("external path refused by acceptance harness")
        self.edit("edtPath", value)

    def status(self, fragment):
        def from_status(r):
            if fragment.casefold() not in (r["name"] or r["value"] or "").casefold():
                return False
            if body_id(r,"lblStatus"):
                return True
            return any(body_id(p,"lblStatus") and descendant(r,p,{rowid(x):x for x in self.last})
                       for p in self.last)
        row = self.one(f"Atlas owner status contains {fragment!r}", where=from_status)
        return row["name"] or row["value"]

    def modal(self):
        d = self.d
        pending = []
        for hwnd, title in d.win.windows(d.process.pid):
            buf = C.create_unicode_buffer(256)
            d.win.get_class(hwnd, buf, len(buf))
            if buf.value != "#32770":
                continue
            require(d.win.owner(hwnd) == d.process.pid and self.wnd_owner(hwnd, 4) == d.hwnd,
                    f"unrelated modal was visible; refused to target {title!r}")
            pending.append((hwnd, title))
        require(len(pending) <= 1, f"ambiguous native modal: {pending}")
        return pending[0] if pending else None

    def dismiss_native(self, resource):
        hwnd, title = ng.await_observed("real owned Win32 file/confirmation dialog", self.modal, 4)
        button = self.child_item(hwnd, resource)
        require(button and self.d.win.owner(button) == self.d.process.pid,
                f"no actual owned Win32 choice {resource} in {title}")
        check_os(self.d.win.post(hwnd, 0x0111, resource, button),
                 f"choose item {resource} in owned Win32 modal")
        ng.await_observed("owned native dialog closes", lambda: not self.d.win.is_window(hwnd))
        return {"title": title, "choice": resource, "owner_verified": True}

    def safe_close(self):
        self.d.post(ng.WM_CLOSE)
        code = self.d.process.wait(timeout=8)
        require(code == 0, f"normal Atlas shutdown failed: {code}")



def theme_strip(g, *, in_file, show_menu=True):
    dlg = g.file_open() if in_file else None
    rail = g.one("one top Theme toolbar", kinds={"ToolBar"}, name=g.labels["AtlasUtilities"])
    rows = g.rows()
    rails = g.choose(rows, kinds={"ToolBar"}, name=g.labels["AtlasUtilities"])
    require(len(rails) == 1, "duplicate Theme tools, including legacy footer")
    rail = rails[0]
    if dlg:
        require(descendant(rail, dlg, {rowid(r): r for r in rows}),
                "Backstage appearance tools are outside the modal")
    _, y, _, bottom = box_in_client(g.d, rail)
    require(0 <= y < bottom <= g.d.physical(0, 115)[1], "Theme appears outside the Ribbon header")
    options = lambda r: r["name"] in {g.labels["Theme"+m] for m in MODES}
    wide = g.choose(rows, kinds=ACTIONS, parent=rail, where=options)
    if not wide:
        menu = g.choose(rows, kinds={"Menu"}, name=g.labels["AtlasUtilities"])
        if not menu and not show_menu:
            return rail, True, {}
        if not menu:
            g.click(g.one("the single collapsed Theme trigger", kinds={"Button", "SplitButton"},
                          name=g.labels["AtlasUtilities"], parent=rail, enabled=True))
        menu = g.one("actual Theme menu", kinds={"Menu"}, name=g.labels["AtlasUtilities"])
        wide = g.choose(g.rows(), kinds=ACTIONS, parent=menu, where=options)
        compact = True
    else:
        compact = False
    expected = {g.labels["Theme"+m] for m in MODES}
    require({r["name"] for r in wide} == expected and len(wide) == 3,
            f"Theme applies to the split header incorrectly: {wide}")
    require(len(g.choose(g.last, kinds=ACTIONS, where=options)) == 3,
            "legacy footer or hidden-behind-modal buttons still enter live UIA")
    require(all(r["enabled"] for r in wide) and sum(checked(r) for r in wide) == 1,
            f"Theme check state is not the unique enabled request: {wide}")
    by_mode = {m: next(r for r in wide if r["name"] == g.labels["Theme"+m]) for m in MODES}
    return rail, compact, by_mode


def change_theme(g, mode, auto, *, in_file=False, screenshot=None):
    _, compact, by_mode = theme_strip(g, in_file=in_file)
    at = len(g.events())
    g.click(by_mode[mode])
    event = g.count_event(at, "Theme"+mode, "ribbon_action", source="utilities",
                          source_id="uTheme"+mode)
    # A compact selector may close and rebuild after transfer. Reopening its
    # actual menu is not a second selection and must not echo the owner event.
    _, compact_after, state = theme_strip(g, in_file=in_file)
    require(compact_after == compact and checked(state[mode]), f"requested {mode} did not become checked")
    if compact:
        g.key(ESC)
        g.one("compact Theme menu closed", kinds={"ToolBar"}, name=g.labels["AtlasUtilities"],
              where=lambda _: not g.choose(g.last, kinds={"Menu"}, name=g.labels["AtlasUtilities"]))
        if in_file:
            g.one("one Escape preserves parent File page", kinds={"Window","Pane"},
                  name=g.labels["atlas_file"])
    mode_effective = auto if mode == "System" else mode
    effective, pixels, im = appearance.require_state(g.d, mode_effective)
    if screenshot:
        im.save(g.evidence / (screenshot + ".png"))
    return {"requested": mode, "effective": effective, "compact": compact,
            "in_file": in_file, "callback": event, "palette": pixels}


def detail_contrast(g, effective, tag):
    current = g.one("actual selected Atlas index row", kinds={"ListItem"},
                    where=lambda r:r["selected"] is True)
    x,y,r,b=box_in_client(g.d,current)
    scale = g.d.scale()
    roi=(x+round(8*scale),y+int((b-y)*.51),min(r-round(7*scale),x+round(125*scale)),b-round(4*scale))
    a,v,c,w=roi
    require(a<c and v<w, f"no usable lower line in real card row: {roi}")
    f=g.d.stable_frame((a/scale,v/scale,(c-a)/scale,(w-v)/scale),tag)
    raw=f.region(a,v,c-a,w-v)
    result=sample_contrast(roi,(tuple(raw[i:i+3]) for i in range(0,len(raw),3)),SELECTED[effective])
    require(result["passes"], f"selected Atlas card detail below 4.5:1: {result}")
    return result


def shell(g, rec, auto):
    frames = []
    tabs = rec["tabs"] = []
    rec["selected_detail_contrast"]={}
    rec["shell"]=frames
    for width in (940, 520, 340):
        g.d.resize(width, 640)
        g.tab("atlas")
        rail, compact, _ = theme_strip(g, in_file=False, show_menu=False)
        frames.append({"width": width, "client": list(g.d.client()), "dpi": round(g.d.scale()*96),
                       "toolbar": list(box_in_client(g.d, rail)), "compact": compact})
        if width == 940:
            for tab, anchor in (("controls", "galleryCaption"), ("layout", "btnLayoutAccent"),
                                ("features", "featureSheet"), ("atlas", "btnAdd")):
                before = len(g.events())
                g.tab(tab)
                g.one(f"{tab} has a real command surface", kinds=ACTIONS, name=g.labels[anchor])
                tabs.append(g.count_event(before, tab, "ribbon_select_tab"))
                theme_strip(g, in_file=False, show_menu=False)
        for mode in ("Light", "Dark", "System"):
            actual=change_theme(g, mode, auto, screenshot=f"theme-{width}-{mode.lower()}")
            frames.append(actual)
            if width==940:
                rec["selected_detail_contrast"][mode]=detail_contrast(
                    g,actual["effective"],f"selected-detail-{mode.lower()}")
        frames.append(change_theme(g, "Light", auto, in_file=True, screenshot=f"file-{width}-light"))
        g.file_close()
        g.tab("atlas")
        g.body("edtPath", kinds=TEXT)
    require(any(r.get("compact") for r in frames), "the narrow Theme-menu tier was not exercised")
    g.d.resize(940, 640)
    g.tab("atlas")
    change_theme(g, "System", auto)


def file_keyboard(g, rec):
    # Private window messages with one translated Unicode character. Not
    # physical input or IME. Require a behavioural focus witness: with
    # no pointer interaction, one Enter after Escape must reopen File.
    g.d.resize(940,640)
    at=len(g.events())
    with owned_keyboard(g):
        g.d.key(0x79)
        time.sleep(.28)
        g.d.text("f")
        g.one("F10 + translated F opens real Backstage", kinds={"Window","Pane"},
              name=g.labels["atlas_file"])
        rec["file_keyboard_open"] = g.count_event(at,"atlas_file","ribbon_navigation",source="backstage")
        g.d.key(ESC)
        restored=g.one("first Escape closed File",kinds=ACTIONS,name=g.labels["atlas_file"],
                       where=lambda r:not g.choose(g.last,kinds={"Window","Pane"},
                                                   name=g.labels["atlas_file"]))
        at=len(g.events())
        g.d.key(ENTER)
        g.one("single Enter reopens File without pointer since Escape",kinds={"Window","Pane"},
              name=g.labels["atlas_file"])
        rec["file_keyboard_return"] = {"uia_has_focus": restored["focused"],
                                       "reopen":g.count_event(at,"atlas_file","ribbon_navigation",
                                                              source="backstage")}
        g.d.key(ESC)
        g.one("close reopened File",kinds=ACTIONS,name=g.labels["atlas_file"],
              where=lambda r:not g.choose(g.last,kinds={"Window","Pane"},name=g.labels["atlas_file"]))


def fixture_files(g):
    cwd = g.evidence
    other = base64.b64encode(marker_png(OTHER_INK)).decode("ascii")
    cards = [record("Atlas baseline", "witness-a", ready=True),
             record("Another proof", "witness-b", png=other)]
    baseline = cwd / "witness.atlas.json"
    baseline.write_text(json.dumps(doc(cards), ensure_ascii=False), encoding="utf-8")
    (cwd / "rejected.atlas.json").write_text('{"cards": malformed}', encoding="utf-8")
    (cwd / "empty.atlas.json").write_text(json.dumps(doc([])), encoding="utf-8")
    (cwd / "bad.png").write_bytes(b"not a PNG")
    imported = marker_png(IMPORT_INK)
    assert len({PNG, base64.b64decode(other), imported}) == 3
    (cwd / "import.png").write_bytes(imported)
    return cards, baseline


def load_baseline(g):
    cards, path = fixture_files(g)
    g.path(path.name)
    before = len(g.events())
    g.file_command("btnOpen")
    g.count_event(before, "btnOpen", "ribbon_action", source="backstage")
    g.body("edtTitle", kinds=TEXT, expected=cards[0]["title"])
    require(g.one("synthetic untouched second card", name=cards[1]["title"],
                  kinds={"ListItem"})["selected"] is False, "wrong selected card after Open")
    return cards, path


def pigment_mask(im, color):
    r,g,b = im.split()
    mask = lambda band, v: band.point([255 if x == v else 0 for x in range(256)])
    return ImageChops.multiply(ImageChops.multiply(mask(r,color[0]),mask(g,color[1])),mask(b,color[2]))


def dominant_band(im, color, scale):
    # Both the proof sheet and mini inspector may display the same bitmap.
    # Join overlapping exact runs across adjacent rows and select the uniquely
    # dominant proof-size stripe; do not merge pixels from two separate views.
    mask=pigment_mask(im,color)
    raw=mask.tobytes()
    min_run=round(34*scale)
    runs=re.compile(rb"\xff{"+str(min_run).encode()+b",}")
    parents=[]
    boxes=[]
    amounts=[]
    previous=[]
    def find(k):
        while parents[k]!=k:
            parents[k]=parents[parents[k]]
            k=parents[k]
        return k
    for y in range(mask.height):
        end=(y+1)*mask.width
        current=[]
        for run in runs.finditer(raw,end-mask.width,end):
            x,r=run.start()-(end-mask.width),run.end()-(end-mask.width)
            k=len(boxes)
            boxes.append([x,y,r,y+1])
            amounts.append(r-x)
            parents.append(k)
            for a,b,i in previous:
                i=find(i)
                if x < b and r > a and k!=i:
                    q=boxes[i]
                    m=boxes[k]
                    parents[i]=k
                    boxes[k]=[min(q[0],m[0]),min(q[1],m[1]),max(q[2],m[2]),max(q[3],m[3])]
                    amounts[k]+=amounts[i]
            current.append((x,r,k))
        previous=current
    bands=[]
    for i,coords in enumerate(boxes):
        x,y,r,b=coords
        if parents[i]==i and r-x>=46*scale and b-y>=170*scale:
            coverage=amounts[i]/((r-x)*(b-y))
            if coverage>=.85:
                bands.append((amounts[i],tuple(coords)))
    require(len(bands)==1, f"exact color {color} must give one proof-size band, not UI/thumbnail: {bands}")
    return bands[0][1]


def art_bands(im, colors, scale):
    boxes=[dominant_band(im,color,scale) for color in colors]
    base = boxes[0]
    for previous, current in zip(boxes, boxes[1:]):
        # A linear-sampled transition is one source pixel. The narrower of
        # our corpus images is 32px across a 480 DIP target: max 15 DIP,
        # plus two physical pixels for quantisation at non-integer DPI.
        require(abs(current[1]-base[1]) <= 4*scale and abs(current[3]-base[3]) <= 4*scale
                and 0 <= current[0]-previous[2] <= (480/32)*scale+2,
                f"independent exact colours did not paint neighbouring columns of the same artwork: {boxes}")
    return boxes


def proof_pixels(g, tag, frame=None, *, colors=ORIGINAL_INK):
    # UIA exposes the actual large proof art as an Image and the
    # inspector preview as a separate Image. Resolve the real FMX ID now.
    node=g.body("imgCard",kinds={"Image"})
    x,y,r,b=box_in_client(g.d,node)
    im=paint(g.d,tag,frame)
    require(0<=x<r<=im.width and 0<=y<b<=im.height,
            f"actual imgCard viewport is outside the screenshot: {(x,y,r,b)}")
    crop=im.crop((x,y,r,b))
    boxes=art_bands(crop,colors,g.d.scale())
    absolute=[(x+a,y+v,x+c,y+w) for a,v,c,w in boxes]
    paint_only=crop.crop((boxes[0][0],boxes[0][1],boxes[-1][2],boxes[-1][3]))
    return {"raster_boxes":absolute,"imgCard_bounds":[x,y,r,b],
            "raster_colors":colors,"exact_crop":paint_only}


def document(g, rec):
    opened = rec["document"] = {}
    g.path("")
    before = len(g.events())
    g.file_command("btnOpen")
    opened["native_cancel"] = g.dismiss_native(CANCEL)
    g.count_event(before, "btnOpen", "ribbon_action", source="backstage")
    g.file_close()
    cards, baseline = load_baseline(g)
    baseline_bytes = baseline.read_bytes()
    image = proof_pixels(g, "rgba-original")
    opened["live_art"] = {k:v for k,v in image.items() if k != "exact_crop"}
    # Edit the actual Unicode field. The denied selection must preserve draft,
    # selected row, and painted artwork; then a valid Revert must restore bytes.
    draft = TESTTITLE
    g.edit("edtTitle", draft)
    g.tab("layout")
    g.tab("atlas")
    g.body("edtTitle",kinds=TEXT,expected=draft)
    change_theme(g, "Dark", appearance.os_mode() or "Dark")
    g.body("edtTitle",kinds=TEXT,expected=draft)
    long_path = "д" * 280 + ".atlas.json"
    g.path(long_path)  # this is only typed, not used as a path or written
    g.body("edtPath",kinds=TEXT,expected=long_path)
    g.path("")
    opened["long_path_unicode_scalars"]=len(long_path)
    opened["theme_and_tab_kept_draft"]=True
    other = cards[1]["title"]
    for _ in range(2):
        g.click(g.one("other index row", kinds={"ListItem"}, name=other))
        g.status("Apply or revert")
        g.body("edtTitle", kinds=TEXT, expected=draft)
        g.one("still selected original row", kinds={"ListItem"}, name=cards[0]["title"],
              where=lambda r: r["selected"] is True)
    denied = proof_pixels(g, "rgba-denied-selection")
    require(denied["exact_crop"].tobytes() == image["exact_crop"].tobytes(),
            "a rejected card selection changed the underlying proof")
    before = len(g.events())
    g.act("btnRevert")
    opened["revert"] = g.count_event(before, "btnRevert", "ribbon_action")
    g.body("edtTitle", kinds=TEXT, expected=cards[0]["title"])
    g.one("Revert made Apply disabled", name=g.labels["btnApply"], kinds=ACTIONS,
          enabled=False, where=lambda r: r["name"] == g.labels["btnApply"],
          parent=g.one("real card group", kinds={"Group"}, name=g.labels["cards"], ident="cards"))
    g.click(g.one("other row now permitted", kinds={"ListItem"}, name=other))
    g.body("edtTitle", kinds=TEXT, expected=other)
    g.click(g.one("back to first row", kinds={"ListItem"}, name=cards[0]["title"]))
    g.body("edtTitle", kinds=TEXT, expected=cards[0]["title"])
    # Decline discard without typing a negative path after the fact. Check
    # the actual native prompt, preserve state, then exercise failures.
    g.edit("edtTitle", draft)
    g.file_command("btnNew")
    opened["dirty_new_no"] = g.dismiss_native(NO)
    g.file_close()
    g.body("edtTitle", kinds=TEXT, expected=draft)
    g.path(baseline.name)
    g.file_command("btnOpen")
    opened["dirty_open_no"] = g.dismiss_native(NO)
    g.file_close()
    g.body("edtTitle", kinds=TEXT, expected=draft)
    g.d.post(ng.WM_CLOSE)
    opened["dirty_close_no"] = g.dismiss_native(NO)
    g.body("edtTitle", kinds=TEXT, expected=draft)
    opened["rejected_files"] = []
    for name, command in (("rejected.atlas.json","btnOpen"), ("empty.atlas.json","btnOpen"),
                          ("missing.atlas.json","btnOpen"), ("bad.png","btnImport"),
                          ("missing-folder/out.atlas.json","btnSave"),
                          ("missing-folder/no-partial.png","btnExport")):
        g.path(name)
        before = len(g.events())
        g.file_command(command)
        event = g.count_event(before, command, "ribbon_action", source="backstage")
        dlg = g.one("File remains/restores after failed I/O", kinds={"Window","Pane"},
                    name=g.labels["atlas_file"])
        page = "atlas_media" if command in ("btnImport","btnExport") else "atlas_files"
        g.one("prior File page is preserved", parent=dlg, kinds=TABS, name=g.labels[page],
              where=lambda v:v["selected"] is True)
        message = g.one(f"visible live File error for {name}", parent=dlg,
                        where=lambda v: "Action failed:" in (v["name"] or v["value"] or ""))
        g.file_close()
        g.body("edtPath", kinds=TEXT, expected=name)
        g.body("edtTitle", kinds=TEXT, expected=draft)
        g.one("failed command kept current index selection", name=cards[0]["title"],
              kinds={"ListItem"}, where=lambda v:v["selected"] is True)
        require(not (g.evidence / "missing-folder").exists(), "failed save wrote a substitute path")
        require(baseline.read_bytes() == baseline_bytes, "failure modified input document")
        opened["rejected_files"].append({"input":name, "event":event, "visible_error":message["name"] or message["value"]})
    prior = g.evidence / "scratch.atlas.json"
    prior.write_bytes(b"fixture that must remain byte-identical on overwrite refusal")
    before_refuse = prior.read_bytes()
    g.path(prior.name)
    g.file_command("btnSave")
    opened["overwrite_no"] = g.dismiss_native(NO)
    require(prior.read_bytes() == before_refuse, "declined overwrite changed existing file")
    g.file_close()
    g.body("edtTitle", kinds=TEXT, expected=draft)
    # Apply and Save As are separate owner actions; both must route once.
    caption = "Edited caption — current draft"
    g.edit("edtCaption", caption)
    g.click(g.body("chkReady"))
    g.one("Ready is toggled off for modified first card", ident="chkReady",
          where=lambda r: not checked(r))
    before = len(g.events())
    g.act("btnApply", parent=g.one("Atlas command group", kinds={"Group"}, name=g.labels["cards"], ident="cards"))
    opened["apply"] = g.count_event(before, "btnApply", "ribbon_action")
    out = g.evidence / "roundtrip.atlas.json"
    g.path(out.name)
    g.file_command("btnSave")
    ng.await_observed("real Save As file", lambda: out.is_file())
    saved = json.loads(out.read_text("utf-8-sig"))
    expected = [dict(cards[0], title=draft, caption=caption, ready=False), cards[1]]
    require(saved == doc(expected), f"actual Save As changed unedited row or lost draft: {saved}")
    require(baseline.read_bytes() == baseline_bytes, "Save As changed input document")
    opened.update({"output_sha256":ui.sha(out), "input_sha256":ui.sha(baseline),
                   "untouched_second_card":True})
    # Use a genuinely new painted input, not the bytes already on screen.
    existing = g.evidence / "import.png"
    g.path(existing.name)
    g.file_command("btnImport")
    g.file_close()
    g.status("Imported:")
    imported = proof_pixels(g, "rgba-imported", colors=IMPORT_INK)
    require(all(pigment_mask(imported["exact_crop"], c).getbbox() is None for c in ORIGINAL_INK),
            "old artwork survived in the imported artwork crop")
    export = g.evidence / "proof.png"
    require(not export.exists(), "PNG test destination already exists")
    g.d.resize(520, 484)
    g.path(export.name)
    g.file_command("btnExport")
    dimensions, rendered = ng.await_observed("real design-size PNG export", lambda: stable_png(export))
    require(dimensions == (940,640), f"PNG captures resized/File view rather than design: {dimensions}")
    bands = art_bands(rendered, IMPORT_INK, 1)
    first, last = bands[0], bands[-1]
    roi = rendered.crop((first[0],first[1],last[2],last[3]))
    require(all(pigment_mask(roi,c).getbbox() is None for c in ORIGINAL_INK),
            "exported picture crop shows old source pixels")
    live_dip = [[round(coord/g.d.scale()) for coord in b] for b in imported["raster_boxes"]]
    require(all(abs(a-b)<=8 for l,r in zip(live_dip,bands,strict=True) for a,b in zip(l,r,strict=True)),
            f"actual draft art geometry differs between wide scene and export: {live_dip} / {bands}")
    opened["export"] = {"size":dimensions, "sha256":ui.sha(export), "raster_bands":bands,
                        "old_source_absent":True,"live_raster_dip":live_dip}
    g.d.resize(940, 640)
    copy = g.evidence / "imported.atlas.json"
    g.path(copy.name)
    g.file_command("btnSave")
    ng.await_observed("imported draft persisted", copy.is_file)
    with_import = json.loads(copy.read_text("utf-8-sig"))
    require(with_import == doc([dict(expected[0],png=base64.b64encode(existing.read_bytes()).decode("ascii")),
                                expected[1]]), "saving imported draft lost original PNG bytes or other card state")
    opened["import_saved_sha256"] = ui.sha(copy)
    g.path(out.name)
    g.file_command("btnOpen")
    g.body("edtTitle", kinds=TEXT, expected=draft)
    g.body("edtCaption", kinds=TEXT, expected=caption)
    require(not checked(g.body("chkReady")), "reopen did not restore stored Ready")
    opened["reopened_saved_atlas"] = True



def gallery_option(g, ident):
    return g.one(f"real selectable image tile {ident}", kinds=CELL, name=g.labels[ident],
                 where=lambda r: r["selected"] is not None, enabled=True)


def open_gallery(g):
    g.tab("picture")
    tag = g.labels["studyGallery"]
    pool = g.choose(g.rows(), kinds=ACTIONS, enabled=True,
                    where=lambda r: r["name"] in (tag, "Options for " + tag))
    if not pool:
        g.act("pictureArt")
    trigger = g.one("actual gallery dropdown affordance", kinds=ACTIONS, enabled=True,
                     where=lambda r: r["name"] in (tag, "Options for " + tag))
    g.click(trigger)
    return g.one("image gallery Grid", kinds={"DataGrid", "Table", "List"},
                 where=lambda r: r["name"] == tag)


def gallery(g, rec, assets):
    out = rec["gallery"] = {}
    cards, _ = load_baseline(g)
    g.d.resize(940, 640)
    grid = open_gallery(g)
    at = len(g.events())
    tile = gallery_option(g, "dunes")
    left, top, right, bottom = box_in_client(g.d, tile)
    point = ng.pack_pt(round((left+right)/2), round((top+bottom)/2))
    g.d.post(ng.WM_MOUSEMOVE, 0, point)
    time.sleep(.28)
    g.key(ESC)
    g.one("gallery closed on one Escape", kinds=TABS, name=g.labels["picture"],
          where=lambda _: not g.choose(g.last, kinds={"DataGrid", "Table", "List"},
                                       name=grid["name"]))
    require(not [e for e in g.events()[at:] if e.get("id") == "studyGallery"],
            "uncommitted gallery hover/Escape changed the owner")
    unchanged = g.evidence / "hover-cancel.atlas.json"
    g.path(unchanged.name)
    g.file_command("btnSave")
    ng.await_observed("save after canceled gallery", unchanged.is_file)
    require(json.loads(unchanged.read_text("utf-8-sig")) == doc(cards),
            "gallery hover and Escape changed stored title, art, or record order")
    out["hover_escape_unchanged"] = True
    out["samples"] = []
    for ident in KEYS:
        png = assets / (ident + ".png")
        preview = assets / "thumbs" / (ident + ".png")
        require(stable_png(png)[0] == (480,250) and stable_png(preview)[0] == (240,125)
                and ui.sha(png) != ui.sha(preview), f"assets for {ident} are not independent")
        open_gallery(g)
        tile = gallery_option(g, ident)
        if ident == KEYS[0]:
            frame = paint(g.d, "six-studies-visible")
            # Exercise real supplied image bands in the tile rather than a
            # title/icon-only placeholder. The thumbnail has mixed pigments;
            # large flat UI colors or sparse glyph pixels cannot pass.
            coords = box_in_client(g.d, tile)
            crop = frame.crop(coords)
            require(len(crop.getcolors(crop.width * crop.height)) >= 60,
                    f"{ident} tile looks like a placeholder: {coords}")
        before = len(g.events())
        g.click(tile)
        event = g.count_event(before, "studyGallery", "ribbon_change", item_id=ident)
        result = g.evidence / ("picked-" + ident + ".atlas.json")
        g.path(result.name)
        g.file_command("btnSave")
        ng.await_observed(f"actual saved sample {ident}", result.is_file)
        saved = json.loads(result.read_text("utf-8-sig"))
        require(saved["cards"][1] == cards[1], f"{ident} changed the unrelated second card")
        body = base64.b64decode(saved["cards"][0]["png"], validate=True)
        require(body == png.read_bytes() and body != preview.read_bytes(),
                f"{ident} did not save its exact full original")
        out["samples"].append({"key":ident, "event":event, "original_sha256":ui.sha(png),
                               "thumbnail_sha256":ui.sha(preview), "saved_sha256":ui.sha(result)})
    g.tab("controls")
    g.expect_absent(kinds=TABS, name=g.labels["picture"])
    g.tab("atlas")
    g.one("Picture context restored on Atlas", kinds=TABS, name=g.labels["picture"])
    out["context_tracks_page"] = True


def live_input_search(g):
    # The worksheet may scroll independently of the Ribbon. Pin the live,
    # owned scroll viewport, not a legacy top-toolbar-relative position.
    scroll=g.one("real input worksheet scroll viewport",ident="inpPageScroll",
                 where=lambda r:r["scroll_y"] is not None and r["scroll_y"]>=0)
    x,y,r,b=box_in_client(g.d,scroll)
    xy=((x+(r-x)*.91)/g.d.scale(),(y+(b-y)*.77)/g.d.scale())
    trigger=None
    for _ in range(5):
        found=g.choose(g.rows(),ident="inpSearch",kinds={"ComboBox","Button"},enabled=True)
        if len(found)==1:
            trigger=found[0]
            break
        ui.wheel(g.d,*xy,-4)
    require(trigger is not None,"valid search never came into viewport after real wheel input")
    g.click(trigger)
    first=g.one("live popup search",kinds=TEXT|{"ComboBox"},name="Search by name",enabled=True)
    absent, wanted = "Harbor", "Pamir"
    search = {"kinds": TEXT|{"ComboBox"}, "name": "Search by name"}
    with owned_keyboard(g):
        g.click(first)
        g.d.text(absent)
        negative = g.one("absent query reached the owned editor", **search,
                         where=lambda n:n["value"]==absent)
    g.one("real update to no results",where=lambda n:"No matches"==(n["name"] or n["value"]))
    g.expect_absent(name=wanted,kinds={"ListItem","DataItem","MenuItem"})
    with owned_keyboard(g):
        g.d.key(END)
        # Clear the actual ASCII input, not a constant from a different fixture.
        for _ in negative["value"]:
            g.d.key(0x08)
            time.sleep(.04)
        cleared = g.one("old search fully cleared in the live editor", **search,
                        where=lambda n:n["value"]=="")
        g.d.text(wanted)
        positive = g.one("new query reached the live editor", **search,
                         where=lambda n:n["value"]==wanted)
    item=g.one("real filtered place Pamir",name="Pamir",kinds={"ListItem","DataItem","MenuItem"},
               enabled=True)
    g.click(item)
    g.one("selected place rendered in closed combo",ident="inpSearch",kinds={"ComboBox","Button"},
          where=lambda n:"Pamir" in (n["name"] or "") or "Pamir" in (n["value"] or ""))
    ui.wheel(g.d,*xy,24)
    result=g.one("Delphi accepted the stable place",where=lambda r:
                 "Location: Pamir" in (r["name"] or r["value"] or ""))
    return {"absent_query":negative["value"],"cleared_query":cleared["value"],
            "selection":positive["value"],"owner_status":result["name"] or result["value"]}


def layout_anchors(g):
    scale=g.d.scale()
    shapes={"rail":(113,96,161),"center":(156,205,203)}
    result={}
    for width,height in ((940,640),(1120,700),(640,420)):
        g.d.resize(width,height)
        def captured():
            f=g.d.visible_frame()
            if f is None:
                return None
            im=Image.frombytes("RGB",(f.width,f.height),f.rgb)
            extents={k:pigment_mask(im,v).getbbox() for k,v in shapes.items()}
            return (f,extents) if all(extents.values()) else None
        frame,boxes=ng.await_observed(f"real authored anchors at {width} x {height}",captured,6)
        # One of the real regressions was the lower caption occluding the
        # rail. Require separate geometry rather than merely finding its hue.
        def separated():
            rows=g.rows()
            hints=g.choose(rows,kinds={"Group"},ident="LayoutActionHint")
            wells=g.choose(rows,kinds={"Group"},ident="LayoutWell")
            if len(hints)!=1 or len(wells)!=1:
                return None
            hint=box_in_client(g.d,hints[0])
            well=box_in_client(g.d,wells[0])
            rail,center=boxes["rail"],boxes["center"]
            intersection=(min(rail[2],hint[2])-max(rail[0],hint[0]),
                          min(rail[3],hint[3])-max(rail[1],hint[1]))
            if min(intersection)>0:
                return None
            if not (well[0]<=center[0]<center[2]<=well[2] and
                    well[1]<=center[1]<center[3]<=well[3]):
                return None
            return {"right_bottom_caption":hint,"all_four_well":well}
        boxes.update(ng.await_observed("separate anchors and centered marker inside its well",separated,4))
        frame.save(g.evidence / f"layout-anchors-{width}.png")
        result[f"{width}x{height}"]={k:[round(n/scale,2) for n in values] for k,values in boxes.items()}
    old=result["940x640"]
    for key,w,h in (("1120x700",180,60),("640x420",-300,-220)):
        n=result[key]
        targets={"rail":(0,0,w,0),"center":(w/2,h/2,w/2,h/2)}
        for name,expected in targets.items():
            deltas=[v-b for v,b in zip(n[name],old[name],strict=True)]
            require(all(abs(a-b)<=3 for a,b in zip(deltas,expected,strict=True)),
                    f"physical {name} lost responsive anchors at {key}: {deltas} vs {expected}")
    g.d.resize(940,640)
    return result


def layout_case(g,out):
    g.tab("layout")
    control = g.one("real Layout Accent toggle", kinds=ACTIONS, name=g.labels["btnLayoutAccent"])
    initial = checked(control)
    before = len(g.events())
    g.click(control)
    out["Layout"] = g.count_event(before, "btnLayoutAccent", "ribbon_action")
    g.one("checked Layout Accent", kinds=ACTIONS, name=g.labels["btnLayoutAccent"],
          where=lambda r: checked(r) is (not initial))
    require(initial is False,"unexpected non-default accent in a new Atlas session")
    out["layout_anchors"]=layout_anchors(g)


def features(g, rec):
    g.d.resize(940, 640)
    g.tab("features")
    out = rec["features"] = {}
    def worksheet_selected(ident):
        return g.one(f"selected native worksheet {ident}",kinds=TABS,name=g.labels[ident],
                     where=lambda r:r["id"]=="t-"+ident and r["selected"] is True)
    worksheet_selected("TabInputs")
    out["search"]=live_input_search(g)
    for key in ("TabData", "TabOverlays", "TabEvents", "TabInputs"):
        main = g.one("live Ribbon worksheet selector", kinds=ACTIONS,
                     name=g.labels["featureSheet"], enabled=True)
        g.click(main)
        option = g.one(f"real dropdown choice {key}",
                       kinds={"MenuItem", "RadioButton", "ListItem", "DataItem"},
                       name=g.labels[key], enabled=True)
        pos = len(g.events())
        g.click(option)
        out[key] = g.count_event(pos, "featureSheet", item_id=key)
        worksheet_selected(key)
    layout_case(g,out)
    g.tab("controls")
    out["controls"] = g.one("real Controls text command", kinds=ACTIONS,
                            name=g.labels["galleryCaption"])["name"]
    # Honesty: the old deep per-widget/drag/drop suites are a separate cohort;
    # seeing a page/label is not a pass for all controls on the page.


def retail_smoke(g,rec,assets):
    card=json.loads((assets/"sample.atlas.json").read_text("utf-8-sig"))["cards"][0]
    g.body("edtTitle",kinds=TEXT,expected=card["title"])
    before=len(g.events())
    g.file_command("btnOpen")
    rec["native_file_cancel"]=g.dismiss_native(CANCEL)
    rec["open_callback"]=g.count_event(before,"btnOpen","ribbon_action",source="backstage")
    g.file_close()
    g.body("edtTitle",kinds=TEXT,expected=card["title"])


def reopened(g, rec, previous):
    restored = g.evidence / "after-restart.atlas.json"
    restored.write_bytes(previous.read_bytes())
    original_hash = ui.sha(previous)
    require(ui.sha(restored) == original_hash, "reopen fixture unexpectedly changed")
    g.path(restored.name)
    before = len(g.events())
    g.file_command("btnOpen")
    event = g.count_event(before, "btnOpen", "ribbon_action", source="backstage")
    prior = json.loads(previous.read_text("utf-8-sig"))
    g.body("edtTitle", kinds=TEXT, expected=prior["cards"][0]["title"])
    g.body("edtCaption", kinds=TEXT, expected=prior["cards"][0]["caption"])
    chk = g.body("chkReady")
    require(checked(chk) is prior["cards"][0]["ready"], "Ready values differ after fresh process")
    rec["fresh_reopen"] = {"saved_document_sha256":original_hash, "callback":event,
                           "new_pid":g.d.process.pid, "unchanged":ui.sha(restored) == original_hash}


def begin(args):
    exe = args.exe.resolve(strict=True)
    lib = exe.with_name("rune_bridge.dll").resolve(strict=True)
    require(exe.name.casefold() == "runeguidemo.exe",
            "must use the actual packaged Atlas, not an instrumented surrogate")
    pins = {"exe_sha256":ui.sha(exe), "dll_sha256":ui.sha(lib)}
    require(pins == {"exe_sha256":args.exe_sha.lower(), "dll_sha256":args.dll_sha.lower()},
            f"frozen Atlas package pin mismatch: {pins}")
    assets = exe.parent / "atlas-samples"
    pins["ribbon_xml_sha256"] = ui.sha(assets / "atlas-ribbon.xml")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    helper = ui.build_client(out)
    result = {"pins":pins, "scope":"Actual exact Win64 package, private HWND/UIA/PrintWindow. "
                                "Targeted posted input, not compositor scanout or OS IME.",
              "cases":{}, "failures":{}}
    with TestDesktop() as desktop:
        win = ng.WindowSystem(desktop)
        old = win.set_dpi(C.c_void_p(-4))
        try:
            for name in args.only:
                rec = result["cases"][name] = {}
                atlas = None
                try:
                    atlas = Atlas(win, exe, lib, helper, out / name)
                    rec["loaded_module"] = atlas.module
                    rec["dpi"] = round(atlas.d.scale()*96)
                    require(not args.expect_dpi or rec["dpi"] == args.expect_dpi,
                            f"Monitor DPI mismatch: actual {rec['dpi']}, requested {args.expect_dpi}")
                    automatic = appearance.os_mode()
                    if automatic is None:
                        automatic = ng.await_observed("effective System palette",
                                                      lambda: appearance.counts(atlas.d)[0])
                    rec["effective_os"] = automatic
                    if name == "shell":
                        shell(atlas, rec, automatic)
                    elif name == "keyboard":
                        file_keyboard(atlas,rec)
                    elif name == "document":
                        document(atlas, rec)
                    elif name == "gallery":
                        gallery(atlas, rec, assets)
                    elif name == "features":
                        features(atlas, rec)
                    elif name == "layout":
                        rec["layout"]={}
                        layout_case(atlas,rec["layout"])
                    elif name == "smoke":
                        retail_smoke(atlas,rec,assets)
                    else:
                        raise AssertionError(f"unknown case {name}")
                    atlas.safe_close()
                    if name == "document":
                        first = atlas.d.process.pid
                        atlas.close()
                        atlas = None
                        atlas = Atlas(win, exe, lib, helper, out / "reopened")
                        require(atlas.d.process.pid != first, "reopen did not use a fresh process")
                        reopened(atlas, rec, out / name / "roundtrip.atlas.json")
                        atlas.safe_close()
                    rec["complete"] = True
                    print("PASS Atlas", name, flush=True)
                except (AssertionError, OSError, RuntimeError, subprocess.SubprocessError, ValueError) as exc:
                    rec["complete"] = False
                    result["failures"][name] = f"{type(exc).__name__}: {exc}"
                    print("FAIL Atlas", name, exc, flush=True)
                    if atlas is not None and atlas.d.process.poll() is None:
                        try:
                            atlas.d.save_frame("failure")
                        except (AssertionError, OSError):
                            pass
                finally:
                    if atlas is not None:
                        atlas.close()
                    (out / "receipt.json").write_text(json.dumps(result, indent=2, ensure_ascii=False),
                                                      encoding="utf-8")
        finally:
            if old:
                win.set_dpi(old)
    return bool(result["failures"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--exe-sha", required=True)
    parser.add_argument("--dll-sha", required=True)
    parser.add_argument("--expect-dpi", type=int)
    parser.add_argument("--only", choices=["shell","keyboard","document","gallery","features","layout","smoke"],
                        nargs="+", default=["shell", "keyboard", "document", "gallery", "features"])
    args = parser.parse_args()
    require(len(args.only) == len(set(args.only)), "each actual test case may run once per receipt")
    return int(begin(args))


if __name__ == "__main__":
    raise SystemExit(main())
