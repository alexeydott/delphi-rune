"""Physical HWND / UIA coverage for Wave 2 Ribbon editors.

This drives the one owned Gallery HWND on a never-activated desktop. WM_CHAR
is a Unicode delivery witness, not a Windows IME candidate/preedit witness.
"""
from __future__ import annotations

import argparse
import ctypes as C
import ctypes.wintypes as W
from hashlib import sha256
import json
import os
from pathlib import Path
import time

import native_gui_probe as ng
import theme_native_win64 as snapshots
from gui_ribbon_controls_win64 import events, gallery_appearance, trace, verify_owned_module_after_launch
from isolated_win32 import TestDesktop
from verify_mfc_ribbon_pascal import require


TITLE="Ribbon Gallery - Delphi / Rune"
GADGET_TAB="mfc_c5"
GADGET_TEXT="mfc_c5_p1_e1"
GADGET_SPIN="mfc_c5_p1_e2"
GADGET_CHOICE="mfc_c5_p1_e3"
GADGET_FONT="mfc_c5_p3_e1"
PRIVATE_FONT="RuSignsFont Hybrid"
TTF_SHA="236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12"
VK_BACK,VK_TAB,VK_RETURN,VK_ESCAPE,VK_F10,VK_END,VK_DOWN=8,9,13,27,121,35,40
AUTHOR_XML=r'''<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">
<ribbon><tabs><tab id="home" label="Input" keytip="H">
 <group id="fields" label="Editors" keytip="G">
  <editBox id="source" label="Source editor" text="Seed" onChange="EditSource" maxLength="8" width="270" keytip="E"/>
  <editBox id="mirror" label="Mirror editor" text="Original" onChange="EditMirror" width="245" keytip="M"/>
  <comboBox id="paired" label="Pair choices" editable="true" selectedId="one" onChange="ChoosePair" width="230" keytip="C">
   <item id="one" label="Twin"/><item id="two" label="Twin"/>
   <item id="locked" label="Locked" enabled="false"/><item id="ghost" label="Hidden" visible="false"/>
  </comboBox>
  <spinBox id="amount" label="Narrow number" min="-10" max="9" value="0" step="1" width="210" onChange="EditAmount" keytip="N"/>
 </group>
 <group id="actions" label="Existing actions" keytip="A"><button id="save" label="Save snapshot" keytip="S" onAction="SaveSnapshot"/></group>
</tab><tab id="else" label="Other tab" keytip="O"><group id="second" label="Other controls">
  <editBox id="disabled" label="Disabled input" text="Do not change" onChange="EditDisabled" enabled="false"/>
  <editBox id="hidden" label="Hidden input" text="Do not show" onChange="EditHidden" visible="false"/>
  <editBox id="scalar_unit" label="Single scalar input" text="" maxLength="1" width="188" onChange="EditScalar"/>
  <fontComboBox id="font_short" label="Two-scalar font picker" text="" maxLength="2" width="188" onChange="ShortFont"/>
 </group></tab></tabs></ribbon>
</customUI>'''.encode()


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


