"""Wave 3 actual isolated Win64 HWND/UIA/Delphi callback acceptance, no owner API injection."""
from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
from contextlib import contextmanager
import json
import os
from pathlib import Path
import time

import native_gui_probe as ng
import theme_native_win64 as snapshots
from atlas_content_theme_win64 import box_in_client
from gui_ribbon_controls_win64 import events, gallery_appearance, verify_owned_module_after_launch
from gui_ribbon_editors_wave2_win64 import GUI,TITLE,TTF_SHA,digest,native_ime_inventory
from isolated_win32 import TestDesktop,api,check_os
from verify_mfc_ribbon_pascal import require
from verify_ribbon_surfaces_wave3 import XML


BUTTON=("Button",)
GRID=("DataGrid","Table")
GRID_CELL=("DataItem",)
LIST=("List",)
ITEM=("ListItem",)
DIALOG=("Window","Pane")
TAB=("TabItem",)
VK_RETURN,VK_ESCAPE,VK_END,VK_DOWN=13,27,35,40
STUDIO_SHA="47bd084871b84ade1c3a8d5e2d6866ca0d427cc92980338b0430845f89e56e32"
CASES=("color","gallery","undo","undo-input-sources","qat","file","context","licensed-missing","studio","studio-other-keyboard")


def native_xml():
    # The extra buttons are inert outside the trace-only context fixture
    # handler in the Delphi owner; no artificial user callbacks are emitted.
    result=XML
    replacements=(
        (b'<item id="quick_remote" ref="remote" pinned="false"/>',
         b'<item id="quick_remote" ref="remote" pinned="false"/>'
         b'<item id="quick_disabled" ref="inactive" pinned="true"/>'
         b'<item id="quick_hidden" ref="never_shown" pinned="true"/>'),
        (b'<button id="save" label="Save snapshot" onAction="SaveSnapshot"/>',
         b'<button id="save" label="Save snapshot" onAction="SaveSnapshot"/>'
         b'<button id="inactive" label="Disabled shared source" enabled="false" onAction="Inactive"/>'
         b'<button id="never_shown" label="Hidden shared source" visible="false" onAction="NeverShown"/>'
         b'<button id="ctx_show" label="Show photo context" onAction="ToggleContext"/>'),
        (b'<button id="crop" label="Crop test image" onAction="Crop"/>',
         b'<button id="crop" label="Crop test image" onAction="Crop"/>'
         b'<button id="ctx_hide" label="Hide photo context" onAction="ToggleContext"/>'),
    )
    for old,new in replacements:
        require(result.count(old)==1,"native fixture no longer agrees with shared authored XML")
        result=result.replace(old,new)
    return result


def undo_input_xml():
    result=native_xml()
    old=(b'     <item id="undo_a" label="Newest"/>\n'
         b'     <item id="undo_b" label="Second"/>\n'
         b'     <item id="undo_cutoff" label="Unavailable boundary" enabled="false"/>\n'
         b'     <item id="undo_c" label="Must not cross boundary"/>')
    new=b"\n".join(f'     <item id="source_row_{i:02}" label="Source row {i:02}"/>'.encode()
                    for i in range(40))
    new+=(b'\n     <item id="source_cutoff" label="Protected Undo boundary" enabled="false"/>'
          b'\n     <item id="source_later" label="Do not cross this boundary"/>')
    require(result.count(old)==1,"virtual Undo fixture no longer agrees with original authored XML")
    return result.replace(old,new,1)


def roles(r):
    return r["role"].rsplit(".",1)[-1]


def has_role(row,kinds):
    # Win UIA maps both GridCell and Row to DataItem, sometimes repeating the
    # only cell's accessible name on the Row. A real selectable cell provides
    # SelectionItem.IsSelected, even when it is currently disabled.
    return roles(row) in kinds and (kinds!=GRID_CELL or row["selected"] is not None)


def shown(g,kinds,name):
    return [r for r in g.rows() if has_role(r,kinds) and r["name"]==name and r["box"] and not r["offscreen"]]


def inside(row,parent):
    x,y,w,h=row["box"]
    a,b,p,q=parent["box"]
    return a<=x+w*.5<a+p and b<=y+h*.5<b+q


def scoped(g,kinds,name,parentk,parentname,count=1):
    def matching():
        rows=[r for r in g.rows() if r["box"] and not r["offscreen"]]
        matching=[r for r in rows if roles(r) in parentk and r["name"]==parentname]
        require(len(matching)<=1, f"ambiguous native surface {parentname!r}")
        if not matching:
            return None
        found=[r for r in rows if has_role(r,kinds) and r["name"]==name and inside(r,matching[0])]
        require(len(found)<=count,f"too many native {name} rows: {found!r}")
        return sorted(found,key=lambda r:(round(r["box"][1]),r["box"][0])) if len(found)==count else None
    result=ng.await_observed(f"{parentname} has {count} typed {name} cells",matching,5)
    return result[0] if count==1 else result


