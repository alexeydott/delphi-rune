"""Independent Wave 3 C ABI state/validation. Real GUI input is a separate gate."""
from __future__ import annotations

import argparse
import ctypes as C
import json
from pathlib import Path
import struct
import zlib

from verify_mfc_ribbon_pascal import Bridge, require, sha


TARGET = b"Tools"
STALE = 2
CALLBACK = C.CFUNCTYPE(None, C.c_void_p, C.c_char_p, C.c_char_p, C.c_char_p)
SCENE = b'{"name":"Root","kind":"form","w":920,"h":540,"children":[{"name":"Tools","kind":"ribbon","w":920,"h":138}]}'
NS = 'http://schemas.microsoft.com/office/2009/07/customui'


def bitmap(color, width=8, height=8):
    """Create a real small RGBA PNG, not a surrogate for the decoder under test."""
    def chunk(kind,data):
        return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data))
    scan = (b"\0"+bytes(color)*width)*height
    return (b"\x89PNG\r\n\x1a\n"
            +chunk(b"IHDR",struct.pack(">IIBBBBB",width,height,8,6,0,0,0))
            +chunk(b"IDAT",zlib.compress(scan))+chunk(b"IEND",b""))


RED = bitmap((219,44,37,255))
BLUE = bitmap((19,80,209,255))
GREEN = bitmap((24,182,98,255))
XML = f'''<customUI xmlns="{NS}">
<ribbon>
 <qat id="quick" position="above" label="Shortcuts" onAction="OnQuick">
   <item id="quick_save" ref="save" pinned="true"/>
   <item id="quick_remote" ref="remote" pinned="false"/>
 </qat>
 <tabs>
  <tab id="home" label="Home" keytip="H"><group id="format" label="Format">
   <colorPalette id="paint" label="Accent paint" color="#112233" onAction="Paint"
      onPreview="PaintPreview" columns="3" itemWidth="25" itemHeight="24" defaultCommand="true"
      automaticLabel="Automatic ink" automaticColor="#0d173b" automaticTooltip="Use design ink"
      otherLabel="Custom ink" otherTooltip="Ask the owner" automaticTop="false" automaticBorder="true"
      noneLabel="No pigment" noneTooltip="Explicit lack of paint">
     <itemGroup id="warm" label="Warm colors"><item id="c_poppy" label="Poppy" color="#e22032"/>
      <item id="c_hidden" label="Hidden amber" color="#ff8100" visible="false"/>
      <item id="c_locked" label="Locked yellow" color="#f0ee12" enabled="false"/></itemGroup>
     <itemGroup id="cold" label="Cool colors"><item id="c_ocean" label="Ocean" color="#204dbe"/></itemGroup>
   </colorPalette>
   <gallery id="preview" label="Templates" selectedId="tile_red" onAction="ChooseTile" onPreview="HoverTile"
       columns="2" itemWidth="62" itemHeight="48" inline="true" resourceRef="sample:bitmap-no-bytes" menuResize="both">
      <itemGroup id="designs" label="Designs">
       <item id="tile_red" label="Same label" imagePng="{RED.hex()}"/>
       <item id="tile_blue" label="Same label" imagePng="{BLUE.hex()}"/>
       <item id="tile_repeat" label="Same real asset" imagePng="{RED.hex()}"/>
       <item id="tile_missing" label="Optional art unavailable" resourceRef="sample:missing"/>
       <item id="tile_locked" label="Locked" enabled="false"/>
      </itemGroup>
      <button id="template_help" label="Template help" onAction="TemplateHelp"/>
   </gallery>
   <undoList id="undo" label="Undo history" onAction="UndoBatch" onPreview="UndoPreview" defaultCommand="true">
     <item id="undo_a" label="Newest"/>
     <item id="undo_b" label="Second"/>
     <item id="undo_cutoff" label="Unavailable boundary" enabled="false"/>
     <item id="undo_c" label="Must not cross boundary"/>
   </undoList>
   <editBox id="notes" label="Legacy edit" text="owner note" onChange="Notes"/>
   <slider id="legacy" label="Legacy slider" min="0" max="9" value="2" step="1"/>
   <button id="save" label="Save snapshot" onAction="SaveSnapshot"/>
  </group></tab>
  <tab id="tools" label="Tools"><group id="box" label="Tools box">
   <toggleButton id="remote" label="Original remote tool" onAction="ToggleRemote"/>
  </group></tab>
  <contextGroup id="photo_ctx" label="Photo tools" visible="false" accent="#5528a0">
   <tab id="photo_tab" label="Photo"><group id="photo_panel" label="Crop">
    <button id="crop" label="Crop test image" onAction="Crop"/>
   </group></tab>
  </contextGroup>
 </tabs>
 <backstage id="file" label="File" open="false" activePage="start" onAction="FileNav">
  <page id="start" label="Start"><button id="newdoc" label="New demo page" onAction="NewDemo"/></page>
  <page id="history" label="Recent" recent="true" recentWidth="240" recentLabel="Fixture items" onAction="RecentDemo">
   <item id="recent_opaque" label="Owner supplied preview" tag="opaque-asset-id"/>
   <item id="recent_hidden" label="Hidden fixture" visible="false"/>
  </page>
 </backstage>
</ribbon></customUI>'''.encode()