class GUI:
    def __init__(self,demo,helper,base,trace_path):
        self.d,self.helper,self.base,self.path=demo,helper,base,trace_path
        self.seq=0

    def rows(self):
        self.seq+=1
        return snapshots.ui_snapshot(self.d,self.helper,f"uia-{self.seq:03}")

    def control(self,roles,name=None):
        def find():
            seen=[r for r in self.rows() if r["box"] and not r["offscreen"]
                  and r["role"].split(".")[-1] in roles and (name is None or r["name"]==name)]
            require(len(seen)<=1,f"ambiguous UIA {roles}/{name}: {seen!r}")
            return seen[0] if seen else None
        return ng.await_observed(f"owned {roles} {name}",find,5)

    def xy(self,row,xf=.5):
        x,y,w,h=row["box"]
        p=W.POINT(round(x+xf*w),round(y+h*.5))
        u=C.WinDLL("user32",use_last_error=True)
        u.ScreenToClient.argtypes,u.ScreenToClient.restype=[W.HWND,C.POINTER(W.POINT)],W.BOOL
        require(bool(u.ScreenToClient(self.d.hwnd,C.byref(p))),"cannot map own-window accessibility box")
        width,height=self.d.client()
        require(0<=p.x<width and 0<=p.y<height,"target outside our GUI")
        return (round(p.x/self.d.scale()),round(p.y/self.d.scale()))

    def click(self,row):
        self.d.click(*self.xy(row))

    def insert(self,row,before,value):
        self.click(row)
        self.d.key(VK_END)
        for _ in before:
            self.d.key(VK_BACK)
        self.d.text(value)

    def mark(self):
        return len(trace(self.path))

    def await_event(self,at,ident,kind):
        return ng.await_observed(f"{kind} {ident}",lambda: next(iter(events(self.path,at,ident,kind)),None),5)

    def quiet(self,at):
        time.sleep(.20)
        unexpected=[e for e in events(self.path,at) if e["event"] in ("ribbon_change","ribbon_action")]
        require(not unexpected,f"draft/cancel emitted events {unexpected!r}")

    def checked_commit(self,at,ident,**expected):
        e=self.await_event(at,ident,"ribbon_change")
        require(e.get("phase")=="commit" and e.get("snapshot_revision")==e["revision"] and e.get("callback"),
                f"event before published committed snapshot: {e!r}")
        require(all(e.get(k)==v for k,v in expected.items()),f"wrong typed committed fields: {e!r}")
        for field in ("text","value","selected_index","font_source"):
            if field in e:
                require(e.get("snapshot_"+field)==e[field],f"{field} missing from owner snapshot: {e!r}")
        time.sleep(.13)
        require(len(events(self.path,at,ident,"ribbon_change"))==1,f"duplicate commit for {ident!r}")
        return e

    def capture(self,name):
        return self.d.stable_frame((1,1,16,16),name)


def gadgets(g,rec):
    at=g.mark()
    g.click(g.control(("TabItem",),"Edit and Combo"))
    g.await_event(at,GADGET_TAB,"ribbon_select_tab")
    g.capture("01-real-mfc-editor-tab")
    edit=g.control(("Edit",),GADGET_TEXT)
    spin=g.control(("Spinner",),GADGET_SPIN)
    text="\u0420\u0443\u043d\u0430 \u754c \U0001f642"
    at=g.mark()
    g.insert(edit,"Edit",text)
    g.quiet(at)
    g.d.key(VK_RETURN)
    rec["mfc_edit"]=g.checked_commit(at,GADGET_TEXT,text=text,value=None,item_id=None)
    at=g.mark()
    g.d.key(VK_RETURN)
    g.quiet(at)
    at=g.mark()
    g.insert(spin,"0","37")
    g.quiet(at)
    g.d.key(VK_RETURN)
    rec["mfc_spin"]=g.checked_commit(at,GADGET_SPIN,value=37,text=None,item_id=None)
    at=g.mark()
    g.insert(spin,"37","-")
    g.d.key(VK_RETURN)  # incomplete sign cannot replace the last valid value
    g.quiet(at)
    g.d.key(VK_ESCAPE)
    g.quiet(at)
    choice=g.control(("Edit",),GADGET_CHOICE)
    at=g.mark()
    # This has no item matching by either label or prefix: an explicit free commit.
    text="\u0422\u0435\u0441\u0442 \u754c"
    g.insert(choice,"Combo Box",text)
    g.quiet(at)
    g.d.key(VK_RETURN)
    rec["mfc_free_combo"]=g.checked_commit(at,GADGET_CHOICE,text=text,item_id=None,selected_index=None)
    at=g.mark()
    g.insert(choice,text,"Canceled")
    g.d.key(VK_ESCAPE)
    g.d.key(VK_ESCAPE)
    g.quiet(at)
    at=g.mark()
    g.click(g.control(("ComboBox",),GADGET_CHOICE))
    search_name="Search "+GADGET_CHOICE
    search=g.control(("ComboBox",),search_name)
    require(search["runtime_id"]!=choice["runtime_id"],"popup filter is not distinct from its owning edit")
    # HasKeyboardFocus describes the real input desktop. This desktop is
    # intentionally never activated. The actual unclicked filter receives the
    # characters and changes its visible/UIA value instead of the owner field.
    g.d.text("Item 19")
    require(g.control(("ComboBox",),search_name)["value"]=="Item 19",
            "opening did not route subsequent keys to the local filter")
    pick=g.control(("ListItem",),"Item 19")
    require(not any(r["name"]=="Item 18" and r["role"]=="ControlType.ListItem" and not r["offscreen"]
                    for r in g.rows()),"committed owner list was not filtered by local search")
    g.quiet(at)
    g.click(pick)
    rec["mfc_search_choice"]=g.checked_commit(at,GADGET_CHOICE,text="Item 19",
                                               item_id=GADGET_CHOICE+"_i20",selected_index=19)
    font=g.control(("Edit",),GADGET_FONT)
    at=g.mark()
    g.insert(font,"Arial",PRIVATE_FONT.lower())
    g.d.key(VK_RETURN)
    rec["mfc_private_font"]=g.checked_commit(at,GADGET_FONT,text=PRIVATE_FONT,font_source="private")
    g.capture("02-real-mfc-editor-commits")
    rec["actual_themes"]=gallery_appearance(g.d.win.desktop,g.d,g.base,g.path)


