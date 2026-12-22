"""Independent paired Wave 2 public ABI acceptance. A renderer/Win32 run is separate."""
from __future__ import annotations

import argparse
import ctypes as C
import json
from pathlib import Path

from verify_mfc_ribbon_pascal import Bridge, require, sha


ROOT=Path(__file__).resolve().parents[2]
TARGET=b"Tools"
FAMILY="RuSignsFont Hybrid"
FONT_SHA="236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12"
MISSING="Wave Two Missing Fixture Family 08b40"
LO=-2**31
HI=2**31-1
STALE, INVALID_SCHEMA, OUT_OF_RANGE=2,-3,-6
TEXT="\u044f\U0001f642\u754ce\u0301"  # five scalars, four graphemes, twelve UTF-8 bytes
CALLBACK=C.CFUNCTYPE(None,C.c_void_p,C.c_char_p,C.c_char_p,C.c_char_p)
SCENE=b'{"name":"Root","kind":"form","w":840,"h":240,"children":[{"name":"Tools","kind":"ribbon","w":840,"h":132}]}'
XML=f'''<customUI xmlns="http://schemas.microsoft.com/office/2009/07/customui"><ribbon><tabs>
<tab id="home" label="Home"><group id="input" label="Editors">
 <editBox id="raw" label="Text" text="{TEXT}" width="144" maxLength="5" onChange="TextChanged" getText="ReadText"/>
 <comboBox id="editable" label="Choices" editable="true" selectedId="one" onChange="ChoiceChanged">
   <item id="one" label="Same"/><item id="two" label="Same"/>
   <item id="ghost" label="Hidden" visible="false"/><item id="locked" label="Locked" enabled="false"/>
 </comboBox>
 <comboBox id="readonly" label="Selection only" editable="false" selectedId="first_ro" width="24">
   <item id="first_ro" label="One"/><item id="second_ro" label="Two"/>
 </comboBox>
 <comboBox id="empty" label="Runtime choices" editable="false"/>
 <comboBox id="unbound" label="Unbound short choice" maxLength="3"/>
 <fontComboBox id="short_font" label="Short font input" maxLength="2"/>
 <spinBox id="numeric" label="Signed range" min="{LO}" max="{HI}" step="{HI}" value="{HI-1}" width="2048"
          onChange="NumberChanged" getValue="ReadNumber"/>
 <fontComboBox id="private_font" label="Registered face" text="{FAMILY.lower()}" getText="ReadFont"/>
 <fontComboBox id="missing_font" label="Author requested face" text="{MISSING}"/>
 <slider id="legacy" label="Existing slider" min="0" max="9" value="2" step="1"/>
 <button id="save" label="Existing Save" onAction="Save"/>
</group></tab></tabs></ribbon></customUI>'''.encode()


def packet(value):
    return json.dumps(value,ensure_ascii=False,separators=(",",":")).encode()


def snapshot_tuple(c,*fields):
    return tuple(c[k] for k in fields)


def ok(rc,label):
    require(rc==0,f"{label}: code {rc}")


