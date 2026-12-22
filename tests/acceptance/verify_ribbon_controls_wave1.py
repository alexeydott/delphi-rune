"""Independent typed Wave-1 black-box check against an exact built Ribbon DLL/SO.

Use verify_mfc_ribbon_pascal.py --bridge for the 19 real occurrences in all
four licensed fixtures, and gui_ribbon_controls_win64.py for real input.
This runner adds adversarial *ordinary invalid author values*, not input
injection. It never simulates user events through a fake event export.
"""
from __future__ import annotations

import argparse
import ctypes as C
import json
import os
from pathlib import Path
import struct
import zlib

from verify_mfc_ribbon_pascal import Bridge, require, sha


RIBBON_H, PAGE_H = 132, 218
TARGET = b"Tools"
MIN_I32, MAX_I32 = -(2**31), 2**31-1
CALLBACK = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p, C.c_char_p, C.c_char_p)

VALID = f'''<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
 <tab id="main" label="Controls" keytip="C"><group id="fields" label="Acting controls">
  <label id="caption" label="Original label" tooltip="Text, not a command"/>
  <labelControl id="label_alias" label="Office XML spelling"/>
  <slider id="signed" label="Signed slider" min="-11" max="10" step="4" value="-3"
          zoomButtons="true" tag="range_original" tooltip="Adjust level"
          onAction="CommitValue" onPreview="PreviewValue" getValue="ResolveLevel"/>
  <slider id="extreme" label="Full Int32" min="{MIN_I32}" max="{MAX_I32}"
          step="{MAX_I32}" value="{MAX_I32-1}" onAction="CommitExtreme"/>
  <slider id="defaults" label="Default range"/>
  <progress id="amount" label="Completed" min="-20" max="20" value="-3"
            getValue="ReadAmount" getIndeterminate="ReadAmountMode"/>
  <progress id="busy" label="Working" indeterminate="true"/>
  <hyperlink id="link" label="Open link" href="notepad" tag="link_original"
             onAction="OwnerOpenLink" tooltip="Only the owner decides"/>
  <menu id="file" label="File"><labelControl id="nested_label" label="Nested File instruction"/>
   <button id="nested_button" label="Existing command" onAction="ExistingCommand"/></menu>
 </group></tab>
 <tab id="inactive" label="Other" keytip="O"><group id="other" label="Hidden work candidate">
  <progress id="away" label="Inactive progress" indeterminate="true"/>
 </group></tab>
</tabs></ribbon></customUI>'''.encode()


def packet(value):
    return json.dumps(value,ensure_ascii=False,separators=(",",":")).encode("utf-8")


def tree(width):
    return packet(dict(kind="form",name="Wave1",w=width,h=PAGE_H,fmx_layout=True,children=[
        dict(kind="ribbon",name="Tools",align="top",x=0,y=0,w=width,h=RIBBON_H),
        dict(kind="label",name="UnrelatedPage",text="Unchanged page outside Ribbon",x=10,y=156,w=218,h=36),
    ]))


def bad_xml(element):
    return ('<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui">'
            '<ribbon><tabs><tab id="other"><group id="g">'+element+
            '</group></tab></tabs></ribbon></customUI>').encode()


def compact(control,*keys):
    return tuple(control[k] for k in keys)


def ok(code,situation):
    require(code==0,f"{situation}: code {code}")


def paeth(a,b,c):
    v=a+b-c
    da,db,dc=abs(v-a),abs(v-b),abs(v-c)
    return a if da<=db and da<=dc else b if db<=dc else c


