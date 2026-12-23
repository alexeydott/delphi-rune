"""Wave5 retail-native acceptance, scoped to test-owned Win64 Rune windows."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import ctypes as C
import ctypes.wintypes as W
from dataclasses import asdict
import json
import os
from pathlib import Path
import re
import subprocess
import time

import demo_appearance_win64 as appearance
import gui_atlas_ribbon_win64 as atlas
import native_gui_probe as ng
import theme_native_win64 as ui
from atlas_content_theme_win64 import box_in_client
from feature_module_witness import witness
from gui_controls_wave4_win64 import Lab, ITEMS
from gui_ribbon_surfaces_wave3_win64 import owned_keyboard
from isolated_win32 import TestDesktop, api, check_os
from observatory_pixels import fit_video, picture, ordering
from verify_controls_wave5 import CLIP_SHA
from visual_probe import require

OK="control_change"
APP="control_action"
STATUS="control_status"
VK_CONTROL, VK_LCONTROL, VK_APPS, VK_HOME, VK_END = 17,162,93,36,35
LBUTTONDOWN, LBUTTONUP, RBUTTONDOWN, RBUTTONUP = 0x0201,0x0202,0x0204,0x0205
SHOWN_LINK={"Hyperlink","Link"}
MEDIA_CLOCK=re.compile(r"^(?P<state>.*?) · (?P<time>\d+:\d{2}\.\d) / (?P<duration>\d+:\d{2}\.\d|\?:\?\?)$")


class Observatory(Lab):
    def sheet(self, ident):
        self.tab("features")
        self.act("featureSheet")
        option=self.one("real authored worksheet",kinds=ITEMS,name=self.labels[ident],enabled=True)
        a=len(self.events())
        self.click(option)
        used=self.count_event(a,"featureSheet","ribbon_action",item_id=ident)
        self.one("active real worksheet",kinds=atlas.TABS,name=self.labels[ident],
                 where=lambda r:r["id"]=="t-"+ident and r["selected"] is True)
        return used

    def enter(self):
        return self.sheet("TabObservatory")

    def outcome(self, value):
        def match(row):
            shown=row["name"] or row["value"] or ""
            if value not in shown:
                return False
            root=self.choose(self.last,ident="obsOutcome",kinds={"Group"})
            parents={atlas.rowid(r):r for r in self.last}
            return atlas.body_id(row,"obsOutcome") or any(atlas.descendant(row,u,parents) for u in root)
        row=self.one(f"visible actual observatory outcome {value!r}",where=match)
        return row["name"] or row["value"]

    def viewport(self):
        return self.one("real observatory worksheet viewport",ident="obsScroll",
                        where=lambda r:r["scroll_y"] is not None and r["scroll_y"]>=0)

    def within(self, ident, **query):
        """Reveal the entire important control, not a clipped clickable surrogate."""
        for _ in range(5):
            item=self.seek(ident,**query)
            view=self.viewport()
            top=box_in_client(self.d,view)
            b=box_in_client(self.d,item)
            if top[1]<=b[1] and b[3]<=top[3]+1:
                return item
            require(b[3]-b[1]<top[3]-top[1]+1,"worksheet viewport cannot fit the control")
            scale=self.d.scale()
            x=(top[0]+(top[2]-top[0])*.93)/scale
            y=(top[1]+top[3])/2/scale
            ui.wheel(self.d,x,y,1 if b[1]<top[1] else -1)
            ng.await_observed("real wheel changed the worksheet viewport",
                              lambda:self.viewport()["scroll_y"]!=view["scroll_y"],2)
        raise AssertionError(f"whole actual {ident} did not enter the viewport")

    def command(self, ident):
        if not self.choose(self.rows(),kinds=atlas.ACTIONS,name=self.labels[ident],enabled=True):
            group=self.one("real collapsed observatory commands",kinds={"Button","MenuItem"},
                           name=self.labels["observatoryActions"],enabled=True)
            self.click(group)
        self.act(ident)

    @staticmethod
    def editorial_text(r):
        # Windows UIA exposes CRLF for a multiline text box even when authored
        # and committed Rune text uses LF. No other character is normalized.
        return r["value"].replace("\r\n","\n")

    def editor(self, text=None):
        def field(r):
            return isinstance(r["value"],str) and (text is None or self.editorial_text(r)==text)
        if text is None:
            return self.seek("obsCode",kinds={"Edit","Document"},where=field)
        return self.one(f"native editor preserved the exact draft ({len(text)} scalars)",
                        ident="obsCode",kinds={"Edit","Document"},where=field)

    def widget_event(self,at,ident,action,event=OK,**facts):
        if ident!="obsMedia":
            return self.count_event(at,ident,event,action=action,source="widget",**facts)

        def lane():
            rows=[r for r in self.events()[at:] if r.get("id")==ident and
                  r.get("source")=="widget" and r.get("event")==event]
            # Multiple actual backend transitions can follow one user request.
            # Do not let status events conceal a duplicate user Play/Seek.
            if event==STATUS:
                rows=[r for r in rows if all(r.get(k)==v for k,v in facts.items())]
            return rows or None

        hits=ng.await_observed(f"authentic {event} {action}",lane,4)
        if event!=STATUS:
            time.sleep(.16)
            hits=lane()
            require(len(hits)==1,f"not exactly one {ident} user transport: {hits}")
        hit=hits[0]
        require(hit.get("action")==action and all(hit.get(k)==v for k,v in facts.items()),
                f"wrong distinct media observation / command: {hit}")
        return hit

    def media_control(self,key, name, *, enabled=None, kinds=atlas.ACTIONS):
        return self.one("actual media transport "+name,kinds=kinds,name=name,enabled=enabled,
                        where=lambda r:atlas.body_id(r,"obsMedia") and
                        (r["id"] or "").endswith("-"+key))

    def media_clock(self, state=None):
        def match(r):
            value=MEDIA_CLOCK.fullmatch(r["name"] or r["value"] or "")
            return bool(value) and (state is None or value["state"]==state)
        node=self.one(f"actual media decoder status / clock, state {state!r}",ident="obsMedia",
                      where=match,timeout=5)
        b=MEDIA_CLOCK.fullmatch(node["name"] or node["value"])
        def sec(v):
            m,s=v.split(":"); return int(m)*60+float(s)
        return {"state":b["state"],"position_s":sec(b["time"]),
                "duration_s":None if b["duration"]=="?:??" else sec(b["duration"])}


def position(g,row):
    q=box_in_client(g.d,row)
    return (q[0]+q[2])//2,(q[1]+q[3])//2


def mouse(g,pt,kind="left",*,send_move=True):
    """One click on an actual owned element, optionally without a hover event."""
    x,y=pt
    w,h=g.d.client()
    require(0<=x<w and 0<=y<h,f"input outside the private desktop window: {pt}")
    pack=ng.pack_pt(x,y)
    if send_move:
        g.d.post(ng.WM_MOUSEMOVE,0,pack)
        time.sleep(.045)
    down,up,flag=(LBUTTONDOWN,LBUTTONUP,1) if kind=="left" else (RBUTTONDOWN,RBUTTONUP,2)
    g.d.post(down,flag,pack)
    time.sleep(.045)
    g.d.post(up,0,pack)


def drag(g,start,end):
    points=[(round(a+(b-a)*t/5),round(c+(d-c)*t/5)) for t in range(6)
            for a,c,b,d in [(start[0],start[1],end[0],end[1])]]
    w,h=g.d.client()
    require(all(0<=x<w and 0<=y<h for x,y in points),"drag outside actual owned client")
    first=ng.pack_pt(*points[0])
    g.d.post(ng.WM_MOUSEMOVE,0,first)
    time.sleep(.06)
    g.d.post(LBUTTONDOWN,1,first)
    try:
        for pt in points[1:]:
            g.d.post(ng.WM_MOUSEMOVE,1,ng.pack_pt(*pt))
            time.sleep(.06)
    finally:
        g.d.post(LBUTTONUP,0,ng.pack_pt(*end))


@contextmanager
def control_key(g):
    """Controller state of the attached *private test* queue only, restored exactly."""
    d=g.d
    d.check_target()
    user=C.WinDLL("user32",use_last_error=True)
    fetch=api(user,"GetKeyboardState",W.BOOL,C.POINTER(C.c_ubyte))
    change=api(user,"SetKeyboardState",W.BOOL,C.POINTER(C.c_ubyte))
    focus=api(user,"GetFocus",W.HWND)
    require(focus()==d.hwnd,"modifier is not associated with our private focused HWND")
    old=(C.c_ubyte*256)()
    check_os(fetch(old),"read private modifier state")
    live=(C.c_ubyte*256).from_buffer_copy(old)
    live[VK_CONTROL]=live[VK_LCONTROL]=0x80
    check_os(change(live),"hold Ctrl only for the test-owned input queue")
    try:
        yield
    finally:
        check_os(change(old),"restore original private modifier state")


def chart_case(g, rec, *, check_hover=False):
    rec["navigation"]=g.enter()
    option_kinds={"ListItem","DataItem","RadioButton","Button"}
    def band(key,label):
        return g.seek("obsChart",kinds=option_kinds,
                      where=lambda r:label in r["name"] and
                      ("-category-" in (r["id"] or "")) and (r["id"] or "").endswith(key.encode().hex()))
    dawn=band("dawn","Рассвет")
    require(dawn["selected"] is True and "18" in dawn["name"],"initial real chart band is not the selected reading")
    dusk=band("dusk","Сумерки")
    # Category text is always on the axis. Require the separate numeric readout.
    readout=lambda r:r["name"]=="32"
    g.expect_absent(ident="obsChart",kinds={"Text"},where=readout)
    a=len(g.events())
    dusk_p=position(g,dusk)
    g.d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(dusk_p[0]-2,dusk_p[1]))
    time.sleep(.07)
    g.d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(*dusk_p))
    if check_hover:
        g.one("real chart hover data value",ident="obsChart",kinds={"Text"},where=readout)
        rec["observed_hover_value"]=32
    g.no_widget_since(a,"obsChart")
    require(band("dawn","Рассвет")["selected"] is True,"hover changed the owner selection")
    noon=band("noon","Полдень")
    a=len(g.events())
    mouse(g,position(g,noon),send_move=False)
    rec["direct_other_band"]=g.widget_event(a,"obsChart","select",item_id="noon")
    g.outcome("Показание: Полдень · 76 лк")
    require(band("noon","Полдень")["selected"] is True,"real selected band did not reach UIA")
    g.seek("obsMarkdown",where=lambda r:"Полдень · 76 лк" in
           (r["name"] or r["value"] or ""))
    require(band("noon","Полдень")["selected"] is True,
            "returning from the Markdown readback lost the real chart selection")
    with owned_keyboard(g):
        # The same selected option is a legitimate focus origin and emits no echo.
        a=len(g.events())
        g.click(band("noon","Полдень"))
        g.d.key(VK_HOME)
        g.no_widget_since(a,"obsChart")
        a=len(g.events())
        g.d.key(atlas.ENTER)
        rec["home_enter"]=g.widget_event(a,"obsChart","select",item_id="dawn")
    g.outcome("Показание: Рассвет · 18 лк")
    g.d.resize(640,420)
    require(g.d.logical_size()==(640,420),"expected actual narrow assessment size")
    require(band("dawn","Рассвет")["selected"] is True,"narrow native chart lost stable selection/label")
    atlas.paint(g.d,"observatory-chart-640")


def editor_case(g,rec):
    rec["navigation"]=g.enter()
    row=g.editor()
    initial=g.editorial_text(row)
    require("let min_lux = 12;" in initial and "\n" in initial,"not the authored editable source")
    with owned_keyboard(g):
        g.click(row)
        a=len(g.events())
        with control_key(g):
            g.d.key(VK_END)
            time.sleep(.17)
        g.d.text("🧭")
        g.editor(initial+"🧭")
        g.no_widget_since(a,"obsCode")
        with control_key(g):
            g.d.key(0x5A)
            g.editor(initial)
        with control_key(g):
            g.d.key(0x59)
            g.editor(initial+"🧭")
        g.d.key(atlas.ESC)
        g.editor(initial)
        g.no_widget_since(a,"obsCode")
        with control_key(g):
            g.d.key(VK_END)
            time.sleep(.17)
        g.d.key(atlas.ENTER)
        appendix="// 路 🛰 e\u0301"
        g.d.text(appendix)
        changed=initial+"\n"+appendix
        g.editor(changed)
        g.no_widget_since(a,"obsCode")
        mark=len(g.events())
        with control_key(g):
            g.d.key(atlas.ENTER)
            rec["editor_commit"]=g.widget_event(mark,"obsCode","commit")
        g.outcome("Черновик изменён")
    a=len(g.events())
    g.command("obsCommit")
    rec["accepted"]=g.count_event(a,"obsCommit","ribbon_action")
    g.outcome(f"Запись принята в этой сессии · {len(changed)} симв.")
    a=len(g.events())
    g.command("obsReadOnly")
    g.count_event(a,"obsReadOnly","ribbon_action")
    g.outcome("Текст защищён от изменений.")
    with owned_keyboard(g):
        g.click(g.editor(changed))
        mark=len(g.events())
        g.d.text("!")
        g.no_widget_since(mark,"obsCode")
        g.editor(changed)
    rec["initial_scalars"]=len(initial)
    rec["accepted_scalars"]=len(changed)
    rec["exact_gesture"]="Unicode, undo/redo, cancel, Ctrl+Enter, owner accept, readonly refusal"
    atlas.paint(g.d,"observatory-editor")


def markdown_case(g,rec):
    rec["navigation"]=g.enter()
    heading=g.seek("obsMarkdown",where=lambda r:r["name"]=="Станция «Север»" and
                   atlas.roles(r) in {"Text","Header","Group"})
    require(not heading["focusable"],"plain heading was exposed as an action")
    ext=lambda:g.seek("obsMarkdown",kinds=SHOWN_LINK,name="Внешняя справка")
    internal=lambda:g.seek("obsMarkdown",kinds=SHOWN_LINK,name="Карточка станции")
    anchor=ext()
    a=len(g.events())
    mouse(g,position(g,anchor),"right")
    time.sleep(.35)
    g.expect_absent(kinds={"Menu","MenuItem"},where=lambda r:r["name"] in
                    {"Open Link","Copy Link","Открыть ссылку","Копировать ссылку"})
    g.no_widget_since(a,"obsMarkdown")
    with owned_keyboard(g):
        a=len(g.events())
        g.click(ext())
        rec["inert_external_request"]=g.widget_event(a,"obsMarkdown","link",APP)
        g.outcome("Переход не выполнен.")
        a=len(g.events())
        g.d.key(VK_APPS)
        time.sleep(.35)
        g.expect_absent(kinds={"Menu","MenuItem"},where=lambda r:r["name"] in
                        {"Open Link","Copy Link","Открыть ссылку","Копировать ссылку"})
        g.no_widget_since(a,"obsMarkdown")
    a=len(g.events())
    g.click(internal())
    rec["internal_link"]=g.widget_event(a,"obsMarkdown","link",APP)
    g.outcome("Северная станция · координаты")
    atlas.paint(g.d,"observatory-markdown")


def graph_case(g,rec):
    rec["navigation"]=g.enter()
    def mount_node(key,name):
        return g.seek("obsGraph",name=name,
                      where=lambda r:(r["id"] or "").endswith("-graph:node:"+key))
    def graph_port(node,key):
        suffix=":port:"+node+":"+key
        return g.seek("obsGraph",where=lambda r:(r["id"] or "").endswith(suffix))
    original=mount_node("sensor","Датчик")
    a=len(g.events())
    g.click(original)
    rec["selection"]=g.widget_event(a,"obsGraph","select",item_id="sensor")
    g.outcome("Выбран узел: Датчик")
    # Start on real body geometry, away from either port.
    b=box_in_client(g.d,mount_node("sensor","Датчик"))
    start=((b[0]+b[2])//2,b[1]+round(12*g.d.scale()))
    a=len(g.events())
    drag(g,start,(start[0]+round(44*g.d.scale()),start[1]+round(20*g.d.scale())))
    rec["move"]=g.widget_event(a,"obsGraph","move",item_id="sensor")
    g.outcome("Узел «Датчик» перемещён")
    moved=box_in_client(g.d,mount_node("sensor","Датчик"))
    require(moved!=b,"owner received movement but the real graph card did not move")
    rec["node_box_before_after"]=[b,moved]
    # Real wire, unlike merely looking at a pre-authored link.
    start=position(g,graph_port("sensor","light"))
    dest=position(g,graph_port("journal","raw"))
    a=len(g.events())
    drag(g,start,dest)
    rec["connect"]=g.widget_event(a,"obsGraph","connect")
    g.outcome("узлов 3, связей 3")
    a=len(g.events())
    start=position(g,graph_port("sensor","light"))
    dest=position(g,graph_port("journal","raw"))
    drag(g,start,dest)
    g.no_widget_since(a,"obsGraph")
    g.outcome("узлов 3, связей 3")
    atlas.paint(g.d,"observatory-graph")


@contextmanager
def observe_media_name(g, tag, *, enabled=True):
    """Observe short-lived real UIA Name transitions without delaying frame capture."""
    if not enabled:
        yield []
        return
    node=g.one("live own Media status before opening",ident="obsMedia",kinds={"StatusBar"},
               where=lambda r:(r["id"] or "").endswith("-status"))
    g.d.check_target()
    dest=g.d.evidence/(tag+".json")
    proc=g.d.win.desktop.spawn(g.client,[str(g.d.hwnd),str(g.d.process.pid),str(dest),
                                       "--watch-media-name",node["id"]],g.d.evidence)
    names=[]
    try:
        ready=dest.with_name(dest.name+".ready")
        ng.await_observed("scoped status watcher ready",
                          lambda:ready.is_file(),3)
        yield names
        error=dest.with_name(dest.name+".error")
        require(proc.wait(4)==0,error.read_text("utf-8") if error.exists() else
                "the scoped Media status watcher failed")
        names.extend(json.loads(dest.read_text(encoding="utf-8")))
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(3)
        proc.close()


def media_case(g,rec):
    rec["navigation"]=g.enter()
    g.within("obsMedia",where=lambda r:atlas.body_id(r,"obsMedia") and
             (r["id"] or "").endswith("-"+'obsMedia'.encode().hex()))
    play=lambda:g.media_control("Play","Play",enabled=True)
    pause=lambda:g.media_control("Pause","Pause",enabled=True)
    stop=lambda:g.media_control("Stop","Stop",enabled=True)
    slider=lambda:g.media_control("seek","Seek video",enabled=True,kinds={"Slider"})
    a=len(g.events())
    initial=g.media_clock("Stopped")
    time.sleep(.48)
    require(initial["position_s"]==0 and g.media_clock("Stopped")==initial,
            "stock video advances before the user's Play")
    require(not [e for e in g.events()[a:] if e.get("id")=="obsMedia" and
                 e.get("action") in ("play","seek")],"source attempted autoplay")
    video=g.one("actual Kit primary media surface",where=lambda r:atlas.body_id(r,"obsMedia") and
                (r["id"] or "").endswith("-viewer:primary-media"))
    fitted=fit_video(box_in_client(g.d,video))
    rec["actual_primary_media_roi"]=fitted
    paint_roi=None
    sightings=rec["native_frame_sightings"]=[]
    play_start=time.monotonic()
    def grab(phase,token,*,forbid=(),different_from=None):
        detail=set()
        def probe():
            nonlocal paint_roi
            f=g.d.visible_frame()
            if f is None:
                return None
            # UIA rounds its physical rectangle separately from GPU paint.
            # The first true frame may align by at most one physical pixel
            # on either axis. Repeat all subsequent tests in that fixed ROI;
            # never search the screen for a color or move the crop later.
            x,y,r,b=fitted
            rects=[paint_roi] if paint_roi else [fitted,*[(x+dx,y+dy,r+dx,b+dy)
                for dx in (-1,0,1) for dy in (-1,0,1) if dx or dy]]
            possible=[]
            failures=[]
            for rect in rects:
                try:
                    obs=picture(f.rgb,f.width,f.height,rect,already_fitted=True)
                except AssertionError as err:
                    failures.append(str(err))
                    continue
                possible.append(obs)
            if not possible:
                why=failures[0]
                description=why.partition(":")[0]
                if description not in detail and len(detail)<3:
                    detail.add(description)
                    key=f"{token}-unclassified-{len(detail)}"
                    f.save(g.d.evidence/(key+".png"))
                    sightings.append({"image":key,"seconds_since_play":round(time.monotonic()-play_start,3),
                                      "classification_failure":why})
                return None
            obs=max(possible,key=lambda p:(p.fixed_reticle_hits,
                    -(abs(p.rect[0]-x)+abs(p.rect[1]-y))))
            if obs.phase in forbid:
                f.save(g.d.evidence/(token+"-forbidden-"+obs.phase+".png"))
                raise AssertionError(f"reopened native video painted forbidden {obs.phase} instead of the saved position")
            if different_from is not None:
                lx,ly,rx,by=obs.rect
                if f.region(lx,ly,rx-lx,by-ly)==different_from:
                    return None  # The identical paused poster is not progress.
            if phase is not None and obs.phase!=phase:
                key=f"{token}-seen-{obs.phase}"
                if not any(z.get("image")==key for z in sightings):
                    sightings.append({"image":key,"seconds_since_play":round(time.monotonic()-play_start,3),
                                      "picture":asdict(obs)})
                    f.save(g.d.evidence/(key+".png"))
                return None
            if paint_roi is None:
                paint_roi=obs.rect
                rec["fixed_painted_roi"]=paint_roi
                rec["uia_rounding_translation_px"]=[paint_roi[0]-x,paint_roi[1]-y]
            return f,obs
        pair=ng.await_observed(f"actual decoded {phase or 'fixture'} frame ({token})",probe,6)
        pair[0].save(g.d.evidence/(token+".png"))
        sightings.append({"image":token,"seconds_since_play":round(time.monotonic()-play_start,3),
                          "picture":asdict(pair[1])})
        return pair

    with observe_media_name(g,"actual-first-opening-name") as first_names:
        a=len(g.events())
        g.click(play())
        play_start=time.monotonic()
        # Read the first real decoder pixels immediately, before the trace dwell.
        first,blue=grab("blue","played-blue")
        rec["play"]=g.widget_event(a,"obsMedia","play")
        middle,amber=grab("amber","played-amber")
    rec["opening_ui_name_samples"]=first_names
    seen_open=lambda names:any(r["name"].startswith("Opening video\u2026 · ") for r in names)
    ordering(blue,amber)
    clock=g.media_clock("Playing")
    require(clock["duration_s"]==5.0 and clock["position_s"]>=1.4,"real decoder did not advance toward known 5 s end")
    rec["playback_readback"]=clock
    rec["first_decoder_play"]=g.widget_event(a,"obsMedia","status",STATUS,status="playing")
    rec["proven_surface"]="actual native composited video frame pixels, not inferred from requested tier"
    a=len(g.events())
    g.click(pause())
    rec["pause"]=g.widget_event(a,"obsMedia","pause")
    still=g.media_clock("Paused")
    fa,held=grab(None,"paused-frame")
    time.sleep(.62)
    again=g.media_clock("Paused")
    fb,held2=grab(None,"paused-after-dwell")
    require(still["position_s"]==again["position_s"] and held==held2,
            "pause let the actual pixels or time continue")
    x,y,r,b=paint_roi
    require(fa.region(x,y,r-x,b-y)==fb.region(x,y,r-x,b-y),
            "paused media changed pixels within the video rectangle")
    rect=box_in_client(g.d,slider())
    a=len(g.events())
    mouse(g,(round(rect[0]+.82*(rect[2]-rect[0])),(rect[1]+rect[3])//2))
    rec["seek"]=g.widget_event(a,"obsMedia","seek")
    _,green=grab("green","seek-green")
    ordering(blue,amber,green)
    seek=g.media_clock("Paused")
    require(3.8<=seek["position_s"]<=4.4,"the real paused seek did not reach the later visible frame")
    rec["painted_video"]=[asdict(x) for x in (blue,amber,green)]
    rec["paused_and_seek_clock"]=[still,seek]
    a=len(g.events())
    g.click(play())
    g.widget_event(a,"obsMedia","play")
    rec["real_end"]=g.media_clock("Ended")
    g.widget_event(a,"obsMedia","status",STATUS,status="ended")
    a=len(g.events())
    g.click(stop())
    rec["stop"]=g.widget_event(a,"obsMedia","stop")
    ng.await_observed("real stop reset requested position",lambda:g.media_clock()["position_s"]==0,4)
    # Withdraw the actual top-level RuneWindow while a genuine amber frame
    # is playing. Re-showing is not a request to resume at zero or anywhere.
    a=len(g.events())
    g.click(play())
    g.widget_event(a,"obsMedia","play")
    _,before_visibility=grab("amber","before-minimize-amber")
    pre_clock=g.media_clock("Playing")
    require(1.6<=pre_clock["position_s"]<=3.1,"not an amber saved-position witness")
    client=g.d.client()
    user=C.WinDLL("user32",use_last_error=True)
    iconic=api(user,"IsIconic",W.BOOL,W.HWND)
    show=api(user,"ShowWindowAsync",W.BOOL,W.HWND,C.c_int)
    g.d.check_target()
    require(not iconic(g.d.hwnd),"owned media HWND was already minimized")
    a=len(g.events())
    check_os(show(g.d.hwnd,6),"minimize only the test-owned Rune window")
    ng.await_observed("real owned HWND becomes IsIconic",lambda:bool(iconic(g.d.hwnd)),3)
    rec["visibility_pause"]=g.widget_event(a,"obsMedia","status",STATUS,status="paused")
    paused_at=len(g.events())
    time.sleep(.60)
    require(bool(iconic(g.d.hwnd)),"window unexpectedly reappeared during hidden hold")
    g.d.check_target()
    check_os(show(g.d.hwnd,9),"restore only the test-owned Rune window")
    ng.await_observed("same owned HWND restored at its original client size",
        lambda:not iconic(g.d.hwnd) and g.d.client()==client,4)
    restored=g.media_clock("Paused")
    time.sleep(.45)
    require(g.media_clock("Paused")==restored,"the restored playhead advanced before explicit Play")
    require(pre_clock["position_s"]-.15<=restored["position_s"]<=3.25 and
            restored["duration_s"]==5.0,"native suspend lost its real amber nonzero position")
    require(not [e for e in g.events()[paused_at:] if e.get("id")=="obsMedia" and
                 (e.get("action")=="play" or e.get("status") in ("playing","ended"))],
            "hide or restore published implicit playback")
    g.media_control("Pause","Pause",enabled=False)
    restored_plane=box_in_client(g.d,g.one("restored actual Kit primary media surface",
        where=lambda v:atlas.body_id(v,"obsMedia") and
        (v["id"] or "").endswith("-viewer:primary-media")))
    require(max(abs(l-r0) for l,r0 in zip(fit_video(restored_plane),fitted))<=1,
            "restored video moved away from the locked frame ROI")
    poster=ng.await_observed("restored window raster before the explicit Play",g.d.visible_frame,3)
    px,py,pr,pb=paint_roi
    poster_region=poster.region(px,py,pr-px,pb-py)
    poster.save(g.d.evidence/"restored-paused-before-resume.png")
    try:
        shown=picture(poster.rgb,poster.width,poster.height,paint_roi,already_fitted=True)
    except AssertionError:
        shown=None # No live decoder or presenter has recreated this poster yet.
    if shown is not None:
        require(shown.phase=="amber","restoring a paused view visibly showed the wrong time")
    with observe_media_name(g,"actual-resume-opening-name",enabled=not seen_open(first_names)) as more_names:
        a=len(g.events())
        g.click(play())
        play_start=time.monotonic()
        _,resumed=grab("amber","resume-first-fresh-amber",forbid={"blue"},different_from=poster_region)
        rec["explicit_resume"]=g.widget_event(a,"obsMedia","play")
        resume_clock=g.media_clock("Playing")
        require(restored["position_s"]-.15<=resume_clock["position_s"]<=restored["position_s"]+1.5,
                "fresh native playback clock did not start near its saved time")
        # Same visible ROI and the real title/clock are retained across this gesture.
        _,resume_green=grab("green","resume-advances-green",forbid={"blue"})
    rec["opening_ui_name_samples"].extend(more_names)
    # No status is synthesized for QA. A transient can be omitted by a live
    # compositor/provider: record that limit explicitly instead of guessing it.
    rec["opening_text_observed"]=seen_open(rec["opening_ui_name_samples"])
    require(all(MEDIA_CLOCK.fullmatch(q["name"]) and
                (not q["name"].startswith("Opening video") or
                 q["name"].startswith("Opening video\u2026 · "))
                for q in rec["opening_ui_name_samples"]),
            "live Media accessibility exposed a damaged clock/Opening status")
    require(resume_green.moving_disc_x>resumed.moving_disc_x+.10 and
            resume_green.exposure_progress>resumed.exposure_progress+.10,
            "an old amber poster did not advance to the next real video pixels")
    rec["resume_end"]=g.media_clock("Ended")
    rec["minimize_resume_proof"]={"pre_minimize":pre_clock,"restored":restored,
        "resumed_clock":resume_clock,"window_restored_without_play":True,
        "before_frame":asdict(before_visibility),"first_changed_frame":asdict(resumed),
        "advanced_frame":asdict(resume_green),"blue_seen_during_bounded_sampling":False}
    rec["hide_and_return_no_play"]=True
    decoder=[e["status"] for e in g.events()
             if e.get("id")=="obsMedia" and e.get("event")==STATUS]
    rec["decoder_status_transitions"]=decoder
    # The stock log mirrors owner callbacks but excludes raw asset fields.
    require(0 < len(decoder) < 20,"unbounded decoder status while only a few transports changed")


def media_cpu_case(g,rec):
    rec["navigation"]=g.enter()
    g.within("obsMedia",where=lambda r:(r["id"] or "").endswith("-"+'obsMedia'.encode().hex()))
    play=lambda:g.media_control("Play","Play",enabled=True)
    require(g.media_clock("Stopped")["position_s"]==0,"authored CPU media did not start idle")
    a=len(g.events())
    g.click(play())
    rec["play_request"]=g.widget_event(a,"obsMedia","play")
    rec["real_error"]=g.widget_event(a,"obsMedia","status",STATUS,status="error")
    rec["owner_feedback"]=g.outcome("Показ видео недоступен на CPU. Запустите Атлас с --auto или --gpu.")
    require(not [e for e in g.events()[a:] if e.get("id")=="obsMedia" and e.get("status")=="playing"],
            "dedicated SoftwareCPU mislabeled itself as video-capable")
    end=g.media_clock()
    require(end["state"].startswith("Playback error:") and end["position_s"]==0
            and end["duration_s"] is None,"SoftwareCPU failure reported fabricated playback state")
    g.media_control("Pause","Pause",enabled=False)
    atlas.paint(g.d,"observatory-media-softwarecpu-diagnostic")
    # Leave the failed decoder and verify that the same real window functions.
    noon=g.seek("obsChart",where=lambda r:(r["id"] or "").endswith("-"+'noon'.encode().hex()))
    a=len(g.events())
    g.click(noon)
    rec["after_error_chart"]=g.widget_event(a,"obsChart","select",item_id="noon")
    g.outcome("Показание: Полдень · 76 лк")
    rec["no_fake_playback_and_other_controls_remain_live"]=True


def legacy_case(g,rec,assets):
    atlas.retail_smoke(g,rec,assets)
    g.sheet("TabFieldLab")
    g.one("earlier Expedition host controls still exist",ident="labLink",kinds=SHOWN_LINK)
    g.enter()
    os_mode=appearance.os_mode() or ng.await_observed("effective System palette",
                                                      lambda:appearance.counts(g.d)[0])
    rec["real_palette_transitions"]=[]
    for mode in ("Light","Dark","System"):
        a=len(g.events())
        actual=atlas.change_theme(g,mode,os_mode,screenshot="observatory-theme-"+mode.lower())
        g.no_widget_since(a)
        rec["real_palette_transitions"].append(actual)


def chart_hover_case(g,rec):
    # This additional diagnostic insists on a strict native hover readout.
    # Posted mouse moves in an inactive desktop do not move the OS pointer.
    chart_case(g,rec,check_hover=True)


SCENARIOS={"chart":chart_case,"editor":editor_case,"markdown":markdown_case,
           "graph":graph_case,"media":media_case,"media-cpu":media_cpu_case,
           "legacy":legacy_case,"chart-hover":chart_hover_case}
DEFAULT_SCOPES=[ident for ident in SCENARIOS if ident!="chart-hover"]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe",type=Path,required=True)
    parser.add_argument("--exe-sha",required=True)
    parser.add_argument("--dll-sha",required=True)
    parser.add_argument("--xml-sha",required=True)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--expect-dpi",type=int)
    parser.add_argument("--media-renderer",choices=["default","auto","gpu"],default="default",
                        help="Positive video uses stock launch policy unless override explicitly selected; "
                             "media-cpu is the separate explicit SoftwareCPU negative.")
    parser.add_argument("--only",choices=list(SCENARIOS),nargs="+",default=DEFAULT_SCOPES)
    args=parser.parse_args()
    require(len(args.only)==len(set(args.only)),"repeated cohort")
    if "media" in args.only and args.media_renderer=="default":
        require(not any(os.environ.get(k) for k in ("RUNE_CPU_FIRST","WGPU_ADAPTER_NAME","RUNE_GPU_BACKEND")),
                "inherited Rune renderer overrides would defeat the no-renderer-option test")
    exe=args.exe.resolve(strict=True)
    dll=exe.with_name("rune_bridge.dll").resolve(strict=True)
    assets=exe.parent/"atlas-samples"
    pins={"exe_sha256":ui.sha(exe),"dll_sha256":ui.sha(dll),
          "xml_sha256":ui.sha(assets/"atlas-ribbon.xml"),
          "video_sha256":ui.sha(assets/"observatory-transit.mp4")}
    require(exe.name.casefold()=="runeguidemo.exe" and list(pins.values())==
            [args.exe_sha.lower(),args.dll_sha.lower(),args.xml_sha.lower(),CLIP_SHA],
            f"wrong pinned retail artifacts: {pins}")
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    helper=ui.build_client(out)
    result={"scope":"Retail Win64, actual Rune HWND/UIA/PrintWindow. Owned input messages, "
                    "not native system IME, speaker measurement or an asserted GPU backend.",
            "pins":pins,"cases":{},"failures":{}}
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop)
        old=win.set_dpi(C.c_void_p(-4))
        try:
            for name in args.only:
                report=result["cases"][name]={}
                g=None
                try:
                    mode=args.media_renderer if name=="media" else "cpu"
                    g=Observatory(win,exe,dll,helper,out/name,
                                  renderer=None if mode=="default" else mode)
                    if mode=="default":
                        report["launch_options"]="--trace only; no renderer option or inherited adapter override"
                    report["module"]=witness(g.d.process.pid,dll)
                    report["requested_renderer"]=mode
                    report["dpi"]=round(g.d.scale()*96)
                    require(not args.expect_dpi or report["dpi"]==args.expect_dpi,
                            f"unexpected real window DPI: {report['dpi']}")
                    g.d.resize(940,640)
                    if name=="legacy":
                        legacy_case(g,report,assets)
                    else:
                        SCENARIOS[name](g,report)
                    g.safe_close()
                    report["complete"]=True
                    print(f"PASS retail Wave5 {name}",flush=True)
                except (AssertionError,OSError,RuntimeError,subprocess.SubprocessError,ValueError) as err:
                    report["complete"]=False
                    result["failures"][name]=f"{type(err).__name__}: {err}"
                    print(f"FAIL retail Wave5 {name}: {err}",flush=True)
                    if g and g.d.process.poll() is None:
                        try:
                            g.d.save_frame("failure")
                        except (AssertionError,OSError):
                            pass
                finally:
                    if g:
                        g.close()
                    (out/"receipt.json").write_text(json.dumps(result,ensure_ascii=False,indent=2),
                                                      encoding="utf-8")
        finally:
            if old:
                win.set_dpi(old)
    return int(bool(result["failures"]))


if __name__=="__main__":
    raise SystemExit(main())