def single_event(g,at,ident,event,**expected):
    def exact():
        hits=[r for r in events(g.path,at,ident,event) if all(r.get(k)==v for k,v in expected.items())]
        return hits[0] if hits else None
    e=ng.await_observed(f"actual {event} {ident} {expected}",exact,6)
    require(e.get("snapshot_revision")==e.get("revision") if event not in {"context_toggle","studio_ink","studio_undo","studio_context"} else True,
            f"{ident} callback preceded owner-visible publication: {e!r}")
    time.sleep(.15)
    matching=[r for r in events(g.path,at,ident,event) if all(r.get(k)==v for k,v in expected.items())]
    require(len(matching)==1,f"duplicate {event} {ident}: {matching!r}")
    if event in ("ribbon_change","ribbon_action","ribbon_navigation"):
        semantic=[r for r in events(g.path,at) if r["event"] in ("ribbon_change","ribbon_action","ribbon_navigation")]
        require(semantic==[e], f"one action unexpectedly published another mutation: {semantic!r}")
    return e


@contextmanager
def owned_keyboard(g):
    """Focus only the original owned top-level HWND on the inactive test desktop."""
    d=g.d
    d.check_target()
    user=C.WinDLL("user32",use_last_error=True)
    attach=api(user,"AttachThreadInput",W.BOOL,W.DWORD,W.DWORD,W.BOOL)
    focus=api(user,"SetFocus",W.HWND,W.HWND)
    activate=api(user,"SetActiveWindow",W.HWND,W.HWND)
    focused=api(user,"GetFocus",W.HWND)
    pid=W.DWORD()
    target=d.win.pid(d.hwnd,C.byref(pid))
    thread=d.win.desktop.get_thread()
    require(bool(target) and pid.value==d.process.pid and target!=thread,"keyboard target is not the owned gallery")
    check_os(attach(thread,target,True),"Attach only the owned gallery input queue")
    try:
        activate(d.hwnd)
        focus(d.hwnd)
        require(focused()==d.hwnd,"private test window did not receive keyboard focus")
        yield
    finally:
        check_os(attach(thread,target,False),"Detach only the owned gallery input queue")


def hover(g,row):
    g.d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(*g.d.physical(*g.xy(row))))


def tile_ink(g,row,color):
    x,y,r,b=box_in_client(g.d,row)
    frame=g.d.visible_frame()
    if frame is None or not (0<=x<r<=frame.width and 0<=y<b<=frame.height):
        return 0
    data=frame.region(x,y,r-x,b-y)
    val=bytes(color)
    return sum(data[i:i+3]==val for i in range(0,len(data),3))


def hidden(g,kinds,name):
    ng.await_observed(f"actual {name} no longer visible",lambda: not shown(g,kinds,name),5)


def pointer_preview(g,row,ident,**expected):
    # WM_MOUSEMOVE exercises the owned Win32 hover handler. The real cursor is
    # not moved onto this inactive desktop, so Rune may cancel before a later
    # key. Only the separate keyboard arm may claim an active draft at Escape.
    at=g.mark()
    hover(g,row)
    preview=single_event(g,at,ident,"ribbon_preview",phase="preview",**expected)
    leave=g.mark()
    if not any(r["phase"]=="cancel" for r in events(g.path,at,ident,"ribbon_preview")):
        w,h=g.d.logical_size()
        g.d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(*g.d.physical(w-22,h-45)))
    cancelled=single_event(g,at,ident,"ribbon_preview",phase="cancel",revision=preview["revision"])
    require([r["phase"] for r in events(g.path,at,ident,"ribbon_preview")]==["preview","cancel"],
            "one posted in/out cycle did not publish exactly one preview and one terminal cancel")
    g.quiet(at)
    return dict(preview=preview,cancel=cancelled,cancel_seen_before_explicit_leave=leave>at+1)


def active_preview_then_escape(g,ident,kind,name,**expected):
    at=g.mark()
    g.d.key(VK_DOWN)
    preview=single_event(g,at,ident,"ribbon_preview",phase="preview",**expected)
    time.sleep(.4)  # an intentionally held draft, not a simultaneous close
    require(events(g.path,at,ident,"ribbon_preview")==[preview],
            "keyboard draft did not stay alive until Escape")
    close=g.mark()
    g.d.key(VK_ESCAPE)
    cancel=single_event(g,close,ident,"ribbon_preview",phase="cancel",revision=preview["revision"])
    g.quiet(close)
    hidden(g,kind,name)
    require(events(g.path,at,ident,"ribbon_preview")==[preview,cancel]
            and g.d.process.poll() is None,"Cancel must be unique before cleanup")
    return [preview,cancel]