def readonly_fbx(g,rec):
    at=g.mark()
    g.click(g.control(("TabItem",),"\u30a8\u30d5\u30a7\u30af\u30c8(E)"))
    g.await_event(at,"mfc_c3","ribbon_select_tab")
    label="\u52b9\u679c"
    ident="mfc_c3_p3_e2"
    g.click(g.control(("ComboBox",),label))
    first=g.control(("ListItem",),"\u306a\u3057")
    require(first["enabled"],"authored default Japanese option unavailable")
    second=g.control(("ListItem",),"\u53cd\u5c04")
    g.click(second)
    rec["mfc_readonly_japanese"]=g.checked_commit(at,ident,text="\u53cd\u5c04",item_id=ident+"_i2",selected_index=1)
    at=g.mark()
    g.d.text("not an item")
    g.d.key(VK_RETURN)
    g.quiet(at)
    g.d.key(VK_ESCAPE)
    g.capture("02-readonly-japanese")


def delivery(g,rec,mirror=False):
    edit=g.control(("Edit",),"Source editor")
    at=g.mark()
    word="\u0420\u00e9\U0001f642"
    g.insert(edit,"Seed",word)
    g.quiet(at)
    if mirror:
        g.d.key(VK_RETURN)
        changed=g.checked_commit(at,"source",text=word,item_id=None)
        follow=g.await_event(at,"mirror","editor_mirror")
        require(follow.get("source_id")=="source" and follow.get("text")==word
                and follow.get("source_revision")==changed["revision"]
                and follow.get("revision")==changed["revision"]+1
                and not events(g.path,at,"mirror","ribbon_change"),
                f"reentrant owner assignment did not publish independently/silently: {follow!r}")
        rec["mirrored"]=[changed,follow]
        g.capture("02-native-reentrant-mirror")
        return
    else:
        g.click(g.control(("Button",),"Save snapshot"))
        changed=g.checked_commit(at,"source",text=word,item_id=None)
        saved=g.await_event(at,"save","ribbon_action")
        delivered=[e["id"] for e in events(g.path,at) if e["event"] in ("ribbon_change","ribbon_action")]
        require(delivered==["source","save"] and changed["revision"]==saved["revision"],
                f"same click lost, double-fired or predated a valid blur commit: {delivered!r}")
        rec["blur_then_save"]=[changed,saved]
    g.d.resize(340,500)
    g.capture("03-responsive-before-collapsed-popup")
    names=[r.get("name") for r in g.rows() if r["role"]=="ControlType.Edit" and not r["offscreen"]]
    require("Source editor" not in names,"narrow case must exercise an actually collapsed editor group")
    g.d.key(VK_F10)
    for code in ("h","g"):
        time.sleep(.12)
        g.d.key(ord(code.upper()))
    field=g.control(("Edit",),"Source editor")
    at=g.mark()
    # Press a real virtual key, rather than a direct WM_CHAR for KeyTip
    # activation. The owned Win32 loop performs normal key translation.
    g.d.key(ord("E"))
    g.d.key(VK_END)
    g.d.text("X")
    draft=g.control(("Edit",),"Source editor")
    require(field["enabled"] and draft["value"]==word+"X",
            f"collapsed KeyTip selected the wrong target or became part of the draft: {draft['value']!r}")
    g.quiet(at)
    g.d.key(VK_RETURN)
    rec["collapsed_keytip_edit"]=g.checked_commit(at,"source",text=word+"X",item_id=None)
    g.capture("04-responsive-collapsed-editor")

    at=g.mark()
    g.d.key(VK_TAB)
    g.d.key(VK_END)
    g.d.text("T")
    require(g.control(("Edit",),"Mirror editor")["value"]=="OriginalT"
            and g.control(("Edit",),"Source editor")["value"]==word+"X",
            "Tab did not enter the next enabled native field without leaving its popup")
    g.d.key(VK_ESCAPE)
    require(g.control(("Edit",),"Mirror editor")["value"]=="Original",
            "Escape did not restore the next field's uncommitted draft")
    g.quiet(at)
    rec["collapsed_tab_and_cancel"]=True

    def collapsed_keytip(key):
        g.d.key(VK_ESCAPE)
        g.d.resize(1080,500)
        g.d.resize(340,500)
        g.d.key(VK_F10)
        for code in ("h","g",key):
            time.sleep(.12)
            g.d.key(ord(code.upper()))
    collapsed_keytip("n")
    g.control(("Spinner",),"Narrow number")
    at=g.mark()
    g.d.key(0x26)  # Up, one real numeric tick in the popup
    rec["collapsed_spin"]=g.checked_commit(at,"amount",value=1,text=None)
    collapsed_keytip("c")
    g.control(("Edit",),"Pair choices")
    at=g.mark()
    g.d.key(VK_DOWN)
    def twin_options():
        options=[r for r in g.rows() if r["name"]=="Twin" and r["role"]=="ControlType.ListItem"
                 and not r["offscreen"] and r["box"]]
        return sorted(options,key=lambda r:r["box"][1]) if len(options)==2 else None
    opts=ng.await_observed("two optimistically identical labels in the narrow popup",twin_options,5)
    g.click(opts[1])
    rec["collapsed_same_label_choice"]=g.checked_commit(at,"paired",text="Twin",item_id="two",selected_index=1)
    g.d.key(VK_ESCAPE)
    g.d.resize(1080,500)
    g.capture("05-responsive-restored")
    visible=g.control(("Edit",),"Source editor")
    require(visible["enabled"],"expanding did not restore the real Editor")
    at=g.mark()
    g.click(g.control(("Button",),"Save snapshot"))
    g.await_event(at,"save","ribbon_action")
    require(not events(g.path,at,"source","ribbon_change"),"old popup continued to publish after resize")