def test(bridge):
    data=(ROOT/"tests"/"ru-signs-font"/"RuSignsFont-Regular.ttf").read_bytes()
    require(sha(data)==FONT_SHA,"unexpected private font fixture")
    font_buffer=C.create_string_buffer(data)
    reg=bridge.dll.rune_bridge_register_font_v1
    reg.restype=C.c_int
    reg.argtypes=[C.c_void_p,C.c_size_t,C.c_char_p]
    # Process-local only. Start before any host or font system can seal the registry.
    ok(reg(C.cast(font_buffer,C.c_void_p),len(data),FAMILY.encode()),"register exact private font")
    events=[]
    @CALLBACK
    def callback(_context,control,kind,payload):
        events.append((control,kind,payload))
    h=bridge.create(C.cast(callback,C.c_void_p),None)
    require(h,"create exact editor fixture host")
    negatives=[]
    def state():
        return bridge.state(h,TARGET)
    def patch(changes,expected=None):
        s=state() if expected is None else expected
        return bridge.patch(h,TARGET,packet(dict(generation=s["generation"],revision=s["revision"],controls=changes)))
    try:
        ok(bridge.tree(h,SCENE),"load scene")
        ok(bridge.load(h,TARGET,XML),"load Wave 2 fixture")
        s=state()
        c=s["controls"]
        get=lambda r:c[r]
        require(snapshot_tuple(get("raw"),"kind","text","width","max_length","on_change","get_text")
                ==("editBox",TEXT,144,5,"TextChanged","ReadText"),"scalar-preserving text or callback metadata")
        require(snapshot_tuple(get("numeric"),"min","max","step","value","width","text","get_value")
                ==(LO,HI,HI,HI-1,2048,None,"ReadNumber"),"signed spin tuple or mode-specific value lost")
        require(snapshot_tuple(get("editable"),"editable","selected_index","text")==(True,0,"Same")
                and snapshot_tuple(get("readonly"),"editable","selected_index","text","width")==(False,0,"One",24)
                and snapshot_tuple(get("empty"),"editable","selected_index","text","items")==(False,None,"",[]),
                "selection/editability defaults or runtime empty identity changed")
        require(snapshot_tuple(get("legacy"),"kind","value","text","max_length","width")==("slider",2,None,None,None),
                "Wave 1 legacy metadata changed")
        families=s["font_families"]
        sources=s["font_sources"]
        require(families == sorted(families,key=str.lower) and len({v.lower() for v in families})==len(families)
                and len(families)<=4096 and sum(len(v.encode()) for v in families)<=1024*1024
                and set(sources)==set(families) and set(sources.values())<={"system","private"},
                "unbounded, duplicate or nondeterministic font enumeration")
        require(sources.get(FAMILY)=="private" and MISSING not in sources
                and snapshot_tuple(get("private_font"),"text","font_available","font_source","items")
                    ==(FAMILY,True,"private",[])
                and snapshot_tuple(get("missing_font"),"text","font_available","font_source","items")
                    ==(MISSING,False,None,[]),"authored font origin/availability not honestly resolved")

        require(patch([dict(id="missing_font",text=MISSING)])==OUT_OF_RANGE and state()==s,
                "same explicitly unavailable font assignment silently passed")
        negatives.append("explicit unavailable authored font")
        require(patch([dict(id="short_font",text=FAMILY)])==OUT_OF_RANGE and state()==s,
                "known private font accepted beyond this field's scalar limit")
        negatives.append("known font outside per-editor limit")
        if system_family:=next((v for v in families if sources[v]=="system"),None):
            ok(patch([dict(id="short_font",max_length=4096,text=system_family)]),"resolve actual system family")
            require(snapshot_tuple(state()["controls"]["short_font"],"text","font_source","font_available")
                    ==(system_family,"system",True),"observed system family did not retain provenance")
            s=state()
        ok(patch([dict(id="raw",text=TEXT)]),"identical owner edit")
        require(state()==s,"no-op changed revision")
        ok(patch([dict(id="raw",text="e\u0301\U0001f642"),dict(id="numeric",value=HI),
                  dict(id="editable",text="Same"),dict(id="empty",items=[dict(id="new",label="Owner choice")]),
                  dict(id="missing_font",tooltip="Keep unavailable author spelling")]),"owner batch")
        changed=state()
        v=changed["controls"]
        require(changed["revision"]==s["revision"]+1 and changed["generation"]==s["generation"]
                and snapshot_tuple(v["editable"],"selected_index","text")== (None,"Same")
                and v["numeric"]["value"]==HI and v["empty"]["selected_index"] is None
                and v["missing_font"]["text"]==MISSING,"owner batch, free label identity or missing author spelling lost")
        ok(patch([dict(id="editable",selected_id="two"),dict(id="empty",selected_id="new"),
                  dict(id="missing_font",text=FAMILY.swapcase())]),"explicit choice ID and canonical font lookup")
        v=state()["controls"]
        require(v["editable"]["items"][v["editable"]["selected_index"]]["id"]=="two"
                and v["empty"]["text"]=="Owner choice"
                and snapshot_tuple(v["missing_font"],"text","font_source","font_available")== (FAMILY,"private",True),
                "explicit choice or case-insensitive real font assignment lost")
        old_items=v["editable"]["items"]
        ok(patch([dict(id="editable",items=list(reversed(old_items)))]),"reorder duplicate label choices")
        c=state()["controls"]["editable"]
        require(c["selected_index"]==2 and c["items"][2]["id"]=="two" and c["text"]=="Same",
                "reordered item selected by old ordinal rather than original ID")
        # An absent selection is never an excuse to expose choices whose values
        # cannot commit. Preserve the exact inactive labels, and fail closed
        # without touching siblings when the owner tries to activate either.
        inactive=[
            dict(id="dormant",label="four",visible=False,enabled=True),
            dict(id="blocked",label="A\u2028B",visible=True,enabled=False),
            dict(id="legal",label="x\U0001f642y",visible=True,enabled=True),
        ]
        ok(patch([dict(id="unbound",items=inactive)]),"keep inactive labels losslessly")
        fixed=state()
        u=fixed["controls"]["unbound"]
        require(u["text"]=="" and u["selected_index"] is None
                and all(all(row[k]==v for k,v in authored.items()) for row,authored in zip(u["items"],inactive,strict=True)),
                "inactive or equally sized Unicode options silently altered")
        for idx,key,code in [(0,"visible",OUT_OF_RANGE),(1,"enabled",INVALID_SCHEMA)]:
            active=[dict(row) for row in inactive]
            active[idx][key]=True
            require(patch([dict(id="save",label="Must not leak"),dict(id="unbound",items=active)])==code
                    and state()==fixed,f"conditioning on {key} exposed an impossible selection")
            negatives.append("reject activating ineligible choice by "+key)
        require(patch([dict(id="raw",width=88)],expected=s)==STALE and state()==fixed,
                "stale editor revision accepted")
        negatives.append("stale revision")

        invalid=[
            ("over scalar limit",dict(id="raw",text="12345\U0001f642")),
            ("lower limit below existing value",dict(id="raw",max_length=1)),
            ("unbound active item exceeds owner limit",dict(id="unbound",items=[dict(id="long",label="four")])),
            ("lower limit below unselected active choice",dict(id="unbound",max_length=2)),
            ("zero scalar limit",dict(id="raw",max_length=0)),
            ("above scalar bound",dict(id="raw",max_length=4097)),
            ("multiline text",dict(id="raw",text="r\u2028s")),
            ("low width",dict(id="raw",width=23)),
            ("high width",dict(id="raw",width=2049)),
            ("fractional width",dict(id="raw",width=34.5)),
            ("read-only free text",dict(id="readonly",text="One")),
            ("ambiguous identity plus value",dict(id="editable",text="Same",selected_id="two")),
            ("conflicting selectors",dict(id="editable",selected_index=2,selected_id="two")),
            ("hidden choice",dict(id="editable",selected_id="ghost")),
            ("disabled choice",dict(id="editable",selected_id="locked")),
            ("foreign choice",dict(id="editable",selected_id="new")),
            ("duplicate IDs",dict(id="editable",items=[dict(id="a",label="X"),dict(id="a",label="Y")])),
            ("unknown new font",dict(id="missing_font",text=MISSING)),
            ("font cannot receive static guesses",dict(id="private_font",items=[dict(id="a",label="Arial")])),
            ("spin overflow",dict(id="numeric",value=HI+1)),
            ("spin fractional",dict(id="numeric",value=-1.5)),
            ("spin invalid lattice",dict(id="numeric",value=2)),
            ("spin free text",dict(id="numeric",text="123")),
            ("legacy slider has no editor width",dict(id="legacy",width=100)),
        ]
        for label,bad in invalid:
            status=patch([dict(id="save",label="Must not leak"),bad])
            require(status<0 and state()==fixed,f"{label}: changed previous model on refusal, code {status}")
            negatives.append(label)
        negative_xml={
            "conflicting combo source shape":'<comboBox id="c" text="same" selectedId="one"><item id="one" label="same"/></comboBox>',
            "read-only authored free text":'<comboBox id="c" text="same" editable="false"/>',
            "static font items":'<fontComboBox id="f"><item id="aka" label="Arial"/></fontComboBox>',
            "authored newline text":'<editBox id="e" text="Hi&#10;there"/>',
            "unsupported command substitution":'<editBox id="e" onAction="Save"/>',
            "unsupported authored menu placement":'<menu id="m"><editBox id="inside"/></menu>',
            "off-lattice XML spin":'<spinBox id="q" min="-10" max="10" step="3" value="-8"/>',
            "unbound active XML choice exceeds limit":'<comboBox id="c" maxLength="3"><item id="long" label="four"/></comboBox>',
            "unbound active XML choice spans lines":'<comboBox id="c" maxLength="3"><item id="para" label="A&#8233;B"/></comboBox>',
        }
        for label,fragment in negative_xml.items():
            xml=f'<customUI><ribbon><tabs><tab id="n"><group id="g">{fragment}</group></tab></tabs></ribbon></customUI>'
            rc=bridge.load(h,TARGET,xml.encode())
            require(rc<0 and state()==fixed,f"{label}: malformed import replaced the existing design, code {rc}")
            negatives.append(label)
        ok(bridge.load(h,TARGET,XML),"reimport confirmed definition")
        require(state()["generation"]!=fixed["generation"] and patch([dict(id="raw",width=88)],expected=fixed)==STALE,
                "old generation can mutate newly loaded editor")
        negatives.append("stale generation")
    finally:
        bridge.destroy(h)
    require(not events,"an owner write emitted a user editor or legacy callback")
    return {"ok":True,"library_sha256":bridge.sha256,"negative_cases":negatives,
            "owner_echo_count":len(events),"font_families":len(families),
            "system_font_provenance_checked":system_family is not None,
            "private_font_sha256":FONT_SHA,"scope":"typed native C ABI, not keyboard, IME, or physical GUI"}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,required=True)
    parser.add_argument("--bridge-sha256")
    args=parser.parse_args()
    bridge=Bridge(args.bridge)
    if args.bridge_sha256:
        require(args.bridge_sha256.lower()==bridge.sha256,"unexpected library identity")
    result=test(bridge)
    require(sha(bridge.path.read_bytes())==bridge.sha256,"test library changed")
    print(json.dumps(result))


if __name__=="__main__":
    main()