def colors(g,rec):
    at=g.mark()
    g.click(g.control(BUTTON,"Apply current: Accent paint"))
    applied=single_event(g,at,"paint","ribbon_action",phase="commit",action="apply_current",
                         color="#112233",snapshot_color="#112233",automatic=False)
    require(not shown(g,GRID,"Accent paint"),"primary opened a chooser instead of applying current paint")
    rec["primary"]=applied

    at=g.mark()
    g.click(g.control(BUTTON,"Options for Accent paint"))
    g.control(GRID,"Accent paint")
    locked=scoped(g,GRID_CELL,"Locked yellow",GRID,"Accent paint")
    require(not locked["enabled"] and not locked["focusable"],"disabled swatch became actionable")
    require(not shown(g,GRID_CELL,"Hidden amber"),"hidden swatch appeared in the live pane")
    poppy=scoped(g,GRID_CELL,"Poppy",GRID,"Accent paint")
    ng.await_observed("real red swatch paint",lambda: tile_ink(g,poppy,(226,32,50))>=16,5)
    rec["posted_pointer_action"]=pointer_preview(g,poppy,"paint",item_id="c_poppy",
                                                color="#E22032",snapshot_color="#112233",
                                                revision=applied["revision"])
    rec["held_keyboard_escape"]=active_preview_then_escape(g,"paint",GRID,"Accent paint",
        item_id="c_ocean",color="#204DBE",snapshot_color="#112233",revision=applied["revision"])

    def choose(label):
        g.click(g.control(BUTTON,"Options for Accent paint"))
        r=scoped(g,GRID_CELL,label,GRID,"Accent paint")
        at=g.mark()
        g.click(r)
        return at

    rec["no_pigment"]=single_event(g,choose("No pigment"),"paint","ribbon_change",action="no_color",
                                  color=None,automatic=False,no_color=True,snapshot_no_color=True)
    rec["automatic"]=single_event(g,choose("Automatic ink"),"paint","ribbon_change",color="#0D173B",
                                  automatic=True,no_color=False,snapshot_automatic=True,snapshot_no_color=False)
    rec["other_request"]=single_event(g,choose("Custom ink"),"paint","ribbon_action",phase="request",
                                      action="other_color",color=None,snapshot_color="#0D173B",
                                      revision=rec["automatic"]["revision"])
    g.click(g.control(BUTTON,"Options for Accent paint"))
    g.control(GRID,"Accent paint")
    at=g.mark()
    g.d.key(VK_ESCAPE)
    hidden(g,GRID,"Accent paint")
    require(not events(g.path,at,"paint","ribbon_preview"),"no active draft must not emit a phantom Cancel")
    g.quiet(at)
    rec["escape_without_active_preview_is_silent"]=True


def gallery(g,rec):
    at=g.mark()
    g.click(g.control(BUTTON,"Templates"))
    g.control(GRID,"Templates")
    red,blue=scoped(g,GRID_CELL,"Same label",GRID,"Templates",2)
    require(red["runtime_id"]!=blue["runtime_id"],"two actual asset tiles were merged by caption")
    ng.await_observed("distinct real red and blue raster pixels",
                      lambda: tile_ink(g,red,(219,44,37))>=16 and tile_ink(g,blue,(19,80,209))>=16,5)
    missing=scoped(g,GRID_CELL,"Optional art unavailable",GRID,"Templates")
    require(tile_ink(g,missing,(219,44,37))==tile_ink(g,missing,(19,80,209))==0,
            "missing item silently reused real art")
    require(not scoped(g,GRID_CELL,"Locked",GRID,"Templates")["enabled"],"disabled gallery cell became actionable")
    g.capture("01-two-real-thumbnails")
    hover(g,blue)
    preview=single_event(g,at,"preview","ribbon_preview",phase="preview",item_id="tile_blue",
                         snapshot_selected_id="tile_red")
    g.quiet(at)
    select=g.mark()
    g.click(blue)
    chosen=single_event(g,select,"preview","ribbon_change",phase="commit",item_id="tile_blue",
                        snapshot_selected_id="tile_blue",revision=preview["revision"]+1)
    rec.update(asset_pixels_scoped=True,preview=preview,commit=chosen)

    # Real narrow route through the parent group (not an unrelated fallback
    # menu masquerading as a Gallery). Find the typed grid again and cancel.
    g.d.resize(340,500)
    w,_=g.d.logical_size()
    g.d.stable_frame((0,90,w-2,156),"02-real-narrow-after-gallery-commit")
    require(not shown(g,BUTTON,"Templates"),"340 DIP did not collapse the Format group")
    g.click(g.control(BUTTON,"Format"))
    g.click(g.control(("MenuItem",),"Templates"))
    g.control(GRID,"Templates")
    g.capture("03-real-narrow-gallery-grid")
    nosave=g.mark()
    g.d.key(VK_ESCAPE)
    g.quiet(nosave)
    hidden(g,GRID,"Templates")
    # There are two popup levels. Dismiss only the child and restore the
    # parent's row; consuming the entire stack on Escape loses user focus.
    returned=g.control(("MenuItem",),"Templates")
    require(returned["enabled"] and returned["focusable"],"parent collection row was not restored")
    g.capture("04-one-escape-leaves-parent-menu")
    parent_mark=g.mark()
    g.d.key(VK_ESCAPE)
    hidden(g,("MenuItem",),"Templates")
    g.control(BUTTON,"Format")
    g.quiet(parent_mark)
    require(not events(g.path,parent_mark,"preview","ribbon_preview"),
            "closing parent after child cancel emitted a duplicate preview event")
    rec["narrow_real_grid_and_two_escape_levels"]=True