def packet(value):
    return json.dumps(value,ensure_ascii=False,separators=(",",":")).encode()


def ok(rc,label):
    require(rc==0,f"{label}: code {rc}")


def test(bridge):
    notices=[]
    @CALLBACK
    def callback(_context,control,kind,payload):
        notices.append((control,kind,payload))
    h=bridge.create(C.cast(callback,C.c_void_p),None)
    require(h,"could not create exact ABI fixture host")
    refusals=[]
    def state():
        return bridge.state(h,TARGET)
    def patch(changes,expected=None):
        s=state() if expected is None else expected
        return bridge.patch(h,TARGET,packet(dict(generation=s["generation"],revision=s["revision"],**changes)))
    def collection(s,k):
        return s["controls"][k]["collection"]
    def refuse(label,changes,expected=None,code=None):
        before=state()
        rc=patch(changes,expected=expected)
        require((rc==code if code is not None else rc<0) and state()==before,
                f"{label}: wrong refusal or partially published snapshot, code {rc}")
        refusals.append(label)
    try:
        ok(bridge.tree(h,SCENE),"load scene")
        ok(bridge.load(h,TARGET,XML),"load real compound/structural XML")
        a=state()
        ids=a["controls"]
        require(a["tabs"]==["home","tools","photo_tab"] and a["active_tab"]=="home"
                and a["context_groups"]==["photo_ctx"] and not ids["photo_ctx"]["visible"]
                and ids["photo_ctx"]["accent"]=="#5528A0" and ids["photo_tab"]["parent"]=="photo_ctx",
                "context was flattened, shown, lost, or reparented")
        pins=[dict(id="quick_save",command_id="save",pinned=True),
              dict(id="quick_remote",command_id="remote",pinned=False)]
        require(a["qat"]["position"]=="above" and a["qat"]["items"]==pins
                and all(p["id"] not in ids for p in pins) and a["qat"]["id"]=="quick",
                "QAT duplicated actual commands or lost pin order")
        require(a["backstage"]==dict(id="file",open=False,active_page="start",pages=["start","history"])
                and ids["start"]["parent"]=="file" and ids["newdoc"]["parent"]=="start",
                "Backstage did not retain typed page structure")
        q=collection(a,"history")
        require(q["entries"][0]["id"]=="recent_opaque" and q["entries"][0]["tag"]=="opaque-asset-id"
                and not q["entries"][1]["visible"],"recent entries were guessed, opened or lost")
        c,g,u=[collection(a,k) for k in ("paint","preview","undo")]
        require(ids["paint"]["kind"]=="colorPalette" and ids["preview"]["kind"]=="gallery" and ids["undo"]["kind"]=="undoList",
                "compound controls became ordinary menus")
        require(c["color"]=="#112233" and not c["automatic"] and not c["no_color"]
                and c["default_command"] and c["none_label"]=="No pigment"
                and c["none_tooltip"]=="Explicit lack of paint" and c["selected_id"] is None
                and [r["id"] for r in c["groups"]]==["warm","cold"]
                and [r["group_id"] for r in c["entries"]]==["warm","warm","warm","cold"]
                and c["entries"][0]["color"]=="#E22032" and not c["entries"][1]["visible"]
                and not c["entries"][2]["enabled"] and c["automatic_color"]=="#0D173B"
                and c["automatic_tooltip"]=="Use design ink",
                "swatch identity, RGB, hidden/disabled or automatic state lost")
        require(g["selected_id"]=="tile_red" and g["inline"] and not g["default_command"]
                and g["resource_ref"]=="sample:bitmap-no-bytes"
                and g["entries"][0]["label"]==g["entries"][1]["label"]
                and g["entries"][0]["icon"]["kind"]=="png" and g["entries"][1]["icon"]["kind"]=="png"
                and g["entries"][0]["icon"]==g["entries"][2]["icon"] and g["entries"][0]["icon"]!=g["entries"][1]["icon"]
                and g["entries"][3]["resource_ref"]=="sample:missing" and g["entries"][3]["icon"] is None
                and ids["template_help"]["parent"]=="preview",
                "actual bitmap identities or genuinely missing asset/secondary action corrupted")
        require([r["id"] for r in u["entries"]]==["undo_a","undo_b","undo_cutoff","undo_c"]
                and u["default_command"] and not u["entries"][2]["enabled"],"newest-first owner history was filtered or reordered")
        require(ids["notes"]["text"]=="owner note" and ids["legacy"]["value"]==2,
                "previous editor/slider changed in compound scene")

        ok(patch(dict(controls=[dict(id="paint",collection=dict(color="#112233"))],
                      qat=dict(position="above",items=pins),backstage=dict(open=False))),"equal owner state")
        require(state()==a,"equal owner assignment changed revision")
        pins.reverse()
        pins[0]["pinned"]=True
        ok(patch(dict(qat=dict(position="below",items=pins),
                      backstage=dict(open=True,active_page="history"),active_tab="photo_tab",
                      controls=[dict(id="photo_ctx",visible=True),
                                dict(id="paint",collection=dict(selected_id="c_ocean")),
                                dict(id="preview",collection=dict(selected_id="tile_blue"))])),"atomic structural and collection owner state")
        b=state()
        require(b["generation"]==a["generation"] and b["revision"]==a["revision"]+1
                and b["qat"]["items"]==pins and b["qat"]["position"]=="below"
                and b["active_tab"]=="photo_tab" and b["backstage"]["open"] and b["backstage"]["active_page"]=="history"
                and collection(b,"paint")["color"]=="#204DBE" and collection(b,"paint")["selected_id"]=="c_ocean"
                and collection(b,"preview")["selected_id"]=="tile_blue",
                "owner batch not applied atomically with stable selected IDs")
        refuse("old structural revision",dict(qat=dict(position="above")),expected=a,code=STALE)
        ok(patch(dict(controls=[dict(id="photo_ctx",visible=False),dict(id="history",enabled=False),
                                dict(id="paint",collection=dict(automatic=True))])),"fallback when active context and page disappear")
        d=state()
        require(d["active_tab"]=="home" and d["backstage"]["active_page"]=="start"
                and d["backstage"]["open"] and collection(d,"paint")["automatic"]
                and collection(d,"paint")["color"]=="#0D173B" and collection(d,"paint")["selected_id"] is None,
                "fallback did not retain eligible tab/page or tagged automatic ink")
        ok(patch(dict(controls=[dict(id="paint",collection=dict(no_color=True))])),"explicit owner no-color")
        no=collection(state(),"paint")
        require(no["no_color"] and no["color"] is None and not no["automatic"] and no["selected_id"] is None,
                "explicit no-color was silently translated into RGB or automatic")
        ok(patch(dict(controls=[dict(id="paint",collection=dict(color="#ffffff"))])),"distinct explicit white owner ink")
        white=collection(state(),"paint")
        require(white["color"]=="#FFFFFF" and not white["no_color"] and not white["automatic"] and white["selected_id"] is None,
                "literal white is not independent of no-color and automatic")
        ok(patch(dict(controls=[dict(id="start",visible=False)])),"withdraw last eligible File page")
        require(not state()["backstage"]["open"] and state()["backstage"]["active_page"] is None,
                "no-page state left a modal Backstage trap")

        asset_before=state()
        stable_tiles=collection(asset_before,"preview")["entries"]
        replaced=[dict(row) for row in stable_tiles]
        replaced[0]["icon"]={"kind":"png","png":GREEN.hex().upper()}
        update=dict(controls=[dict(id="preview",collection=dict(entries=replaced))])
        ok(patch(update),"replace one real gallery asset through the owner")
        asset_after=state()
        committed_tiles=collection(asset_after,"preview")["entries"]
        require(asset_after["revision"]==asset_before["revision"]+1
                and committed_tiles[0]==dict(stable_tiles[0],icon={"kind":"png","png":GREEN.hex()})
                and committed_tiles[1:]==stable_tiles[1:]
                and collection(asset_after,"preview")["selected_id"]=="tile_blue",
                "owner asset replacement changed a stable identity, another asset, or selection")
        ok(patch(update),"same canonical asset and entries")
        require(state()==asset_after,"same uppercase image source published a second revision")
        for reason,png in (("invalid PNG data in owner asset replacement","0001"),
                           ("valid oversized PNG in owner asset replacement",bitmap((10,20,30,255),257,1).hex())):
            corrupt=[dict(row) for row in committed_tiles]
            corrupt[0]["icon"]={"kind":"png","png":png}
            refuse(reason,dict(controls=[dict(id="save",label="Do not partially publish"),
                                         dict(id="preview",collection=dict(entries=corrupt))]))

        reject=[
            ("force open an empty Backstage",dict(backstage=dict(open=True))),
            ("activate a hidden context tab",dict(active_tab="photo_tab")),
            ("select a disabled File page",dict(backstage=dict(active_page="history"))),
            ("select a nonexistent File page",dict(backstage=dict(active_page="unknown"))),
            ("QAT invalid position",dict(qat=dict(position="under-title"))),
            ("QAT dangling target",dict(qat=dict(items=[dict(id="later",command_id="absent")]))),
            ("QAT target is editor, not command",dict(qat=dict(items=[dict(id="later",command_id="notes")]))),
            ("QAT duplicate targets",dict(qat=dict(items=[dict(id="q1",command_id="save"),dict(id="q2",command_id="save")]))),
            ("QAT collides with existing item ID",dict(qat=dict(items=[dict(id="tile_red",command_id="save")]))),
            ("invalid RGB or unsupported special mode",dict(controls=[dict(id="paint",collection=dict(color="transparent"))])),
            ("conflicting explicit RGB and automatic",dict(controls=[dict(id="paint",collection=dict(color="#1177AA",automatic=True))])),
            ("conflicting explicit RGB and no-color",dict(controls=[dict(id="paint",collection=dict(color="#FFFFFF",no_color=True))])),
            ("conflicting automatic and no-color",dict(controls=[dict(id="paint",collection=dict(automatic=True,no_color=True))])),
            ("gallery cannot adopt explicit no-color",dict(controls=[dict(id="preview",collection=dict(no_color=True))])),
            ("hidden swatch cannot become selected",dict(controls=[dict(id="paint",collection=dict(selected_id="c_hidden"))])),
            ("disabled swatch cannot become selected",dict(controls=[dict(id="paint",collection=dict(selected_id="c_locked"))])),
            ("disabled gallery tile cannot become selected",dict(controls=[dict(id="preview",collection=dict(selected_id="tile_locked"))])),
            ("gallery cannot adopt color semantic",dict(controls=[dict(id="preview",collection=dict(color="#000000"))])),
            ("invalid tile width",dict(controls=[dict(id="preview",collection=dict(item_width=513))])),
            ("invalid collection column count",dict(controls=[dict(id="preview",collection=dict(columns=65))])),
            ("entry references nonexistent group",dict(controls=[dict(id="preview",collection=dict(entries=[
                dict(id="fresh",label="Fixture",group_id="not_a_group")]))])),
            ("duplicate entry IDs across collections",dict(controls=[dict(id="preview",collection=dict(entries=[
                dict(id="c_ocean",label="Illegal re-use")]))])),
            ("Undo cannot use an arbitrary selected history item",dict(controls=[dict(id="undo",collection=dict(selected_id="undo_c"))])),
            ("recent list cannot use decorative layout",dict(controls=[dict(id="history",collection=dict(inline=True))])),
        ]
        for label,request in reject:
            request=dict(request)
            request["controls"]=[dict(id="save",label="Must not partially publish"),*request.get("controls",[])]
            refuse(label,request)
        bad_xml={
            "invalid embedded PNG": XML.replace(RED.hex().encode(), b"00010203",1),
            "large bounded embedded raster attribute": XML.replace(RED.hex().encode(), (b"00"*65537),1),
            "valid PNG beyond tile dimension budget": XML.replace(RED.hex().encode(),
                                                                   bitmap((253,0,0,255),257,1).hex().encode(),1),
            "XML exceeds 1 MiB": XML+b" "*1048576,
            "duplicate pin/control occurrence": XML.replace(b'id="quick_save"',b'id="save"',1),
            "modal points to an invalid page": XML.replace(b'activePage="start"',b'activePage="photo_tab"',1),
        }
        for label,wire in bad_xml.items():
            saved=state()
            rc=bridge.load(h,TARGET,wire)
            require(rc<0 and state()==saved,f"{label}: changed previous document, code {rc}")
            refusals.append(label)
        # Runtime quotas count distinct validated sources, not placements.
        # Import >128 equal raster references in the actual compound fixture.
        # Uppercase hex is another spelling of the same bytes.
        repeated_count=160
        repeated_wire=XML.replace(
            b'<item id="tile_locked" label="Locked" enabled="false"/>',
            b"".join(f'<item id="equal_{i}" label="Shared tile" imagePng="{RED.hex().upper() if i%2 else RED.hex()}"/>'.encode()
                     for i in range(repeated_count)),1)
        before_import=state()
        ok(bridge.load(h,TARGET,repeated_wire),"import repeated PNG placements")
        repeated=state()
        equal_entries=[e for e in collection(repeated,"preview")["entries"] if e["id"].startswith("equal_")]
        require(repeated["generation"]!=before_import["generation"]
                and len(equal_entries)==repeated_count
                and [e["id"] for e in equal_entries]==[f"equal_{i}" for i in range(repeated_count)]
                and all(e["icon"]==dict(kind="png",png=RED.hex()) for e in equal_entries)
                and collection(repeated,"preview")["selected_id"]=="tile_red"
                and collection(repeated,"preview")["entries"][1]["icon"]==dict(kind="png",png=BLUE.hex())
                and collection(repeated,"preview")["entries"][3]["resource_ref"]=="sample:missing"
                and all(repeated["controls"][k]==a["controls"][k] for k in a["controls"] if k!="preview")
                and repeated["tabs"]==a["tabs"] and repeated["qat"]==a["qat"],
                "shared raster import lost authored identities, canonical image bytes, selection, or unrelated state")

        # Isolate the unique-source-count limit from byte/pixel density:
        # 128 distinct valid one-pixel PNGs consume only 128 raster pixels.
        def budget_xml(body):
            return (f'<customUI xmlns="{NS}"><ribbon><tabs><tab id="t"><group id="g">'
                    f'{body}<button id="save"/><button id="guard" label="Keep"/>'
                    '</group></tab></tabs></ribbon></customUI>').encode()
        tiny=[bitmap((i,17,23,255),1,1).hex() for i in range(129)]
        require(len(set(tiny))==129,"test fixture PNG sources are not distinct")
        def distinct_doc(n):
            entries="".join(f'<item id="tiny_{i}" label="Tiny" imagePng="{tiny[i]}"/>' for i in range(n))
            return budget_xml(f'<gallery id="preview">{entries}</gallery>')
        ok(bridge.load(h,TARGET,distinct_doc(128)),"exact 128 unique tiny PNG boundary")
        unique=state()
        require([e["icon"]["png"] for e in collection(unique,"preview")["entries"]]==tiny[:128],
                "unique tiny source identity lost")
        rc=bridge.load(h,TARGET,distinct_doc(129))
        require(rc==-6 and state()==unique,"129 distinct tiny PNGs must reject import without publication")
        refusals.append("129 unique one-pixel PNG sources")
        ok(patch(dict(controls=[dict(id="save",icon=dict(kind="png",png=tiny[0].upper()))])),
           "a repeated reference at full unique-source budget")
        same=state()
        require(same["generation"]==unique["generation"] and same["revision"]==unique["revision"]+1
                and same["controls"]["save"]["icon"]==dict(kind="png",png=tiny[0])
                and collection(same,"preview")==collection(unique,"preview"),
                "existing source reference changed canonical art or unrelated gallery")
        refuse("129th distinct source rolls back mixed owner patch",
               dict(controls=[dict(id="guard",label="Must not publish"),
                              dict(id="save",icon=dict(kind="png",png=tiny[128]))]),code=-6)

        # Each owner request is well below 1 MiB. The complete document must
        # nevertheless cap expanded serialized source bytes across all
        # repeated references, even though just one SVG raster is decoded.
        svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24"/><!--'+"x"*32000+'--></svg>'
        reference_bytes=len(svg.encode("utf-8"))
        capacity=1048576//reference_bytes
        icon=dict(kind="svg",svg=svg)
        ok(bridge.load(h,TARGET,budget_xml("".join(f'<button id="expand_{i}"/>' for i in range(capacity+1)))),
           "empty expanded-source-limit fixture")
        for first in range(0,capacity,8):
            edits=[dict(id=f"expand_{i}",icon=icon) for i in range(first,min(first+8,capacity))]
            require(len(packet(dict(controls=edits)))<1048576,"patch fixture must be below per-call limit")
            ok(patch(dict(controls=edits)),"bounded cumulative expanded source bytes")
        at=state()
        require(all(at["controls"][f"expand_{i}"]["icon"]==icon for i in range(capacity))
                and at["controls"][f"expand_{capacity}"]["icon"] is None
                and capacity*reference_bytes<=1048576<(capacity+1)*reference_bytes,
                "expanded-source budget boundary fixture is invalid")
        refuse("expanded SVG reference limit across separate patches",
               dict(controls=[dict(id="guard",label="Must not publish"),
                              dict(id=f"expand_{capacity}",icon=icon)]),code=-6)
        # Add/remove order is irrelevant for the final expanded reference
        # budget; replacement must not require a spare transient placement.
        ok(patch(dict(controls=[dict(id=f"expand_{capacity}",icon=icon),dict(id="expand_0",icon=None)])),
           "add before releasing an equal source reference")
        moved=state()
        require(moved["revision"]==at["revision"]+1
                and moved["controls"]["expand_0"]["icon"] is None
                and moved["controls"][f"expand_{capacity}"]["icon"]==icon,"expanded source swap failed")
        ok(patch(dict(controls=[dict(id=f"expand_{capacity}",icon=None),dict(id="expand_0",icon=icon)])),
           "release before restoring an equal source reference")
        restored=state()
        require(restored["revision"]==moved["revision"]+1 and restored["controls"]==at["controls"],
                "expanded source swap did not restore exact owner state")

        before=state()
        ok(bridge.load(h,TARGET,XML),"confirmed reimport")
        require(state()["generation"]!=before["generation"],"generation reused across document import")
        refuse("old structure generation",dict(controls=[dict(id="save",label="Must not edit new import")]),expected=before,code=STALE)
    finally:
        bridge.destroy(h)
    require(not notices,f"silent owner path unexpectedly generated callback(s): {notices!r}")
    return {"ok":True,"library_sha256":bridge.sha256,"refusals":refusals,
            "fixture_sha256":sha(XML),"rgba_asset_sha256":{"red":sha(RED),"blue":sha(BLUE),"green_replacement":sha(GREEN)},
            "shared_png_references":repeated_count,"distinct_png_limit":128,
            "expanded_source_boundary_bytes":capacity*reference_bytes,
            "owner_echo_count":len(notices),"scope":"Public exact C ABI with actual small embedded PNG input; not keyboard, displayed pixels, decode count or OS IME."}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,required=True)
    parser.add_argument("--bridge-sha256")
    args=parser.parse_args()
    bridge=Bridge(args.bridge)
    if args.bridge_sha256:
        require(args.bridge_sha256.lower()==bridge.sha256,"wrong library pin")
    result=test(bridge)
    require(sha(bridge.path.read_bytes())==bridge.sha256,"bridge changed during Wave 3 test")
    print(json.dumps(result))


if __name__=="__main__":
    main()
