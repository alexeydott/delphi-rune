"""Independent Wave4 test of the actual packaged Field Atlas on Win64.

Read-only UIA, owned private Rune HWND and targeted Windows inputs. Stock
native behaviour, runtime timing, and test-only Delphi FPC all stay distinct.
"""
from __future__ import annotations

import argparse
import ctypes as C
import json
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
from gui_ribbon_surfaces_wave3_win64 import owned_keyboard
from isolated_win32 import TestDesktop
from visual_probe import require

OK = "control_change"
MODAL = {"Window","Pane"}
ITEMS = {"MenuItem","RadioButton","ListItem","DataItem"}
class Lab(atlas.Atlas):
    def enter(self):
        self.tab("features")
        self.act("featureSheet")
        item=self.one("real Ribbon worksheet choice",kinds=ITEMS,
                      name=self.labels["TabFieldLab"],enabled=True)
        at=len(self.events())
        self.click(item)
        e=self.count_event(at,"featureSheet","ribbon_action",item_id="TabFieldLab")
        self.one("active real expedition worksheet",kinds=atlas.TABS,
                 name=self.labels["TabFieldLab"],where=lambda r:r["id"]=="t-TabFieldLab"
                 and r["selected"] is True)
        self.outcome("0/4")
        return e

    def outcome(self, part):
        def match(row):
            if part not in (row["name"] or row["value"] or ""):
                return False
            scope=self.choose(self.last,ident="labOutcome",kinds={"Group"})
            parents={atlas.rowid(r):r for r in self.last}
            return atlas.body_id(row,"labOutcome") or any(atlas.descendant(row,u,parents) for u in scope)
        row=self.one(f"actual Delphi status {part!r}",where=match)
        return row["name"] or row["value"]

    def lab_action(self, ident):
        name=self.labels[ident]
        if not self.choose(self.rows(),kinds=atlas.ACTIONS,name=name,enabled=True):
            group=self.one("collapsed Expedition tools",kinds={"Button","MenuItem"},
                           name=self.labels["fieldActions"],enabled=True)
            self.click(group)
        self.act(ident)

    def viewport(self):
        return self.one("live expedition scroll viewport",ident="labScroll",
                        where=lambda r:r["scroll_y"] is not None and r["scroll_y"]>=0)

    def seek(self, ident, *, kinds=None, name=None, where=lambda r:True):
        """Scroll actual worksheet toward the off-screen authored UIA bounds."""
        root_key=re.compile(rf"node-\d+-{ident.encode().hex()}$",re.I)
        detail=None
        for _ in range(10):
            view=self.viewport()
            frame=box_in_client(self.d,view)
            rows=self.last

            def in_view(r):
                b=box_in_client(self.d,r)
                p=((b[0]+b[2])/2,(b[1]+b[3])/2)
                w,h=self.d.client()
                return (0<=p[0]<w and 0<=p[1]<h and frame[0]<=p[0]<frame[2]
                        and frame[1]<=p[1]<frame[3] and where(r))
            candidates=self.choose(rows,ident=ident,kinds=kinds,name=name,where=in_view)
            if len(candidates)==1:
                return candidates[0]
            raw=[r for r in rows if r["box"] and
                 ((r["id"] or "")==ident or root_key.fullmatch(r["id"] or ""))]
            if len(raw)!=1:
                # Not published as a wrapper; use exact live child key and
                # name/role if available, never an arbitrarily nearby row.
                raw=[r for r in rows if r["box"] and atlas.body_id(r,ident)
                     and (name is None or r["name"]==name)
                     and (kinds is None or atlas.roles(r) in kinds)]
            if len(raw)!=1:
                detail=f"{len(raw)} uniquely scoped raw candidates"
                break
            b=box_in_client(self.d,raw[0])
            cx,cy=(b[0]+b[2])/2,(b[1]+b[3])/2
            left,top,right,bottom=frame
            detail=f"ariaY={view['scroll_y']:.2f} raw={b} viewport={frame} role={raw[0]['role']}"
            if not left<=cx<right:
                break
            if top<=cy<bottom and (cy-top)>round(12*self.d.scale()) and (bottom-cy)>round(12*self.d.scale()):
                # Geometry is already in scope; let the separate UIA frame
                # catch up, do not scroll an on-screen target out of sight.
                time.sleep(.20)
                continue
            direction=1 if cy<top+round(12*self.d.scale()) else -1
            distance=abs(cy-(top+bottom)/2)/self.d.scale()
            steps=min(3,max(1,int(distance/80)))
            x,y=(left+(right-left)*.94)/self.d.scale(),(top+(bottom-top)*.5)/self.d.scale()
            prior=view["scroll_y"]
            ui.wheel(self.d,x,y,direction*steps)
            try:
                ng.await_observed("live scroll geometry after one wheel input",
                                  lambda:self.viewport().get("scroll_y")!=prior,1.8)
            except AssertionError:
                detail+=f" (one wheel pulse at this position did not move viewport)"
                break
        raise AssertionError(f"no unique live {ident!r} in the expedition viewport: "
                             f"'{name}' / {kinds} / {detail}")

    def one_change(self, ident, action, fn, *, kind=OK, **facts):
        at=len(self.events())
        fn()
        event=self.count_event(at,ident,kind,action=action,source="widget",**facts)
        require(type(event.get("generation")) is int and event["generation"]>0
                and type(event.get("revision")) is int and event["revision"]>0,
                f"event missing authentic typed identity: {event}")
        return event

    def no_widget_since(self, at, ident=None):
        time.sleep(.22)
        events=[e for e in self.events()[at:] if e.get("source")=="widget"
                and (ident is None or e.get("id")==ident)]
        require(not events,f"uncommitted/disabled/owner-only operation emitted gestures: {events!r}")

    def region(self, row):
        box=box_in_client(self.d,row)
        x,y,r,b=box
        w,h=self.d.client()
        require(0<=x<r<=w and 0<=y<b<=h,f"actual UIA widget crop is not fully visible: {row}")
        frame=ng.await_observed("real colored Atlas canvas",self.d.visible_frame)
        return frame.region(x,y,r-x,b-y),box

    def disabled_hit(self, row):
        require(row["enabled"] is False,f"disabled test target unexpectedly enabled: {row}")
        x,y,r,b=box_in_client(self.d,row)
        w,h=self.d.client()
        cx,cy=(x+r)/2,(y+b)/2
        require(0<=cx<w and 0<=cy<h,"disabled control not within owned client")
        self.d.click(cx/self.d.scale(),cy/self.d.scale())