def undo(g,rec):
    at=g.mark()
    g.click(g.control(BUTTON,"Undo latest: Undo history"))
    one=single_event(g,at,"undo","ribbon_action",phase="commit",action="apply_current",
                     undo_ids=["undo_a"],count=1)
    require(not shown(g,LIST,"Undo history"),"primary showed history instead of the newest action")
    at=g.mark()
    g.click(g.control(BUTTON,"Options for Undo history"))
    g.control(LIST,"Undo history")
    second=scoped(g,ITEM,"Second",LIST,"Undo history")
    require(not scoped(g,ITEM,"Unavailable boundary",LIST,"Undo history")["enabled"] and
            not scoped(g,ITEM,"Must not cross boundary",LIST,"Undo history")["enabled"],
            "a stale or disabled prefix can skip the unavailable boundary")
    observed_pointer=pointer_preview(g,second,"undo",undo_ids=["undo_a","undo_b"],
                                     count=2,revision=one["revision"])
    canceled=active_preview_then_escape(g,"undo",LIST,"Undo history",undo_ids=["undo_a","undo_b"],
                                        count=2,revision=one["revision"])
    g.click(g.control(BUTTON,"Options for Undo history"))
    scoped(g,ITEM,"Second",LIST,"Undo history")
    do=g.mark()
    g.d.key(VK_DOWN)
    keyboard=single_event(g,do,"undo","ribbon_preview",phase="preview",undo_ids=["undo_a","undo_b"],count=2)
    g.quiet(do)
    do=g.mark()
    g.d.key(VK_RETURN)
    done=single_event(g,do,"undo","ribbon_action",phase="commit",undo_ids=["undo_a","undo_b"],count=2)
    g.click(g.control(BUTTON,"Options for Undo history"))
    scoped(g,ITEM,"Newest",LIST,"Undo history")
    scoped(g,ITEM,"Second",LIST,"Undo history")  # owner history did not auto-delete its first two entries
    g.d.key(VK_ESCAPE)
    rec.update(primary=one,posted_pointer_action=observed_pointer,held_keyboard_escape=canceled,
               keyboard_preview=keyboard,keyboard_commit=done,owner_history_retained=True)


def undo_input_sources(g,rec):
    """Three native message routes on one HWND; a separate X11 test owns physical cursor hold."""
    label="Undo history"
    ident="undo"
    id0="source_row_01"
    last="source_row_39"
    mode_cases=("keyboard","pointer-motion","direct-click")

    def phases(mark,phase):
        return [r for r in events(g.path,mark,ident,"ribbon_preview") if r["phase"]==phase]

    def pref(item_id):
        n=int(item_id.removeprefix("source_row_"))
        return [f"source_row_{i:02}" for i in range(n+1)]

    def move(px,py):
        g.d.post(ng.WM_MOUSEMOVE,0,ng.pack_pt(px,py))

    def item_at_pixel(px,py):
        rows=[r for r in g.rows() if not r["offscreen"] and r["box"]
              and roles(r)=="ListItem" and r["enabled"] and r["name"].startswith("Source row ")]
        for row in rows:
            x,y,xr,yb=box_in_client(g.d,row)
            if x+2<=px<xr-3 and y+2<=py<yb-2 and row["name"] not in ("Source row 01","Source row 39"):
                number=int(row["name"].removeprefix("Source row "))
                return f"source_row_{number:02}"
        return None

    for mode_number,mode in enumerate(mode_cases):
        g.click(g.control(BUTTON,"Options for Undo history"))
        g.control(LIST,label)
        if not shown(g,ITEM,"Source row 01"):
            g.d.key(0x24)  # Home, if this fresh popup restores its earlier scroll position
        prior=scoped(g,ITEM,"Source row 01",LIST,label)
        lx,ly,rx,by=box_in_client(g.d,prior)
        # With the exact 144 DPI row/viewport metrics, the midpoint falls
        # only two pixels from a recycled row edge after End. Use an interior
        # point that is well within both realized rows.
        px,py=(lx+rx)//2+4*mode_number,ly+(by-ly)//4
        active=rec[mode]={"posted_client_point_px":[px,py]}
        at=g.mark()
        move(px,py)
        single_event(g,at,ident,"ribbon_preview",phase="preview",item_id=id0,undo_ids=pref(id0),count=2)
        begin=g.mark()
        g.d.key(VK_END)
        end=single_event(g,begin,ident,"ribbon_preview",phase="preview",item_id=last,
                         undo_ids=pref(last),count=40)
        scoped(g,ITEM,"Source row 39",LIST,label)
        under=ng.await_observed("real recycled Undo list row under the prior client coordinate",
                                lambda: item_at_pixel(px,py),5)
        active.update(end_item=last,visible_item_under_old_point=under)
        same=g.mark()
        if mode!="direct-click":
            move(px,py)
        # One repeated coordinate is not genuine pointer motion; the virtual
        # row underneath has changed. Check both the absence of an intervening
        # preview and the exact operation selected by the subsequent input.
        time.sleep(.32)
        require(phases(begin,"preview")==[end] and not phases(same,"cancel"),
                f"stationary coordinate stole the End draft: {events(g.path,begin,ident)!r}")
        g.quiet(begin)
        takeover=None
        if mode=="pointer-motion":
            nudge=g.mark()
            move(px+2,py)  # real change of physical coordinate, still in that same row
            takeover=single_event(g,nudge,ident,"ribbon_preview",phase="preview",
                                  item_id=under,undo_ids=pref(under),count=len(pref(under)),
                                  revision=end["revision"])
        require(phases(begin,"preview")==([end] if takeover is None else [end,takeover]),
                "preview followed something other than the latest intentional input")
        expect=last if mode=="keyboard" else under
        commit=g.mark()
        if mode=="keyboard":
            g.d.key(VK_RETURN)
        else:
            # Not Demo.click(): it posts another MouseMove. For the nudge
            # branch use the new point; the direct branch uses only down/up
            # at the unchanged point. A posted preview may auto-cancel on the
            # private Win desktop because no physical cursor was placed there.
            click_x=px+2 if mode=="pointer-motion" else px
            g.d.post(ng.WM_LBUTTONDOWN,1,ng.pack_pt(click_x,py))
            time.sleep(.045)
            g.d.post(ng.WM_LBUTTONUP,0,ng.pack_pt(click_x,py))
        done=single_event(g,commit,ident,"ribbon_action",phase="commit",item_id=expect,
                          undo_ids=pref(expect),count=len(pref(expect)),revision=end["revision"]+1)
        before_callback=events(g.path,commit,ident)
        on_press=phases(commit,"preview")
        # In Rune Win32 a mouse-down also places the pointer at its native
        # press coordinate. The private HWND previously reported CursorLeft,
        # so the press may produce a fresh, same-row Preview before Commit.
        # It is independent of WM_MOUSEMOVE, which this direct arm never posts.
        cancelled_between=False
        if mode!="pointer-motion":
            require(not on_press,"keyboard or direct click fired an unrelated preview")
        elif on_press:
            packets=events(g.path,begin,ident,"ribbon_preview")
            where=[i for i,r in enumerate(packets) if r["phase"]=="preview" and r["item_id"]==expect]
            require(len(where)==2 and len(on_press)==1 and on_press[0]["item_id"]==expect
                    and on_press[0]["undo_ids"]==pref(expect) and on_press[0]["revision"]==end["revision"]
                    and before_callback.index(on_press[0])<before_callback.index(done),
                    "mouse-button position must not preview an unrelated/doubled row")
            released=[r for r in packets[where[0]+1:where[1]] if r["phase"]=="cancel"]
            require(len(released)==1 and released[0]["revision"]==end["revision"],
                    "same-row preview after press needs one observed intervening pointer Cancel")
            cancelled_between=True
        hidden(g,LIST,label)
        active.update(duplicate_point_unchanged=None if mode=="direct-click" else True,
                      takeover=None if takeover is None else takeover["item_id"],commit_item=done["item_id"],
                      same_row_preview_on_press=bool(on_press),observed_cancel_between_same_row_previews=cancelled_between,
                      count=done["count"],revision=done["revision"])
    rec["input_scope"]="Scoped native HWND messages and actual virtual/UIA rows, not a physical stationary Win cursor."


