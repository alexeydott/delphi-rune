"""Independent portable Wave4 C ABI and headless geometry checks.

Uses the external public v1 ABI; no test-only event injection, runtime internals,
model monkeypatch, or calls to open a URL. Native input is a separate suite.
"""
from __future__ import annotations

import argparse
import ctypes as C
from copy import deepcopy
import hashlib
import json
from pathlib import Path

from visual_probe import Frame, require
from verify_mfc_ribbon_pascal import Bridge as RibbonAbi

OK, STALE = 0, 2
BAD_ARGUMENT, BAD_UTF8, INVALID_SCHEMA, UNKNOWN_CONTROL, OUT_OF_RANGE, BUFFER_SHORT = -1,-2,-3,-5,-6,-8
SIZE = 920, 580
CB = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p, C.c_char_p, C.c_char_p)


def packet(value):
    return json.dumps(value,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode("utf-8")


def sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file,"sha256").hexdigest()


def part(key, label=None, *, enabled=True, visible=True):
    return dict(key=key,label=label or key,enabled=enabled,visible=visible)


def section(key, child, *, label=None, expanded=False, enabled=True, visible=True):
    return dict(part(key,label,enabled=enabled,visible=visible),child=child,expanded=expanded)


def ordinary(name, kind, x=10,y=10,w=130,h=30, **fields):
    return dict(name=name,kind=kind,x=x,y=y,w=w,h=h,**fields)


def widget(name, ty, x, y, w, h, fields=None, children=None):
    value=ordinary(name,"widget",x,y,w,h,widget=dict(type=ty,**(fields or {})))
    if children is not None:
        value["children"]=children
    return value


def fixture():
    # Keep every descriptor mounted in one deterministic scene but stop the
    # nonessential loops in headless mode. The true lifecycle case is native.
    def cell(ident,ty,x,y,w,h,children=None,**fields):
        return widget(ident,ty,x,y,w,h,fields,children)
    child=lambda name,text:ordinary(name,"edit",8,8,138,29,text=text)
    sections=[
        section("a","SectionAlpha",label="Same section",expanded=True),
        section("b","SectionBeta",label="Same section"),
        section("sealed","SectionSealed",label="Locked section",enabled=False),
    ]
    options=[part("a","Same name"),part("b","Same name"),part("sealed",enabled=False),
             part("concealed",visible=False)]
    cells=[
        cell("Link","link",12,14,152,34,label="Проверка ссылки",href="https://example.invalid/wave4"),
        cell("Badge","badge",190,14,120,34,label="Готово",tone="success"),
        cell("Divider","divider",334,14,78,40,orientation="horizontal"),
        cell("Card","card",431,8,215,96,title="Proof card",description="Owner text",
             children=[child("CardInput","keeps its own UI state")]),
        cell("Accordion","accordion",12,116,300,173,label="Stable accordion",multiple=False,
             sections=sections,children=[child("SectionAlpha","alpha"),child("SectionBeta","beta"),
                                         child("SectionSealed","locked")]),
        cell("Segment","segmented",338,116,296,44,label="Stable segments",options=options,selected="a"),
        cell("Spinner","spinner",660,16,50,53,label="Spinner stopped",running=False),
        cell("Loader","loader",727,16,52,53,label="Loader stopped",running=False),
        cell("Skeleton","skeleton",801,12,105,62,lines=3,running=False),
        cell("Ring","progress_circle",665,122,92,92,label="Circular result",value=0.25),
        cell("Range","date_range",12,326,248,48,label="Civil date interval",
             start="2024-02-29",end="2024-03-01",min="2024-02-28",max="2024-03-02"),
        cell("Time","time",281,326,184,48,label="Civil time",value="13:14:15"),
        cell("When","date_time",490,326,300,48,label="Civil timestamp",value="2024-02-29T13:14:15"),
        cell("Hover","hover_card",13,426,205,48,label="Preview trigger",title="Informational preview",
             body="No remote resources",children=[ordinary("HoverText","label",8,8,160,20,text="Real preview")]),
        cell("Drawer","drawer",267,426,206,48,label="Side panel trigger",title="Drawer body",
             edge="right",children=[child("DrawerEdit","preserves draft")]),
        cell("Sheet","sheet",514,426,206,48,label="Bottom panel trigger",title="Sheet body",
             children=[ordinary("SheetSave","button",8,8,180,30,text="Owner sheet action")]),
        ordinary("Legacy","edit",16,508,260,32,text="Unchanged legacy owner"),
    ]
    return dict(name="Root",kind="form",w=SIZE[0],h=SIZE[1],children=cells)