def png_pixels(path):
    # The bridge's raster snapshot is a normal non-interlaced RGB(A) PNG.
    # No Pillow/third-party dependency in the cross-platform acceptance gate.
    raw=path.read_bytes()
    require(raw.startswith(b"\x89PNG\r\n\x1a\n"),"not a PNG")
    pos=8
    data=[]
    width=height=bpp=0
    while pos+12 <= len(raw):
        n=struct.unpack_from(">I",raw,pos)[0]
        ch=raw[pos+4:pos+8]
        payload=raw[pos+8:pos+8+n]
        pos+=12+n
        if ch==b"IHDR":
            width,height,bits,color,compression,filtering,interlaced=struct.unpack(">IIBBBBB",payload)
            require(bits==8 and color in (2,6) and compression==filtering==interlaced==0,"unexpected bridge PNG format")
            bpp=3 if color==2 else 4
        if ch==b"IDAT":
            data.append(payload)
        if ch==b"IEND":
            break
    require(0<width<=1600 and height==PAGE_H and bpp>0,"unexpected bridge PNG dimensions")
    stream=zlib.decompress(b"".join(data))
    row_len=bpp*width
    require(len(stream)==(row_len+1)*height,"invalid PNG row lengths")
    rows=[]
    previous=bytes(row_len)
    for i in range(height):
        offset=i*(row_len+1)
        op=stream[offset]
        out=bytearray(stream[offset+1:offset+1+row_len])
        require(op<=4,"invalid PNG row filter")
        if op:
            for j in range(row_len):
                a=out[j-bpp] if j>=bpp else 0
                b=previous[j]
                c=previous[j-bpp] if j>=bpp else 0
                predict=(a if op==1 else b if op==2 else (a+b)//2 if op==3 else paeth(a,b,c))
                out[j]=(out[j]+predict)&255
        previous=bytes(out)
        rows.append(previous)
    return width,rows,sha(raw)


def run(bridge, out):
    callbacks=[]
    set_theme=bridge.dll.rune_bridge_set_theme_v1
    get_theme=bridge.dll.rune_bridge_get_theme_v1
    set_theme.argtypes=[C.c_void_p,C.c_uint32]
    get_theme.argtypes=[C.c_void_p,*([C.POINTER(C.c_uint32)]*3)]
    set_theme.restype=get_theme.restype=C.c_int

    def theme(h, value):
        ok(set_theme(h,value),"choose explicit light/dark theme")
        request,effective,source=(C.c_uint32() for _ in range(3))
        ok(get_theme(h,C.byref(request),C.byref(effective),C.byref(source)),"read coherent theme")
        require((request.value,effective.value,source.value)==(value,value,0),
                "explicit theme was ignored or leaked across hosts")

    @CALLBACK
    def callback(_context,name,kind,payload):
        callbacks.append((name,kind,payload))

    def host_new(w):
        h=bridge.create(C.cast(callback,C.c_void_p),None)
        require(h,"create a disposable Ribbon host")
        try:
            theme(h,2)
            ok(bridge.tree(h,tree(w)),"load authored tree")
            ok(bridge.load(h,TARGET,VALID),"load all typed Wave-1 XML")
            return h
        except BaseException:
            bridge.destroy(h)
            raise

    def snapshot(h):
        return bridge.state(h,TARGET)

    def update(h,changes,old=None):
        state=snapshot(h) if old is None else old
        return bridge.patch(h,TARGET,packet(dict(generation=state["generation"],revision=state["revision"],controls=changes)))

    draws={}
    if out is not None:
        out.mkdir(parents=False,exist_ok=False)
        bridge.dll.rune_bridge_render_headless_png.argtypes=[C.c_void_p,C.c_uint32,C.c_uint32,C.c_char_p]
        bridge.dll.rune_bridge_render_headless_png.restype=C.c_int

    def render(h,w,name):
        if out is None:
            return None
        path=(out/(name+".png")).resolve()
        ok(bridge.dll.rune_bridge_render_headless_png(h,w,PAGE_H,str(path).encode("utf-8")),"render "+name)
        actual,rows,digest=png_pixels(path)
        require(actual==w,"headless dimensions changed")
        draws[name]=dict(width=w,logical_ribbon_height=RIBBON_H,sha256=digest)
        return rows

    themes={}
    def theme_pair(h,w,label,dark_rows):
        before=snapshot(h)
        theme(h,1)
        light_rows=render(h,w,label+"-light")
        require(snapshot(h)==before,"Light policy changed the authored document")
        theme(h,2)
        dark_again=render(h,w,label+"-dark-restored")
        require(snapshot(h)==before,"restoring Dark changed the authored document")
        if dark_rows is not None:
            require(dark_again==dark_rows,"Dark pixels did not return after transient Light policy")
            bpp=len(dark_rows[0])//w
            changed=sum(
                a[i:i+bpp]!=b[i:i+bpp]
                for a,b in zip(dark_rows[32:110],light_rows[32:110])
                for i in range(0,len(a),bpp)
            )
            require(changed>w*10,"light/dark switch did not recolor the Ribbon control band")
            themes[label]=dict(width=w,control_band_changed_pixels=changed)
        else:
            themes[label]=dict(width=w,model_and_revisions_preserved=True)

    negatives=[]
    h=host_new(920)
    try:
        start=snapshot(h); a=start["controls"]
        require([a[x]["kind"] for x in ("caption","label_alias","nested_label")] == ["label"]*3,
                "passive Label vs Office labelControl or nested File label mismatch")
        require(compact(a["signed"],"min","max","step","value","zoom_buttons","on_preview","get_value","tooltip")
                ==(-11,10,4,-3,True,"PreviewValue","ResolveLevel","Adjust level"),
                f"slider state/provider metadata not round-tripped: {a['signed']!r}")
        require(compact(a["defaults"],"min","max","step","value","zoom_buttons")== (0,100,1,0,False),
                "default typed slider range wrong")
        require(compact(a["extreme"],"min","max","step","value") == (MIN_I32,MAX_I32,MAX_I32,MAX_I32-1),
                "initial full Int32 arithmetic/last interval invalid")
        require(compact(a["amount"],"min","max","value","indeterminate","get_value","get_indeterminate")
                ==(-20,20,-3,False,"ReadAmount","ReadAmountMode"),"progress provider/mode wrong")
        require(compact(a["busy"],"min","max","value","indeterminate")== (0,100,0,True), "busy progress defaults")
        require(a["link"]["href"]=="notepad" and a["link"]["on_action"]=="OwnerOpenLink",
                "inert hyperlink metadata or binding changed")
        before_image=render(h,920,"01-wave1-wide-before")

        ok(update(h,[dict(id="signed",value=-3)]),"idempotent owner assignment")
        require(snapshot(h)==start,"no-op owner assignment changed revision/model")
        ok(update(h,[dict(id="caption",label="Изменённая подпись",tooltip="Пассивная подсказка"),
                     dict(id="signed",min=2,max=18,step=5,value=18,zoom_buttons=False,tooltip="Updated slider"),
                     dict(id="extreme",value=MAX_I32),dict(id="amount",value=16),dict(id="busy",visible=False),
                     dict(id="link",href="mailto:owner@example.invalid",enabled=False)]),"atomic typed owner batch")
        changed=snapshot(h); c=changed["controls"]
        require(changed["revision"]==start["revision"]+1 and changed["generation"]==start["generation"],
                "a valid typed batch must commit exactly one owner revision")
        require(compact(c["signed"],"min","max","step","value","zoom_buttons","tooltip")==(2,18,5,18,False,"Updated slider"),
                "owner min/max tuple or short final endpoint lost")
        require(compact(c["amount"],"value","indeterminate")== (16,False)
                and compact(c["link"],"href","enabled")== ("mailto:owner@example.invalid",False)
                and compact(c["caption"],"label","tooltip")== ("Изменённая подпись","Пассивная подсказка"),
                "owner batch not applied to each typed kind")
        require(c["extreme"]["value"]==MAX_I32,"signed Int32 max endpoint rejected/truncated")

        after_image=render(h,920,"02-wave1-wide-after-owner-patch")
        if before_image is not None:
            require(before_image[:RIBBON_H]!=after_image[:RIBBON_H],"typed owner update did not paint")
            require(before_image[RIBBON_H:]==after_image[RIBBON_H:],"typed owner update leaked outside the Ribbon")
        require(update(h,[dict(id="signed",value=7)],old=start)==2 and snapshot(h)==changed,
                "stale typed owner patch applied")
        negatives.append("stale revision")

        wrong=[
            ("off-lattice owner value",dict(id="signed",value=3)),
            ("zero slider step",dict(id="signed",step=0)),
            ("negative slider step",dict(id="signed",step=-1)),
            ("invalid endpoint ordering",dict(id="signed",min=19,max=18,value=18)),
            ("fractional owner value",dict(id="signed",value=7.5)),
            ("owner value outside range",dict(id="signed",value=19)),
            ("owner value overflowing i32",dict(id="extreme",value=MAX_I32+1)),
            ("indeterminate on slider",dict(id="signed",indeterminate=True)),
            ("slider step on Progress",dict(id="amount",step=4)),
            ("passive label cannot accept value",dict(id="caption",value=1)),
            ("href on non-link",dict(id="amount",href="notepad")),
            ("empty hyperlink target",dict(id="link",href=" ")),
            ("tooltip exceeding text bound",dict(id="signed",tooltip="界"*683)),
        ]
        for label, bad in wrong:
            valid_sibling=dict(id="defaults",value=66,tooltip="Must not leak")
            rc=update(h,[valid_sibling,bad])
            require(rc<0 and snapshot(h)==changed,f"{label}: bad batch not atomic, code {rc}")
            negatives.append(label)
        wrong_xml=[
            ("static label onAction",'<label id="x" onAction="Bad"/>'),
            ("display-only progress onPreview",'<progress id="x" onPreview="Bad"/>'),
            ("XML slider outside Int32",f'<slider id="x" min="{MIN_I32-1}"/>'),
            ("XML slider step mismatch",'<slider id="x" min="-9" max="6" step="4" value="-2"/>'),
            ("XML progress inverted interval",'<progress id="x" min="2" max="2"/>'),
            ("XML malformed bool",'<progress id="x" indeterminate="unknown"/>'),
            ("XML link without href",'<hyperlink id="x" label="Missing"/>'),
            ("XML link with empty href",'<hyperlink id="x" href=" "/>'),
        ]
        for label, node in wrong_xml:
            rc=bridge.load(h,TARGET,bad_xml(node))
            require(rc<0 and snapshot(h)==changed,f"{label}: malformed import replaced the existing design, code {rc}")
            negatives.append(label)
        actual=render(h,920,"03-wave1-after-rejections")
        if actual is not None:
            require(actual==after_image,"bad author operation affected live headless pixels")
        theme_pair(h,920,"03b-wave1-wide-theme",actual)

        ok(update(h,[dict(id="signed",visible=False,enabled=False),dict(id="busy",visible=False),dict(id="amount",indeterminate=True)]),
           "typed hidden/disabled owner changes")
        hidden=snapshot(h)["controls"]
        require(compact(hidden["signed"],"visible","enabled","value")== (False,False,18)
                and compact(hidden["busy"],"visible","indeterminate")== (False,True)
                and compact(hidden["amount"],"value","indeterminate")== (16,True),
                "hide erased typed owner state")
        restored=render(h,920,"04-wave1-hidden-controls")
        if restored is not None:
            require(restored[RIBBON_H:]==after_image[RIBBON_H:],"visibility-only patch affected page")

        stale=snapshot(h)
        ok(bridge.load(h,TARGET,VALID),"fresh generation reimport")
        require(snapshot(h)["generation"]!=stale["generation"],"generation not replaced on Ribbon import")
        require(update(h,[dict(id="signed",value=5)],old=stale)==2,"old typed generation not rejected")
        negatives.append("stale generation")
    finally:
        bridge.destroy(h)

    if out is not None:
        h=host_new(300)
        try:
            ok(update(h,[dict(id="busy",visible=False)]),"freeze determinate-only narrow theme fixture")
            narrow=render(h,300,"05-wave1-narrow")
            theme_pair(h,300,"05b-wave1-narrow-theme",narrow)
        finally:
            bridge.destroy(h)
    require(not callbacks,"owner routes unexpectedly emitted real-user callbacks")
    return dict(ok=True,dll_sha256=bridge.sha256,rejected=negatives,owner_event_count=len(callbacks),draws=draws,themes=themes,
                scope="Public exact Ribbon ABI plus optional 96-logical headless output; native input/motion are separate gates.")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,default=os.environ.get("RUNE_BRIDGE_LIB_PATH") or None,
                        required=not bool(os.environ.get("RUNE_BRIDGE_LIB_PATH")))
    parser.add_argument("--bridge-sha256",help="exact paired library from the candidate build receipt")
    parser.add_argument("--headless-out",type=Path,help="new directory for actual optional PNG/receipt evidence")
    args=parser.parse_args()
    bridge=Bridge(args.bridge)
    if args.bridge_sha256:
        require(bridge.sha256==args.bridge_sha256.lower(),"wrong paired Ribbon library")
    result=run(bridge,args.headless_out.resolve() if args.headless_out is not None else None)
    require(sha(bridge.path.read_bytes())==bridge.sha256,"paired Ribbon library changed during gate")
    if args.headless_out is not None:
        (args.headless_out/"receipt.json").write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding="utf-8")
    print(json.dumps(result,ensure_ascii=False))


if __name__=="__main__":
    main()