def qat(g,rec):
    toolbar=("ToolBar",)
    initial=g.control(toolbar,"Shortcuts")
    disabled=scoped(g,BUTTON,"Disabled shared source",toolbar,"Shortcuts")
    require(not disabled["enabled"] and not disabled["focusable"],"disabled source can be activated through its pin")
    require(not shown(g,BUTTON,"Hidden shared source"),"hidden target leaked through a QAT ref")
    zero=g.mark()
    g.click(disabled)
    g.quiet(zero)
    require(not shown(g,BUTTON,"Original remote tool"),"original inactive-tab command was duplicated/unpinned")
    customize="Customize Quick Access Toolbar"
    def nav(label,**kw):
        at=g.mark()
        g.click(g.control(BUTTON,label))
        return single_event(g,at,"quick","ribbon_navigation",source="qat",phase="commit",**kw)
    g.click(g.control(BUTTON,customize))
    g.control(DIALOG,customize)
    pin=nav("Pin Original remote tool",action="pin",source_id="quick_remote",pinned=True)
    require("quick_remote" in pin["snapshot_qat_pinned"],"pin not present in actual owner snapshot")
    move=nav("Move Original remote tool earlier",action="move",source_id="quick_remote")
    require(move["snapshot_qat_ids"][:2]==["quick_remote","quick_save"],"QAT is cosmetic, not actually reordered")
    pos=nav("Show Quick Access Toolbar below Ribbon",action="position",position="below",snapshot_qat_position="below")
    g.click(g.control(BUTTON,"Done"))
    hidden(g,DIALOG,customize)
    after=ng.await_observed("native toolbar actually moved below its former row",
                            lambda: (n if (n:=g.control(toolbar,"Shortcuts"))["box"][1]>initial["box"][1]+10 else None),5)
    src=scoped(g,BUTTON,"Original remote tool",toolbar,"Shortcuts")
    at=g.mark()
    g.click(src)
    routed=single_event(g,at,"remote","ribbon_action",callback="ToggleRemote",source="qat",
                        source_id="quick_remote",snapshot_active_tab="home")
    g.click(g.control(BUTTON,customize))
    unpin=nav("Unpin Original remote tool",action="pin",source_id="quick_remote",pinned=False)
    require("quick_remote" not in unpin["snapshot_qat_pinned"],"owner didn't see unpin")
    g.click(g.control(BUTTON,"Done"))
    hidden(g,BUTTON,"Original remote tool")
    rec.update(pin=pin,reorder=move,position=pos,route=routed,unpin=unpin,
               toolbar_y_before_after=[initial["box"][1],after["box"][1]])