def state_controls(g,rec):
    at=g.mark()
    g.click(g.control(("TabItem",),"Other tab"))
    g.await_event(at,"else","ribbon_select_tab")
    disabled=g.control(("Edit",),"Disabled input")
    require(not disabled["enabled"] and not disabled["focusable"],
            "disabled authored Edit remains actionable in the real UI")
    require(not any(r["name"]=="Hidden input" and not r["offscreen"] for r in g.rows()),
            "hidden authored Edit has a visible/pointer target")
    at=g.mark()
    g.click(disabled)
    g.d.text("x")
    g.d.key(VK_RETURN)
    g.quiet(at)
    single=g.control(("Edit",),"Single scalar input")
    at=g.mark()
    g.insert(single,"","\U0001f642")
    g.d.text("Q")  # second scalar must not erase the first Unicode character
    g.quiet(at)
    g.d.key(VK_RETURN)
    rec["single_unicode_scalar"]=g.checked_commit(at,"scalar_unit",text="\U0001f642",item_id=None)

    # The full registered face is still offered by the ordinary font UI. Here
    # a two-scalar field must not offer the same face as a possible commit.
    small=g.control(("ComboBox",),"Two-scalar font picker")
    short_edit=g.control(("Edit",),"Two-scalar font picker")
    require(short_edit["enabled"] and short_edit["focusable"],"an empty list incorrectly disabled its text input")
    at=g.mark()
    if small["enabled"] and small["focusable"]:
        g.click(small)
        g.d.text(PRIVATE_FONT)
        require(not any(r["name"]==PRIVATE_FONT and r["enabled"] and not r["offscreen"]
                        for r in g.rows()),"full registered font is illegally selectable in a short input")
        g.d.key(VK_ESCAPE)
    else:
        require(not small["focusable"],"an empty font chooser is still reachable by keyboard")
    g.quiet(at)
    rec["disabled_hidden_and_short_font"]=True