class Host:
    def __init__(self, path, evidence):
        self.path=path
        self.lib=C.CDLL(str(path))
        self.evidence=evidence
        self.notices=[]
        self.cb=CB(self.collect)
        self.create=self.bind("rune_host_create",C.c_void_p,CB,C.c_void_p)
        self.destroy=self.bind("rune_host_destroy",C.c_int32,C.c_void_p)
        self.load=self.bind("rune_bridge_load_tree",C.c_int,C.c_void_p,C.c_char_p)
        self.get=self.bind("rune_bridge_control_get_v1",C.c_int,C.c_void_p,C.c_char_p,
                           C.c_void_p,C.c_uint32,C.POINTER(C.c_uint32))
        self.update=self.bind("rune_bridge_control_patch_v1",C.c_int,C.c_void_p,C.c_char_p,C.c_char_p)
        self.render=self.bind("rune_bridge_render_headless_png",C.c_int,C.c_void_p,
                              C.c_uint32,C.c_uint32,C.c_char_p)
        self.theme=self.bind("rune_bridge_set_theme_v1",C.c_int,C.c_void_p,C.c_uint32)
        self.visibility=self.bind("rune_bridge_patch_visibility",C.c_int,C.c_void_p,C.c_char_p)
        self.enable=self.bind("rune_bridge_set_enabled",C.c_int,C.c_void_p,C.c_char_p,C.c_uint32)
        self.h=None

    def bind(self,name,restype,*argtypes):
        try:
            fn=getattr(self.lib,name)
        except AttributeError as ex:
            raise RuntimeError(f"mandatory Wave4 C export {name} is absent on pinned candidate") from ex
        fn.restype,fn.argtypes=restype,argtypes
        return fn

    def collect(self,ctx,name,kind,payload):
        # C callback is synchronous externally, copied before returning the
        # pointer to its owner. No calling back into a worker from this hook.
        self.notices.append((name,kind,payload))

    def __enter__(self):
        self.h=self.create(self.cb,None)
        require(bool(self.h),"fixture host creation failed")
        return self

    def __exit__(self,*_):
        if self.h:
            require(self.destroy(self.h) == OK, "idle host was not consumed")
            self.h=None

    def state(self,name,*,buffer_test=False):
        ident=name.encode("utf-8")
        count=C.c_uint32()
        require(self.get(self.h,ident,None,0,C.byref(count))==OK,f"could not measure {name}")
        require(1<count.value<=16*1024*1024,f"unreasonable control snapshot size for {name}: {count.value}")
        if buffer_test:
            short=C.create_string_buffer(b"X"*32,32)
            expected=short.raw
            short_size=C.c_uint32(0)
            rc=self.get(self.h,ident,short,7,C.byref(short_size))
            require(rc==BUFFER_SHORT and short.raw==expected and short_size.value==count.value,
                    "short buffer mutated or required size disagrees")
        need=count.value
        buf=C.create_string_buffer(b"Z"*(need+8),need+8)
        require(self.get(self.h,ident,buf,need,C.byref(count))==OK and count.value==need,
                f"inconsistent stable GET for {name}")
        raw=buf.raw
        require(raw[need-1:]==b"\0"+b"Z"*8 and b"\0" not in raw[:need-1],
                f"snapshot NUL/guard violated for {name}")
        value=json.loads(raw[:need-1].decode("utf-8"))
        require(set(value)=={"version","id","generation","revision","widget"} and
                value["version"]==1 and value["id"]==name and type(value["generation"]) is int and
                type(value["revision"]) is int and min(value["generation"],value["revision"])>=1,
                f"incorrect typed reference: {value!r}")
        return value

    def patch_bytes(self,name,data):
        return self.update(self.h,name.encode("utf-8"),data)

    def image(self,name):
        output=self.evidence/(name+".png")
        require(not output.exists(),f"headless target already exists: {name}")
        rc=self.render(self.h,*SIZE,str(output).encode("utf-8"))
        require(rc==OK,f"headless normal scene render returned {rc}: {name}")
        return Frame(output,SIZE)