def backstage(g,rec):
    at=g.mark()
    g.click(g.control(BUTTON,"File"))
    opened=single_event(g,at,"file","ribbon_navigation",action="open",source="backstage",open=True,
                        snapshot_backstage_open=True,snapshot_backstage_page="start")
    pane=g.control(DIALOG,"File")
    _,_,pw,ph=pane["box"]
    cw,ch=g.d.client()
    require(pw>=cw*.86 and ph>=ch*.86,"File did not open a true full-client Backstage surface")
    g.control(("Tab",),"File pages")
    at=g.mark()
    g.click(g.control(BUTTON,"New demo page"))
    made=single_event(g,at,"newdoc","ribbon_action",callback="NewDemo",snapshot_backstage_open=True)
    at=g.mark()
    g.click(g.control(TAB,"Recent"))
    page=single_event(g,at,"file","ribbon_navigation",action="page",source="backstage",active_page="history",
                      snapshot_backstage_page="history")
    require(not shown(g,BUTTON,"New demo page") and not shown(g,BUTTON,"Hidden fixture"),
            "Backstage page routing leaked inaccessible controls")
    at=g.mark()
    g.click(g.control(BUTTON,"Owner supplied preview"))
    recent=single_event(g,at,"history","ribbon_action",callback="RecentDemo",source="backstage",
                        item_id="recent_opaque",item_tag="opaque-asset-id",snapshot_backstage_open=True)
    at=g.mark()
    g.d.key(VK_ESCAPE)
    closed=single_event(g,at,"file","ribbon_navigation",action="open",source="backstage",open=False,
                        snapshot_backstage_open=False)
    hidden(g,DIALOG,"File")
    # Win32 UIA keyboard focus on an unactivated desktop isn't authoritative.
    # Prove focus return through the first actual Enter accepting File again.
    at=g.mark()
    g.d.key(VK_RETURN)
    refocused=single_event(g,at,"file","ribbon_navigation",action="open",source="backstage",open=True)
    g.click(g.control(BUTTON,"Back to document"))
    hidden(g,DIALOG,"File")
    rec.update(open=opened,owned_command=made,navigate=page,recent=recent,close=closed,focus_return=refocused,
               pane_client_fraction=[pw/cw,ph/ch])


def contextual(g,rec):
    require(not shown(g,TAB,"Photo"),"default-hidden actual contextual tab is actionable")
    at=g.mark()
    g.click(g.control(BUTTON,"Show photo context"))
    showing=single_event(g,at,"ctx_show","ribbon_action",callback="ToggleContext")
    revealed=single_event(g,at,None,"context_toggle",source_id="ctx_show",context_id="photo_ctx",
                          context_visible=True,active_tab="photo_tab",source_revision=showing["revision"],
                          revision=showing["revision"]+1)
    photo=g.control(TAB,"Photo")
    require(photo["enabled"] and any(r["name"]=="Photo tools" and not r["offscreen"] for r in g.rows()),
            "context appears as pretend flat tab, inaccessible group or invisible label")
    g.capture("01-visible-real-photo-context")
    at=g.mark()
    g.click(g.control(BUTTON,"Hide photo context"))
    hiding=single_event(g,at,"ctx_hide","ribbon_action",callback="ToggleContext",snapshot_active_tab="photo_tab")
    retained=single_event(g,at,None,"context_toggle",source_id="ctx_hide",context_id="photo_ctx",
                         context_visible=False,active_tab="home",source_revision=hiding["revision"],
                         revision=hiding["revision"]+1)
    hidden(g,TAB,"Photo")
    require(not shown(g,BUTTON,"Crop test image") and not shown(g,BUTTON,"Hide photo context"),
            "old context can still be activated")
    rec.update(reveal=revealed,fallback=retained)


def licensed_missing(g,rec):
    at=g.mark()
    g.click(g.control(TAB,"Palette Buttons"))
    g.await_event(at,"mfc_c2","ribbon_select_tab")
    g.click(g.control(BUTTON,"Groups & Subitems"))
    def missing():
        return next((r for r in g.rows() if not r["offscreen"] and r["box"] and
                     any("Missing resource: 164" in (r.get(k) or "") for k in ("name","value","help"))),None)
    rec["missing_real_sprite_status"]=ng.await_observed("honest missing MFC sprite 164",missing,5)["role"]
    require(not shown(g,GRID,"Groups & Subitems"),"missing bitmap surfaced fake tile grid")
    at=g.mark()
    g.click(g.control(("MenuItem","Button"),"Item 1"))
    rec["original_secondary"]=single_event(g,at,"mfc_c2_p2_e3_e1","ribbon_action",
                                           callback="MfcCommand",tag="32864")
    rec["actual_themes"]=gallery_appearance(g.d.win.desktop,g.d,g.base,g.path)