def native_ime_inventory():
    u=C.WinDLL("user32")
    imm=C.WinDLL("imm32")
    u.GetKeyboardLayoutList.argtypes=[C.c_int,C.POINTER(W.HANDLE)]
    u.GetKeyboardLayoutList.restype=C.c_int
    imm.ImmIsIME.argtypes=[W.HANDLE]
    imm.ImmIsIME.restype=W.BOOL
    count=u.GetKeyboardLayoutList(0,None)
    require(0<=count<=128,"unexpected keyboard layout inventory")
    layouts=(W.HANDLE*count)()
    actual=u.GetKeyboardLayoutList(count,layouts) if count else 0
    return {"read_only_layouts":actual,"imm_advertised_profiles":sum(bool(imm.ImmIsIME(x)) for x in layouts[:actual]),
            "native_ime_pass":False,"note":"No real OS candidate/preedit injected. This test posts owned HWND Unicode characters only; no input profile or user desktop changes."}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("gallery","bridge","samples-dir","out"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--gallery-sha256",required=True)
    parser.add_argument("--bridge-sha256",required=True)
    parser.add_argument("--expect-dpi",type=int)
    parser.add_argument("--private-font",type=Path,default=Path(__file__).resolve().parents[1]/"ru-signs-font"/"RuSignsFont-Regular.ttf")
    cases=("gadgets","readonly","author","mirror","states")
    parser.add_argument("--cases",nargs="+",choices=cases,default=list(cases))
    a=parser.parse_args()
    exe,lib=a.gallery.resolve(strict=True),a.bridge.resolve(strict=True)
    xe,lb=digest(exe),digest(lib)
    require(xe==a.gallery_sha256.lower() and lb==a.bridge_sha256.lower(),"wrong paired platform artifacts")
    font_file=a.private_font.resolve(strict=True)
    require(digest(font_file)==TTF_SHA,"wrong known private font asset")
    out=a.out.resolve()
    out.mkdir(parents=False,exist_ok=False)
    helper=snapshots.build_client(out)
    fixture=out/"wave2-native-author.xml"
    fixture.write_bytes(AUTHOR_XML)
    environment=os.environ.get("RUNE_BRIDGE_LIB_PATH")
    os.environ["RUNE_BRIDGE_LIB_PATH"]=str(lib)
    report=dict(ok=False,exe_sha256=xe,bridge_sha256=lb,author_fixture_sha256=digest(fixture),
                native_ime=native_ime_inventory(),cases={})
    try:
        for case in a.cases:
            evidence=out/case
            evidence.mkdir()
            path=evidence/"window"/"events.txt"
            args=["--samples-dir",str(a.samples_dir.resolve(strict=True)),"--trace",str(path),"--font",str(font_file)]
            if case in ("gadgets","readonly"):
                args.extend(["--sample","mfc-gadgets" if case=="gadgets" else "mfc-fbx"])
            else:
                args.extend(["--xml",str(fixture)])
            if case=="mirror":
                args.extend(["--mirror-edit","source","mirror"])
            record=report["cases"][case]={"ok":False}
            try:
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
                            if case=="gadgets": gadgets(runner,record)
                            elif case=="readonly": readonly_fbx(runner,record)
                            elif case=="states": state_controls(runner,record)
                            else: delivery(runner,record,mirror=case=="mirror")
                            demo.close()
                        record["trace_sha256"]=digest(path)
                        record["ok"]=True
                    finally:
                        if context:
                            win.set_dpi(context)
            except Exception as exc:
                record["error"]=str(exc)
            print(case,record,flush=True)
        require(digest(exe)==xe and digest(lib)==lb,"paired input bytes changed")
        report["ok"]=all(e["ok"] for e in report["cases"].values())
    finally:
        if environment is None: del os.environ["RUNE_BRIDGE_LIB_PATH"]
        else: os.environ["RUNE_BRIDGE_LIB_PATH"]=environment
        (out/"report.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
    require(report["ok"],"at least one strict native Wave 2 case failed; see report")


if __name__=="__main__":
    main()