def edit_packet(state, changes):
    return packet(dict(generation=state["generation"],revision=state["revision"],set=changes))


def run(host, report):
    source=fixture()
    info={node["name"]:node["widget"]["type"] for node in source["children"] if "widget" in node}
    refused=report["refusals"]=[]
    changed=report["state_checks"]=[]
    initial=host.load(host.h,packet(source))
    require(initial==OK,f"full normal 16-control tree rejected: {initial}")
    states={name:host.state(name,buffer_test=(name=="Link")) for name in info}
    report["widgets"]=info
    require(all(v["widget"]["type"]==info[name] and v["revision"]==1 for name,v in states.items())
            and len({v["generation"] for v in states.values()})==1,"tree generation / new revisions differ")
    require(states["Link"]["widget"]["label"]=="Проверка ссылки","UTF-8 round trip changed label")
    received=C.c_uint32(9)
    for name in ("Legacy","Absent"):
        result=host.get(host.h,name.encode(),None,0,C.byref(received))
        require(result==UNKNOWN_CONTROL and received.value==0,f"GET wrongly accepted {name}: {result}")
        refused.append({"case":f"get-{name}","status":result})
    bad=C.c_uint32()
    for caption,args in (("null-with-capacity",(None,1,C.byref(bad))),
                         ("missing-required",(None,0,None))):
        result=host.get(host.h,b"Link",*args)
        require(result==BAD_ARGUMENT,f"invalid GET contract {caption}: {result}")
        refused.append({"case":caption,"status":result})

    def eq_fields(snapshot,expected,note):
        payload=snapshot["widget"]
        require(all(payload.get(k)==v for k,v in expected.items()),f"wrong snapshot for {note}: {payload!r}")

    def apply(name, changes, note, *, noop=False, expected=None):
        arr=host.state(name)
        other=host.state("Link") if name!="Link" else host.state("Badge")
        rc=host.patch_bytes(name,edit_packet(arr,changes))
        require(rc==OK,f"{note}: expected success, actual {rc} ({changes!r})")
        newer=host.state(name)
        require(newer["generation"]==arr["generation"] and
                newer["revision"]==arr["revision"]+(0 if noop else 1),f"revision wrong for {note}")
        eq_fields(newer,changes if expected is None else expected,note)
        other_name="Link" if name!="Link" else "Badge"
        require(host.state(other_name)==other,f"{note} disturbed unrelated control")
        if noop:
            require(newer==arr,f"{note} mutated an empty or identical owner patch")
        changed.append({"case":note,"id":name,"revision":newer["revision"]})
        return newer

    def error(name, changes, reason, status=INVALID_SCHEMA, *, data=None):
        arr=host.state(name)
        rc=host.patch_bytes(name,edit_packet(arr,changes) if data is None else data)
        require(rc==status,f"{reason}: unexpected code {rc}, expected {status}")
        require(host.state(name)==arr,f"{reason}: failed update touched {name}")
        refused.append({"case":reason,"id":name,"status":rc})

    apply("Link",{},"empty-patch-noop",noop=True)
    apply("Link",{"label":"Проверка ссылки"},"unicode-same-noop",noop=True)
    prev=host.state("Link")
    # Prefer reserved domain: no meaningful navigation even if a consumer
    # misuses it later. The fixture never presses a Link over the C ABI.
    apply("Link",{"href":"https://example.invalid/next"},"inert-link-metadata")
    error("Link",{},"old-target-revision",STALE,data=edit_packet(prev,{"label":"discarded stale"}))
    for label, payload in (
        ("type-in-set",{"type":"badge"}),("move-via-set",{"x":52}),
        ("inline-child-in-set",{"children":[]}),("rename-via-set",{"name":"alien"}),
        ("empty-href",{"href":""}),("nul-in-label",{"label":"bad\0data"}),
    ):
        error("Link",payload,label)
    error("Link",{"label":"before\u2028after"},"line-separator-in-single-line-label")
    error("Link",{"label":"Ж"*2049},"UTF8-bytes-not-visible-character-budget",OUT_OF_RANGE)
    apply("Badge",{"tone":"warning"},"badge-tone-change")
    error("Badge",{"tone":"unknown"},"unsupported-tone")
    apply("Divider",{"orientation":"vertical"},"vertical-divider")
    error("Divider",{"orientation":"diagonal"},"invalid-axis")
    apply("Card",{"description":"Поле владельца","accent":"#327DBB"},"card-metadata")
    error("Card",{"description":"must rollback","accent":"not a color"},"whole-card-patch-atomic")
    apply("Spinner",{"running":True},"spinner-can-run")
    apply("Spinner",{"running":False},"spinner-can-stop")
    apply("Loader",{"running":True},"loader-can-run")
    apply("Loader",{"running":False},"loader-can-stop")
    error("Skeleton",{"lines":0},"zero-skeleton-lines")
    error("Skeleton",{"lines":4097},"skeleton-budget",OUT_OF_RANGE)
    error("Skeleton",{"circle":True},"multi-line-circle-rejected")
    apply("Skeleton",{"lines":1,"circle":True},"circle-tuple-committed-together")
    error("Ring",{"value":1.01},"progress-over-one")
    error("Ring",{"value":-0.01},"progress-negative")
    error("Ring",{"value":"0.5"},"progress-is-number")
    value=host.state("Ring")
    error("Ring",{},"non-finite-progress",data=edit_packet(value,{"value":0}).replace(b'0}',b'1e400}'))

    seg=host.state("Segment")["widget"]["options"]
    apply("Segment",{"options":list(reversed(seg))},"reorder-segments-retain-identity")
    require(host.state("Segment")["widget"]["selected"]=="a","reorder borrowed selected index")
    apply("Segment",{"selected":"b"},"same-caption-different-id")
    for key in ("sealed","concealed","missing"):
        error("Segment",{"selected":key},f"ineligible-option-{key}")
    error("Segment",{"options":seg+[part("a","duplicate key")]},"duplicate-option-key")
    error("Segment",{"options":[part("p"+str(i)) for i in range(4097)],"selected":None},
          "segment-resource-budget",OUT_OF_RANGE)

    acc=host.state("Accordion")["widget"]["sections"]
    apply("Accordion",{"sections":list(reversed(acc))},"reorder-sections-preserve-child-and-expanded")
    error("Accordion",{"sections":acc[:-1]},"unbound-direct-child")
    error("Accordion",{"sections":[dict(acc[0],child="SectionBeta"),*acc[1:]]},"duplicate-bound-child")
    error("Accordion",{"sections":[acc[0],dict(acc[1],expanded=True),acc[2]]},"two-in-single-mode")
    error("Accordion",{"sections":[dict(acc[0],visible=False),*acc[1:]]},"hidden-expanded-section")
    disabled=[dict(acc[0],expanded=False),acc[1],dict(acc[2],expanded=True)]
    apply("Accordion",{"sections":disabled},"owner-can-expand-inert-disabled-section")
    all_open=[dict(acc[0],expanded=True),dict(acc[1],expanded=True),acc[2]]
    apply("Accordion",{"sections":all_open,"multiple":True},"multi-mode-tuple-transaction")
    error("Accordion",{"multiple":False},"toggle-to-invalid-single-mode-rollback")



    # Inclusive bounds; other than intentionally rejected owner input no
    # calendar anchor or user event is synthesized by this test.
    apply("Range",{"start":"2024-02-28","end":"2024-03-02"},"inclusive-range-limits")
    error("Range",{"start":"2024-02-27"},"range-below-min")
    error("Range",{"end":"2024-03-03"},"range-above-max")
    error("Range",{"start":"2024-03-02","end":"2024-02-29"},"reversed-owner-range")
    error("Range",{"min":"2024-03-03","max":"2024-03-01"},"reversed-owner-bounds")
    apply("Range",{"start":"2024-02-29","end":"2024-02-29"},"same-day-leap-range")
    error("Range",{"end":None},"partial-null-field")
    apply("Range",{"start":None,"end":None},"clear-range-together")
    apply("Range",{"start":None,"end":None},"same-empty-range-noop",noop=True)
    error("Range",{"start":"2024-02-29"},"incomplete-range-from-empty")
    apply("Range",{"min":None,"max":None},"remove-both-bounds")
    for day in ("1900-02-29","2023-02-29","2024-04-31","0000-01-01","2024-2-29",
                "2024-02-29Z","2024-02-29T00:00:00"):
        error("Range",{"start":day,"end":day},f"non-canonical-day-{day}")
    apply("Range",{"start":"2000-02-29","end":"2000-02-29"},"divisible-by-400-is-leap")
    apply("Range",{"start":"0001-01-01","end":"9999-12-31"},"civil-year-extremes")

    apply("Time",{"value":"00:00:00"},"time-start-of-day")
    apply("Time",{"value":"23:59:59"},"time-end-of-day")
    for text in ("24:00:00","23:59:60","0:00:00","00:00","00:00:00Z","00:00:00+03:00",
                 "00:00:00.1"," 00:00:00","12:00:00 PM"):
        error("Time",{"value":text},f"non-canonical-time-{text}")
    apply("Time",{"min":"01:02:03","max":"16:20:30","value":"16:20:30"},"time-boundary-tuple")
    error("Time",{"value":"16:20:31"},"time-above-inclusive-max")
    error("Time",{"min":"13:14:15","max":"12:13:14"},"time-reversed-limits")
    error("Time",{"min":"01:02:03","max":"15:00:00"},"new-limit-excludes-committed-time")
    apply("Time",{"value":None},"clear-time")
    apply("Time",{"value":None},"same-empty-time-noop",noop=True)

    for value in ("2024-02-29 13:15:16","2024-02-29T13:15","2024-02-29T13:15:16Z",
                  "2024-02-29T13:15:16+03:00","2024-02-29T13:15:16.999",
                  "2023-02-29T13:15:16","2024-02-29T24:00:00"):
        error("When",{"value":value},f"non-canonical-datetime-{value}")
    apply("When",{"value":"2026-03-29T02:30:00"},"civil-time-in-a-typical-DST-gap-is-unchanged")
    apply("When",{"min":"2024-02-28T15:00:00","max":"2024-02-29T13:00:00",
                  "value":"2024-02-29T13:00:00"},"datetime-cross-day-bounded-transaction")
    error("When",{"value":"2024-02-29T13:00:01"},"datetime-one-second-after-max")
    apply("When",{"value":None},"clear-datetime")

    for name in ("Hover","Drawer","Sheet"):
        apply(name,{"open":True},f"owner-{name}-open-quiet")
        apply(name,{"open":True},f"repeat-owner-{name}-open-quiet",noop=True)
        apply(name,{"open":False},f"owner-{name}-close-quiet")
    active=apply("Drawer",{"open":True},"open-drawer-for-competitor-check")
    error("Sheet",{"open":True},"second-modal-must-not-open",STALE)
    error("Hover",{"open":True},"hover-cannot-replace-modal",STALE)
    require(host.state("Drawer")==active,"failed competing open retired the real owner")
    require(host.visibility(host.h,packet([dict(name="Drawer",visible=False)]))==OK,
            "could not retire modal by ordinary visibility")
    retired=host.state("Drawer")
    require(retired["widget"].get("open") is False and retired["revision"]==active["revision"]+1,
            "invisible owner kept modal active or retained old token")
    error("Drawer",{},"quiet-modal-retirement-rejects-old-revision",STALE,
          data=edit_packet(active,{"open":False}))
    require(host.visibility(host.h,packet([dict(name="Drawer",visible=True)]))==OK and
            host.state("Drawer")==retired,"showing an old owner silently reopened the drawer")
    apply("Sheet",{"open":True},"another-modal-after-quiet-retirement")
    apply("Sheet",{"open":False},"close-replacement-sheet")
    apply("Drawer",{"edge":"left"},"valid-other-drawer-edge")
    error("Drawer",{"edge":"top"},"drawer-is-side-not-top")
    error("Sheet",{"edge":"right"},"sheet-is-not-a-drawer")

    owner=host.state("Link")
    for label, payload in (
        ("missing-generation",packet(dict(revision=owner["revision"],set={}))),
        ("missing-revision",packet(dict(generation=owner["generation"],set={}))),
        ("null-set",packet(dict(generation=owner["generation"],revision=owner["revision"],set=None))),
        ("unknown-envelope-key",packet(dict(generation=owner["generation"],revision=owner["revision"],
                                           set={},other=True))),
        ("nonintegral-cas",packet(dict(generation=owner["generation"],revision=1.5,set={}))),
        ("negative-cas",packet(dict(generation=-1,revision=owner["revision"],set={}))),
        ("not-object",b"[]"),("truncated-json",b'{"generation":'),
    ):
        error("Link",{},label,data=payload)
    rc=host.patch_bytes("Absent",edit_packet(owner,{}))
    require(rc==UNKNOWN_CONTROL,f"absent stateful target accepted: {rc}")
    refused.append({"case":"owner-invalid-target", "status":rc})
    error("Link",{},"invalid-UTF8",BAD_UTF8,data=b"\xff")
    prefix=f'{{"generation":{owner["generation"]},"revision":{owner["revision"]},"set":'.encode()
    error("Link",{},"duplicate-set-object-member",data=prefix+b'{"label":"one","label":"two"}}')
    owner_seg=host.state("Segment")
    seg_prefix=f'{{"generation":{owner_seg["generation"]},"revision":{owner_seg["revision"]},"set":'.encode()
    error("Segment",{},"duplicate-replacement-entry-member",
          data=seg_prefix+b'{"options":[{"key":"a","label":"one","label":"two"}],"selected":"a"}}')

    stable={name:host.state(name) for name in info}
    def interactive_inside_hover(nodes):
        index=next(i for i,row in enumerate(nodes["children"]) if row["name"]=="Hover")
        nodes["children"][index]["children"]=[widget("NestedPreview","card",4,4,50,45,
            dict(title="An otherwise allowed card"),children=[
                ordinary("ForbiddenAction","button",5,5,120,30,text="Interactive child")])]
    for key,mutate in (
        ("interactive-grandchild-in-informational-hover",interactive_inside_hover),
        ("widget-descriptor-missing",lambda s:s["children"][0].pop("widget")),
        ("widget-descriptor-on-legacy",lambda s:s["children"][0].update(kind="label",text="mismatch")),
        ("unknown-widget-type",lambda s:s["children"][0]["widget"].update(type="invalid")),
        ("unknown-widget-field",lambda s:s["children"][0]["widget"].update(guess="invalid")),
        ("leaf-widget-with-children",lambda s:s["children"][0].update(children=[
            ordinary("InvalidChild","label",text="not an authorized Link child")])),
    ):
        attempt=deepcopy(source)
        mutate(attempt)
        rc=host.load(host.h,packet(attempt))
        require(rc==INVALID_SCHEMA,f"bad complete tree {key}: {rc}")
        require(all(host.state(name)==v for name,v in stable.items()),f"bad tree {key} replaced current state")
        refused.append({"case":key,"status":rc})

    require(host.visibility(host.h,packet([dict(name="Card",visible=False)]))==OK,"ordinary hide failed")
    require(host.enable(host.h,b"Link",0)==OK,"ordinary disable failed")
    require(host.state("Link")==stable["Link"] and host.state("Card")==stable["Card"],
            "generic disabled/hidden state reset an unrelated descriptor")
    require(host.visibility(host.h,packet([dict(name="Card",visible=True)]))==OK,"ordinary show failed")
    require(host.enable(host.h,b"Link",1)==OK,"ordinary enable failed")
    changed.append({"case":"old-generic-visibility-enabled-preserve-wave4-data"})

    # Install another real tree with the same stable ID. A stale token for
    # the previous owner cannot mutate it even when its revision numbers match.
    other=deepcopy(source)
    other["children"][0]["widget"]["label"]="Unrelated replacement tree"
    other["children"].append(ordinary("Tools","ribbon",0,0,SIZE[0],95))
    require(host.load(host.h,packet(other))==OK,"valid new mixed tree refused")
    latest=host.state("Link")
    require(latest["generation"]>owner["generation"] and latest["revision"]==1,
            "reload did not fence the old tree's references")
    error("Link",{},"old-tree-generation",STALE,data=edit_packet(owner,{"href":"https://example.invalid/old"}))
    apply("Link",{"href":"https://example.invalid/fresh"},"new-tree-recovery-update")

    # Use the established external v1 Ribbon API against the same FIFO/host.
    # An owner-initiated File out of scope must quietly retire the old drawer.
    # A refused open must not resurrect on File dismissal or affect either CAS.
    ribbon=RibbonAbi(host.path)
    target=b"Tools"
    xml=(b'<customUI><ribbon><tabs><tab id="home" label="Home"><group id="body" label="Tools">'
         b'<button id="work" label="Current work"/></group></tab></tabs><backstage id="file" '
         b'label="File"><page id="media" label="Media"><button id="copy" label="Copy"/>'
         b'</page></backstage></ribbon></customUI>')
    require(ribbon.load(host.h,target,xml)==OK,"could not load exact mixed scene Ribbon")
    def set_file(opened):
        s=ribbon.state(host.h,target)
        require(ribbon.patch(host.h,target,packet(dict(generation=s["generation"],
                revision=s["revision"],backstage=dict(open=opened))))==OK,"owner File command refused")
        after=ribbon.state(host.h,target)
        require(after["backstage"]["open"] is opened and after["revision"]==s["revision"]+1,
                "mixed File update not atomic")
        return after
    prior=apply("Drawer",{"open":True},"typed-before-legacy-file")
    current=set_file(True)
    post=host.state("Drawer")
    require(post["widget"]["open"] is False and post["revision"]==prior["revision"]+1,
            "owner File failed to quietly replace active Drawer")
    error("Drawer",{"open":True},"new-panel-cannot-open-behind-file",STALE)
    require(ribbon.state(host.h,target)==current,"refused typed open disturbed File")
    set_file(False)
    require(host.state("Drawer")==post,"closing File resurrected an old typed Drawer")
    error("Drawer",{},"prior-modal-token-retired-by-file",STALE,
          data=edit_packet(prior,{"open":True}))
    apply("Drawer",{"open":True},"fresh-typed-panel-after-file")
    apply("Drawer",{"open":False},"close-fresh-typed-panel")
    require(not host.notices,f"owner operations synthesized Delphi callbacks: {host.notices!r}")
    report["owner_events"]=len(host.notices)