def studio(g,rec):
    """The shipped sample itself, with real Delphi document state, not the QA hook."""
    g.control(("Text",),"Cover proof at (24, 12)")
    g.capture("01-studio-proof-before")
    at=g.mark()
    g.click(scoped(g,BUTTON,"Save preview",("ToolBar",),"Studio Quick Access"))
    rec["safe_demo_save"]=single_event(g,at,"surface_save","ribbon_action",source="qat",
                                       source_id="surface_pin_save",callback="ReportDemoSave",tag="demo-only")

    g.click(g.control(BUTTON,"Options for Ink"))
    choice=scoped(g,GRID_CELL,"Use studio ink #8E3B63",GRID,"Ink")
    at=g.mark()
    g.click(choice)
    request=single_event(g,at,"surface_ink","ribbon_action",action="other_color",phase="request",
                         color=None,snapshot_color="#346B83")
    ink=single_event(g,at,None,"studio_ink",source_id="surface_ink",ink="#8E3B63",
                     source_revision=request["revision"],revision=request["revision"]+1,
                     previous_undo_count=3,undo_count=3)
    rec["other_with_owner_ink"]=[request,ink]
    hidden(g,GRID,"Ink")

    g.click(g.control(BUTTON,"Options for Undo edits"))
    choice=scoped(g,ITEM,"Rename to Cover proof",LIST,"Undo edits")
    at=g.mark()
    g.click(choice)
    undo_event=single_event(g,at,"surface_undo","ribbon_action",phase="commit",count=2,
                            undo_ids=["surface_move","surface_rename"])
    undone=single_event(g,at,None,"studio_undo",source_id="surface_undo",
                        source_revision=undo_event["revision"],revision=undo_event["revision"]+1,
                        old_document="Cover proof at (24, 12)",document="Untitled at (0, 0)",
                        previous_undo_count=3,undo_count=1)
    g.control(("Text",),"Untitled at (0, 0)")
    g.capture("02-studio-undo-actually-reverted-document")

    at=g.mark()
    g.click(g.control(BUTTON,"Undo latest: Undo edits"))
    last_event=single_event(g,at,"surface_undo","ribbon_action",phase="commit",action="apply_current",
                            count=1,undo_ids=["surface_create"])
    exhausted=single_event(g,at,None,"studio_undo",source_id="surface_undo",
                           source_revision=last_event["revision"],revision=last_event["revision"]+1,
                           old_document="Untitled at (0, 0)",document="Blank document",
                           previous_undo_count=1,undo_count=0)
    require(not g.control(BUTTON,"Undo latest: Undo edits")["enabled"],"blank Studio document still offers primary Undo")
    g.control(("Text",),"Blank document")
    rec["actual_owner_history"]=[undo_event,undone,last_event,exhausted]

    at=g.mark()
    g.click(g.control(BUTTON,"Show picture tools"))
    show=single_event(g,at,"surface_show_picture","ribbon_action",callback="TogglePictureTools")
    context=single_event(g,at,None,"studio_context",source_id="surface_show_picture",context_visible=True,
                         source_revision=show["revision"],revision=show["revision"]+1,active_tab="surface_picture")
    capture=g.control(TAB,"Picture")
    require(capture["enabled"],"the shipped sample did not turn on its Picture tools tab")
    g.capture("03-studio-actual-picture-tab")
    at=g.mark()
    g.click(g.control(BUTTON,"Close picture tools"))
    hide=single_event(g,at,"surface_hide_picture","ribbon_action",callback="TogglePictureTools")
    returned=single_event(g,at,None,"studio_context",source_id="surface_hide_picture",context_visible=False,
                          source_revision=hide["revision"],revision=hide["revision"]+1,active_tab="surface_home")
    hidden(g,TAB,"Picture")
    rec["studio_owner_context"]=[context,returned]