def authored_bounds(name):
    """Verifiable Layout bounds for a purposely a11y-hidden decoration."""
    fmx=Path(__file__).resolve().parents[2]/"delphi/demo/RuneFieldLab.fmx"
    source=fmx.read_text(encoding="utf-8-sig")
    match=re.search(rf"(?m)^ *object {re.escape(name)}: [^\n]+\n((?: +[^\n]*\n)*?)^ *end\s*$",
                    source)
    require(match is not None,f"missing authored worksheet geometry for {name}")
    chunk=match[1]
    result=[]
    for field in ("Position.X","Position.Y","Size.Width","Size.Height"):
        value=re.search(rf"(?m)^ +{re.escape(field)} = (\d+(?:\.\d+)?)\s*$",chunk)
        require(value is not None,f"no authored geometry {name}.{field}")
        result.append(float(value[1]))
    return result


def real_skeleton(g, loader):
    # The Kit marks Skeleton as decorative/a11y-hidden. Measure its three
    # actual painted bars relative to the live Loader role and authored FMX
    # bounds, not a surrogate control or hard-coded screen coordinates.
    lx,ly,lw,lh=authored_bounds("labLoader")
    sx,sy,sw,sh=authored_bounds("labSkeleton")
    x,y,r,b=box_in_client(g.d,loader)
    s=g.d.scale()
    left=round((x+r-lw*s)/2+(sx-lx)*s)
    top=round((y+b-lh*s)/2+(sy-ly)*s)
    width,height=round(sw*s),round(sh*s)
    surf=ng.await_observed("real loading previews",g.d.visible_frame)
    check_left=left-round(6*s)
    require(0<=check_left<left<left+width<=surf.width and
            0<=top<top+height<=surf.height,"decorative skeleton ROI not in viewport")
    active=[]
    for yy in range(top,top+height):
        ref=surf.region(check_left,yy,1,1)
        line=surf.region(left+round(width*.22),yy,round(width*.53),1)
        diff=sum(sum(abs(a-b) for a,b in zip(line[i:i+3],ref))>12
                 for i in range(0,len(line),3))
        active.append(diff>=len(line)//6)
    edges=[i for i in range(len(active)+1)
           if (active[i] if i<len(active) else False)!=(active[i-1] if i else False)]
    bars=[b-a for a,b in zip(edges[::2],edges[1::2],strict=True) if b-a>round(s*3)]
    require(len(bars)==3 and min(bars)>=round(s*9),
            f"actual worksheet skeleton lacks three painted bars: {edges}")
    g.expect_absent(ident="labSkeleton",where=lambda row:row["focusable"] or
                    atlas.roles(row) in {"ProgressBar","Button","Edit"})
    return {"bars_physical_px":bars,"rect":[left,top,left+width,top+height],
            "kind":"decorative, not an interactive or fake progress node"}


def real_state(g,rec):
    rec["navigation"]=g.enter()
    # Actual content, not a row with a generic placeholder.
    link=g.seek("labLink",kinds={"Hyperlink"},name="Памятка группы")
    rec["link"]=g.one_change("labLink","activate",lambda:g.click(link),kind="control_action")
    g.outcome("Памятка")
    # Keys with equal path scopes are read from the actual raw tree, not
    # a lookup on localized words guessed from a screenshot.
    for ident,kinds in (("labBadge",{"Group","Text","StatusBar"}),
                        ("labDivider",{"Separator","Group"}),("labCard",{"Group","Pane"})):
        obj=g.seek(ident,kinds=kinds,where=lambda r:atlas.body_id(r,ident))
        require(not obj["focusable"],f"static widget unexpectedly got a focus stop: {ident}")
        rec[ident]={"role":obj["role"],"rect":box_in_client(g.d,obj)}
    gear=g.seek("labAccordion",kinds=atlas.ACTIONS,name="Снаряжение")
    rec["gear"]=g.one_change("labAccordion","toggle",lambda:g.click(gear),item_id="gear")
    button=g.seek("labCheckPack",kinds=atlas.ACTIONS,name="Проверить комплект")
    g.expect_absent(kinds=atlas.ACTIONS,name="Проверить карту")
    g.click(button)
    g.outcome("Комплект проверен")
    bike=g.seek("labSegment",kinds={"RadioButton","TabItem","Button"},name="Велосипед")
    rec["segment"]=g.one_change("labSegment","select",lambda:g.click(bike),item_id="bike")
    g.outcome("велосипед")
    old=g.seek("labSegment",kinds={"RadioButton","TabItem","Button"},name="Архив")
    before=len(g.events())
    g.disabled_hit(old)
    g.no_widget_since(before,"labSegment")
    g.outcome("велосипед")
    ring=g.seek("labCircle",kinds={"ProgressBar"})
    require(ring["range_value"]==0 and not ring["focusable"],
            "determinate ring does not expose a passive zero RangeValue")
    crop,box=g.region(ring)
    at=len(g.events())
    g.lab_action("labStep")
    rec["advance"]=g.count_event(at,"labStep","ribbon_action")
    g.outcome("1/4")
    g.no_widget_since(at)
    updated=g.seek("labCircle",kinds={"ProgressBar"})
    require(updated["range_value"]==.25,
            "visible 1/4 progress did not update the determinate RangeValue")
    new,new_box=g.region(updated)
    require(box==new_box and len(crop)==len(new),"circular progress readback geometry drifted")
    pixels=sum(crop[i:i+3]!=new[i:i+3] for i in range(0,len(crop),3))
    require(pixels>12,"circular progress never visibly filled after owner action")
    rec["circle_delta_pixels"]=pixels
    # Spinner/Loader share a base role but have different authored IDs and
    # their own visible rectangles. Skeleton is intentionally passive.
    for ident,label in (("labSpinner","Сбор группы"),("labLoader","Сверка записей")):
        row=g.seek(ident,kinds={"ProgressBar"},name=label)
        require(not row["focusable"] and row["range_value"] is None,
                f"passive loading visual became interactive or numeric: {ident}")
        rec[ident]={"role":row["role"],"rect":box_in_client(g.d,row)}
    rec["labSkeleton"]=real_skeleton(g,row)
    marks=len(g.events())
    g.lab_action("labLock")
    g.outcome("Только чтение")
    g.no_widget_since(marks)
    require(g.seek("labRange",kinds=atlas.ACTIONS)["enabled"] is False,
            "read-only worksheet still allows date interaction")
    g.lab_action("labLock")
    g.outcome("Ввод разрешён")
    require(g.seek("labRange",kinds=atlas.ACTIONS)["enabled"] is True,
            "unlock did not restore child availability")
    atlas.paint(g.d,"lab-state-144-dpi")



def day(g,d):
    suffix="-temporal-day-"+d
    return g.one(f"native specific calendar cell {d}",kinds={"Button","DataItem","ListItem","CheckBox"},
                 where=lambda r:r["id"].endswith(suffix),enabled=True)


def temporal(g,rec):
    rec["navigation"]=g.enter()
    current=g.seek("labRange",kinds=atlas.ACTIONS,name="2028-02-28 \u2013 2028-03-01")
    g.click(current)
    mark=len(g.events())
    g.click(day(g,"2028-02-29"))
    g.no_widget_since(mark,"labRange")
    g.key(atlas.ESC)
    day(g,"2028-02-28")
    g.no_widget_since(mark,"labRange")
    g.key(atlas.ESC)
    g.one("compact range closed only after clearing anchor",ident="labRange",kinds=atlas.ACTIONS,
          where=lambda r:r["expand"]!="Expanded" and not any(
              atlas.shown(x) and x["id"].endswith("-temporal-day-2028-02-28") for x in g.last))

    g.click(g.seek("labRange",kinds=atlas.ACTIONS,name="2028-02-28 \u2013 2028-03-01"))
    mark=len(g.events())
    g.click(day(g,"2028-02-29"))
    g.no_widget_since(mark,"labRange")
    rec["reversed_pick"]=g.one_change("labRange","commit",lambda:g.click(day(g,"2028-02-28")))
    g.outcome("Даты: 2028-02-28 / 2028-02-29")
    g.click(g.seek("labRange",kinds=atlas.ACTIONS,name="2028-02-28 \u2013 2028-02-29"))
    clear=g.one("explicit accessible clear-range action",kinds={"Button"},
                where=lambda r:r["id"].endswith("-temporal-clear") and bool(r["name"]),
                enabled=True)
    rec["clear_range"]=g.one_change("labRange","commit",lambda:g.click(clear))
    g.outcome("Даты: не задано / не задано")
    for ident, owner in (("labTime","Выход: 09:30:00"),
                         ("labDateTime","Связь: 2028-02-29T15:30:00")):
        def hours():
            return g.seek(ident,kinds={"Edit","Spinner","ComboBox","Slider","Button"},
                          where=lambda r:(r["id"] or "").endswith("-temporal-hour"))
        target=hours()
        a=len(g.events())
        with owned_keyboard(g):
            g.click(target)
            g.d.key(ng.VK_UP)
            g.no_widget_since(a,ident)
            g.d.key(atlas.ESC)
        g.no_widget_since(a,ident)
        with owned_keyboard(g):
            g.click(hours())
            g.d.key(ng.VK_UP)
            g.no_widget_since(a,ident)
            rec[ident]=g.one_change(ident,"commit",lambda:g.d.key(atlas.ENTER))
        g.outcome(owner)


def modal_shape(g,title,side):
    require(side in {"right","bottom"},f"unknown modal contract {side!r}")
    def settled(item):
        x,y,r,b=box_in_client(g.d,item)
        w,h=g.d.client()
        if not (0<=x<r<=w+2 and 0<=y<b<=h+2):
            return False  # genuine opening can animate in from outside bounds
        return ((x>w*.2 and r>=w*.94 and b-y>h*.75) if side=="right"
                else (y>=h*.18 and b>=h*.94 and r-x>w*.8))
    item=g.one(f"settled actual {side} modal {title!r}",kinds=MODAL,name=title,where=settled)
    return item, list(box_in_client(g.d,item))


def hover_focus(g,rec):
    rec["navigation"]=g.enter()
    # Actual keyboard entry: begin at an editor above the preview and do
    # not place the pointer on its trigger. X11 separately times a real
    # held/moving pointer; this is only native focus/dismiss/rearm.
    editor=g.seek("labDateTime",kinds={"Edit","Spinner","ComboBox","Slider","Button"},
                  where=lambda r:(r["id"] or "").endswith("-temporal-second"))
    def card():
        return any(atlas.shown(r) and r["name"]=="Что брать" for r in g.rows())
    def focus_from_editor():
        g.click(editor)
        at=len(g.events())
        for _ in range(5):
            g.d.key(ng.VK_TAB)
            time.sleep(.19)
            if card():
                return g.count_event(at,"labHover",OK,source="widget",action="open")
        raise AssertionError("keyboard could not reach and show actual HoverCard")

    with owned_keyboard(g):
        rec["hover_focus"]=focus_from_editor()
        rec["open_status"]=g.outcome("Сведения: открыто")
        atlas.paint(g.d,"hover-open")
        rec["hover_escape"]=g.one_change("labHover","close",lambda:g.d.key(atlas.ESC))
        ng.await_observed("Escape removed the real HoverCard",lambda:not card(),4)
        rec["closed_status"]=g.outcome("Сведения: закрыто")
        atlas.paint(g.d,"hover-closed")
        after=len(g.events())
        time.sleep(.50)
        require(not card(),"dismissed card reappeared with stable focus")
        g.no_widget_since(after,"labHover")
        # A fresh user focus transfer must re-arm, not blanket-disable, the card.
        rec["hover_fresh_focus"]=focus_from_editor()
        g.outcome("Сведения: открыто")
        rec["hover_fresh_escape"]=g.one_change("labHover","close",lambda:g.d.key(atlas.ESC))
        ng.await_observed("Escape removed genuinely reopened HoverCard",lambda:not card(),4)
        g.outcome("Сведения: закрыто")


def overlay(g,rec,*,smoke=False):
    rec["navigation"]=g.enter()
    drawer=lambda:g.seek("labDrawer",kinds=atlas.ACTIONS,name="Дежурство")
    rt="Дежурный группы"
    saved=drawer()
    # Store a real background tab hit point, not UIA Invoke. The scrim
    # should consume the interaction even when its policy dismisses.
    bg=g.one("ordinary tab behind drawer",kinds=atlas.TABS,name=g.labels["controls"])
    left,top,right,bottom=box_in_client(g.d,bg)
    xy=((left+right)/(2*g.d.scale()),(top+bottom)/(2*g.d.scale()))
    with owned_keyboard(g):
        rec["drawer_open"]=g.one_change("labDrawer","open",lambda:g.click(saved))
        _,rec["drawer_rect"]=modal_shape(g,rt,"right")
        at=len(g.events())
        rec["scrim_close"]=g.one_change("labDrawer","close",lambda:g.d.click(*xy))
        require(not [e for e in g.events()[at:] if e.get("event")=="ribbon_select_tab"],
                "drawer scrim passed the same input through to a background tab")
        g.one("Features still active",kinds=atlas.TABS,name=g.labels["features"],
              where=lambda r:r["selected"] is True)
        g.one_change("labDrawer","open",lambda:g.click(drawer()))
        rec["drawer_escape"]=g.one_change("labDrawer","close",lambda:g.d.key(atlas.ESC))
        g.one("drawer visibly dismissed on Escape",kinds=atlas.ACTIONS,name="Дежурство",
              where=lambda _:not g.choose(g.last,kinds=MODAL,name=rt))
        rec["drawer_focus_return"]=g.one_change("labDrawer","open",lambda:g.d.key(atlas.ENTER))
        surface,_=modal_shape(g,rt,"right")
        appoint=g.one("authored real Drawer child",ident="labDrawerApply",kinds=atlas.ACTIONS,
                      name="Назначить дозор",parent=surface,enabled=True)
        a=len(g.events())
        g.click(appoint)
        g.outcome("Дежурный назначен")
        g.no_widget_since(a,"labDrawer")

    if smoke:
        return
    # The payload is a real authored owner state, not a copy of the label.
    g.click(g.seek("labCheckMap",kinds=atlas.ACTIONS,name="Проверить карту"))
    g.outcome("Карта проверена")
    g.one_change("labAccordion","toggle",
        lambda:g.click(g.seek("labAccordion",kinds=atlas.ACTIONS,name="Снаряжение")),
        item_id="gear")
    g.click(g.seek("labCheckPack",kinds=atlas.ACTIONS,name="Проверить комплект"))
    g.outcome("Комплект проверен")
    g.d.resize(520,540)
    require(g.d.logical_size()==(520,540),"expected physical Sheet test at 520 × 540 DIP")
    sheet=lambda:g.seek("labSheet",kinds=atlas.ACTIONS,name="План выезда")
    rec["sheet_open"]=g.one_change("labSheet","open",lambda:g.click(sheet()))
    s,rec["sheet_rect_520"]=modal_shape(g,"Подтверждение плана","bottom")
    accept=g.one("authored real bottom Sheet child",ident="labSheetConfirm",
                 kinds=atlas.ACTIONS,name="Принять план",parent=s,enabled=True)
    atlas.paint(g.d,"lab-bottom-sheet-520")
    a=len(g.events())
    g.click(accept)
    g.outcome("План принят")
    g.no_widget_since(a,"labSheet")


def compatibility(g,rec,assets):
    atlas.retail_smoke(g,rec,assets)
    g.tab("features")
    g.act("featureSheet")
    g.click(g.one("legacy Inputs sheet",kinds=ITEMS,name=g.labels["TabInputs"]))
    g.body("inpMemo",kinds={"Edit","Document"})
    g.tab("layout")
    g.one("original authored Layout Accent control",kinds=atlas.ACTIONS,
          name=g.labels["btnLayoutAccent"],enabled=True)
    g.one("original laid out content",kinds={"Group"},
          where=lambda r:atlas.body_id(r,"LayoutWell"))
    g.tab("atlas")
    rec["old_picture_available"]=g.one("original Picture context",kinds=atlas.TABS,
                                       name=g.labels["picture"])["name"]
    rec["lab_navigation"]=g.enter()
    requested=appearance.os_mode() or ng.await_observed("effective System palette",
                                                        lambda:appearance.counts(g.d)[0])
    rec["lab_themes"]=[]
    for mode in ("Light","Dark","System"):
        a=len(g.events())
        result=atlas.change_theme(g,mode,requested,screenshot="lab-theme-"+mode.lower())
        g.outcome("0/4")
        g.no_widget_since(a)
        rec["lab_themes"].append(result)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--exe",type=Path,required=True)
    parser.add_argument("--exe-sha",required=True)
    parser.add_argument("--dll-sha",required=True)
    parser.add_argument("--xml-sha",required=True)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--expect-dpi",type=int)
    parser.add_argument("--only",choices=["controls","civil","hover","modal","modal-smoke","legacy"],nargs="+",
                        default=["controls","civil","hover","modal","legacy"])
    args=parser.parse_args()
    require(len(args.only)==len(set(args.only)),"repeated cohort")
    exe=args.exe.resolve(strict=True)
    dll=exe.with_name("rune_bridge.dll").resolve(strict=True)
    assets=exe.parent/"atlas-samples"
    pins={"exe_sha256":ui.sha(exe),"dll_sha256":ui.sha(dll),
          "xml_sha256":ui.sha(assets/"atlas-ribbon.xml")}
    require(exe.name.casefold()=="runeguidemo.exe" and
            pins["exe_sha256"]==args.exe_sha.lower() and pins["dll_sha256"]==args.dll_sha.lower()
            and pins["xml_sha256"]==args.xml_sha.lower(),
            f"wrong pinned retail artifacts: {pins}")
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    helper=ui.build_client(out)
    result={"scope":"Retail Win64, actual Rune HWND/UIA/PrintWindow. No claim of OS IME, "
                    "physical stationary hover, or engine wake rates from screenshots.",
            "pins":pins,"cases":{},"failures":{}}
    with TestDesktop() as desktop:
        win=ng.WindowSystem(desktop)
        old=win.set_dpi(C.c_void_p(-4))
        try:
            for name in args.only:
                report=result["cases"][name]={}
                g=None
                try:
                    g=Lab(win,exe,dll,helper,out/name)
                    report["module"]=witness(g.d.process.pid,dll)
                    report["dpi"]=round(g.d.scale()*96)
                    require(not args.expect_dpi or report["dpi"]==args.expect_dpi,
                            f"unexpected monitor/DPI: {report['dpi']}")
                    g.d.resize(940,640)
                    if name=="controls": real_state(g,report)
                    elif name=="civil": temporal(g,report)
                    elif name=="hover": hover_focus(g,report)
                    elif name=="modal": overlay(g,report)
                    elif name=="modal-smoke": overlay(g,report,smoke=True)
                    elif name=="legacy": compatibility(g,report,assets)
                    g.safe_close()
                    report["complete"]=True
                    print(f"PASS retail Wave4 {name}",flush=True)
                except (AssertionError,OSError,RuntimeError,subprocess.SubprocessError,ValueError) as err:
                    report["complete"]=False
                    result["failures"][name]=f"{type(err).__name__}: {err}"
                    print(f"FAIL retail Wave4 {name}: {err}",flush=True)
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