def painted(host, report):
    # This uses public headless paint only, not a surrogate for native focus,
    # motion wake timing, modal geometry or keyboard states.
    evidence={}
    box=(665,122,757,214)
    legacy=(16,508,276,540)
    for mode, name in ((1,"light"),(2,"dark"),(0,"system")):
        require(host.theme(host.h,mode)==OK,f"could not select {name}")
        frames=[]
        for value,suffix in ((0.0,"empty"),(0.5,"half"),(1.0,"full")):
            snapshot=host.state("Ring")
            require(host.patch_bytes("Ring",edit_packet(snapshot,{"value":value}))==OK,
                    f"could not set {name}/{suffix} ring")
            frames.append(host.image(f"ring-{name}-{suffix}"))
        def delta(f,g):
            p,q=f.crop(box),g.crop(box)
            require(f.channels==g.channels and len(p)==len(q),"different paint geometry")
            return sum(p[i:i+f.channels]!=q[i:i+f.channels] for i in range(0,len(p),f.channels))
        d=[delta(frames[0],frames[1]),delta(frames[1],frames[2])]
        require(min(d)>16,f"visible circle did not change across fractions in {name}: {d}")
        require(all(f.crop(legacy)==frames[0].crop(legacy) for f in frames[1:]),
                f"circle state change repainted unrelated legacy edit in {name}")
        evidence[name]={"changed_ring_roi_pixels":d,"normal_legacy_edit_unchanged":True}
    require(not host.notices,"headless render or theme update emitted owner events")
    report["paint"]=evidence


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,required=True)
    parser.add_argument("--bridge-sha",required=True)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--abi-only",action="store_true",help="skip headless renderer, report only state validation")
    args=parser.parse_args()
    bridge=args.bridge.resolve(strict=True)
    h=sha(bridge)
    require(h==args.bridge_sha.lower(),"wrong pinned candidate data")
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    report={"bridge_sha256":h,"scope":"Portable public C ABI; no simulated native events.",
            "abi_only":args.abi_only,"ok":False}
    try:
        with Host(bridge,out) as host:
            run(host,report)
            if not args.abi_only:
                painted(host,report)
        report["ok"]=True
        print(f"PASS Wave4 {(len(report['widgets']))} descriptors, "
              f"{len(report['state_checks'])} state proofs, "
              f"{len(report['refusals'])} refusals, {report['owner_events']} echoes; "
              f"{'ABI only' if args.abi_only else 'three headless themes'}")
    except (AssertionError,RuntimeError,OSError) as exc:
        report["failure"]=str(exc)
        raise
    finally:
        (out/"receipt.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")


if __name__=="__main__":
    main()