def studio_other_keyboard(g,rec):
    """More ink is a request without a color preview, not the previously hovered swatch."""
    # The sample really modifies its own document description through an
    # owner patch. Use its resulting revision; do not inject a model edit.
    at=g.mark()
    g.click(g.control(BUTTON,"Undo latest: Undo edits"))
    dropped=single_event(g,at,"surface_undo","ribbon_action",phase="commit",action="apply_current",
                         count=1,undo_ids=["surface_move"])
    caption=single_event(g,at,None,"studio_undo",source_id="surface_undo",source_revision=dropped["revision"],
                         revision=dropped["revision"]+1,document="Cover proof at (0, 0)")
    g.control(("Text",),"Cover proof at (0, 0)")
    g.click(g.control(BUTTON,"Options for Ink"))
    mint=scoped(g,GRID_CELL,"Mint",GRID,"Ink")
    pt=ng.pack_pt(*g.d.physical(*g.xy(mint)))
    at=g.mark()
    g.d.post(ng.WM_MOUSEMOVE,0,pt)
    single_event(g,at,"surface_ink","ribbon_preview",phase="preview",item_id="surface_mint",
                 snapshot_color="#346B83",revision=caption["revision"])
    end=g.mark()
    g.d.key(VK_END)
    scoped(g,GRID_CELL,"Use studio ink #8E3B63",GRID,"Ink")
    time.sleep(.20)
    g.d.post(ng.WM_MOUSEMOVE,0,pt)
    time.sleep(.25)
    require(not [r for r in events(g.path,end,"surface_ink","ribbon_preview") if r["phase"]=="preview"],
            "a repeated pointer coordinate replaced keyboard End on the non-previewable Other option")
    g.quiet(end)
    at=g.mark()
    g.d.key(VK_RETURN)
    request=single_event(g,at,"surface_ink","ribbon_action",action="other_color",phase="request",
                         color=None,snapshot_color="#346B83",revision=caption["revision"])
    ink=single_event(g,at,None,"studio_ink",source_id="surface_ink",source_revision=request["revision"],
                     revision=request["revision"]+1,ink="#8E3B63")
    hidden(g,GRID,"Ink")
    require(not events(g.path,end,"surface_ink","ribbon_change"),"previous swatch was committed instead of Other")
    rec.update(owner_caption_revision=caption["revision"],request_revision=request["revision"],
               owner_ink_revision=ink["revision"],rgb_before="#346B83",rgb_after="#8E3B63",
               other_request_only=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("gallery","bridge","samples-dir","out"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--gallery-sha256",required=True)
    parser.add_argument("--bridge-sha256",required=True)
    parser.add_argument("--expect-dpi",type=int)
    parser.add_argument("--private-font",type=Path,default=Path(__file__).resolve().parents[1]/"ru-signs-font"/"RuSignsFont-Regular.ttf")
    parser.add_argument("--cases",nargs="+",choices=CASES,default=list(CASES))
    a=parser.parse_args()
    exe,lib=a.gallery.resolve(strict=True),a.bridge.resolve(strict=True)
    exe_sha,lib_sha=digest(exe),digest(lib)
    require(exe_sha==a.gallery_sha256.lower() and lib_sha==a.bridge_sha256.lower(),"wrong exact Win64 pin")
    font=a.private_font.resolve(strict=True)
    require(digest(font)==TTF_SHA,"wrong private font fixture")
    out=a.out.resolve()
    out.mkdir(parents=False,exist_ok=False)
    helper=snapshots.build_client(out)
    fixture=out/"wave3-authored-native.xml"
    fixture.write_bytes(native_xml())
    input_fixture=out/"wave3-undo-input-native.xml"
    if "undo-input-sources" in a.cases:
        input_fixture.write_bytes(undo_input_xml())
    saved=os.environ.get("RUNE_BRIDGE_LIB_PATH")
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(lib)
    report=dict(ok=False,exe_sha256=exe_sha,bridge_sha256=lib_sha,fixture_sha256=digest(fixture),
                native_ime=native_ime_inventory(),cases={})
    probes=dict(color=colors,gallery=gallery,undo=undo,qat=qat,file=backstage,context=contextual,
                studio=studio,**{"licensed-missing":licensed_missing,"undo-input-sources":undo_input_sources,
                                 "studio-other-keyboard":studio_other_keyboard})
    try:
        for probe in a.cases:
            evidence=out/probe
            evidence.mkdir()
            path=evidence/"window"/"events.txt"
            args=["--samples-dir",str(a.samples_dir.resolve(strict=True)),"--trace",str(path),"--font",str(font)]
            samples={"licensed-missing":"mfc-gadgets","studio":"surfaces","studio-other-keyboard":"surfaces"}
            selected_fixture=input_fixture if probe=="undo-input-sources" else fixture
            args.extend(["--sample",samples[probe]] if probe in samples else ["--xml",str(selected_fixture)])
            if probe=="context":
                args.extend(["--toggle-context","photo_ctx","photo_tab"])
            record=report["cases"][probe]={"ok":False}
            try:
                if probe=="undo-input-sources":
                    record["input_fixture_sha256"]=digest(input_fixture)
                if samples.get(probe)=="surfaces":
                    final_studio=a.samples_dir/"ribbon-sample-surfaces.xml"
                    require(digest(final_studio)==STUDIO_SHA,"wrong shipped Studio source")
                    record["sample_sha256"]=STUDIO_SHA
                with TestDesktop() as desktop:
                    win=ng.WindowSystem(desktop)
                    context=win.set_dpi(C.c_void_p(-4))
                    try:
                        with ng.Demo(win,exe,TITLE,evidence/"window",args) as demo:
                            demo.start()
                            ng.await_observed("real Gallery paint",demo.visible_frame,8)
                            verify_owned_module_after_launch(demo,lib)
                            dpi=round(demo.scale()*96)
                            require(not a.expect_dpi or a.expect_dpi==dpi,f"unexpected DPI {dpi}")
                            record["dpi"]=dpi
                            runner=GUI(demo,helper,evidence,path)
                            with owned_keyboard(runner):
                                record["windows_input_focus_verified"]=True
                                probes[probe](runner,record)
                            demo.close()
                        record["trace_sha256"]=digest(path)
                        record["ok"]=True
                    finally:
                        if context:
                            win.set_dpi(context)
            except Exception as exc:
                record["error"]=str(exc)
            print(probe,record,flush=True)
        require(digest(exe)==exe_sha and digest(lib)==lib_sha,"consumer/bridge pin changed mid-run")
        report["ok"]=all(r["ok"] for r in report["cases"].values())
    finally:
        if saved is None:
            del os.environ["RUNE_BRIDGE_LIB_PATH"]
        else:
            os.environ["RUNE_BRIDGE_LIB_PATH"]=saved
        (out/"report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
    require(report["ok"],"at least one strict native Wave 3 case failed; see report")


if __name__=="__main__":
    main()
