"""Exact Wave5 C ABI and non-playing headless paint witness.

The five rich widget descriptors use the public control FIFO. This runner
does not synthesize gestures, click links, open a decoder, play sound, or
claim native interaction. Use the actual HWND/X11 suites for those.
"""
from __future__ import annotations

import argparse
import base64
from copy import deepcopy
import json
from pathlib import Path

from verify_controls_wave4 import (
    BAD_UTF8, INVALID_SCHEMA, OK, OUT_OF_RANGE, STALE,
    Host, edit_packet, ordinary, packet, sha, widget,
)
from visual_probe import require

CLIP_SHA = "8968f5079fc9869c932c2085caccfabd5ca0640b44f11fcd3508298aaa719789"
DEFAULT_CLIP = Path(__file__).resolve().parents[2] / "examples/pascal/RuneGuiDemo/assets/observatory-transit.mp4"
CODE = 'fn main() {\n    let café = "航图🧭"; // e\u0301\n}\n'
DOC = (
    "## Local reading\n\n1. **Visible**\n2. `code`\n\n"
    "[Reference](app:atlas/station/north)\n\n"
    "[External reference](https://example.invalid/rune-wave5)\n\n"
    "![No image resolver](https://example.invalid/fixture.png)\n\n"
    "<em>Literal example</em>"
)
INK = "#D8443F"


def category(key, label=None):
    return {"key":key,"label":label or key}


def series(key, values, color=None):
    return {"key":key,"label":"Observation values","values":values,"color":color}


def port(key, data_type="number"):
    return {"key":key,"label":key,"data_type":data_type}


def node(key, x, y, inputs=(), outputs=(), title=None):
    return {"key":key,"label":title or key,"x":x,"y":y,"inputs":list(inputs),"outputs":list(outputs)}


def edge(key, a, p, b, q):
    return {"key":key,"from_node":a,"from_port":p,"to_node":b,"to_port":q}


def media_source(payload):
    return {"mime":"video/mp4","data_base64":base64.b64encode(payload).decode("ascii")}


def u16(text):
    return len(text.encode("utf-16-le"))//2


CATS = [category("dawn","Same caption"),category("day","Same caption"),category("dusk","Dusk")]
NODES = [
    node("sensor",12,18,[port("feedback")],[port("value"),port("note","text")],"Source"),
    node("filter",152,43,[port("input")],[port("sample")],"Filter"),
    node("log",284,19,[port("value"),port("raw")],[port("reexport")],"Journal"),
]
EDGES = [edge("first","sensor","value","filter","input"),
         edge("second","filter","sample","log","value")]


def fixture():
    # The media source is mounted only as inert data during state testing and
    # removed before requesting any actual PNG in this platform-neutral suite.
    return {"name":"Fixture","kind":"form","w":920,"h":580,"children":[
        widget("Chart","chart",14,12,430,184,{"label":"Signed station reading","chart_kind":"bar",
               "categories":CATS,"series":[series("lux",[-9,15,4],INK)],"selected_key":"dawn"}),
        widget("Editor","code_editor",474,13,426,170,{"label":"Rust draft","text":CODE,"language":"rust"}),
        widget("Markdown","markdown",14,217,418,217,{"label":"Local station notes","source":DOC}),
        widget("Graph","node_graph",470,207,432,224,{"label":"A real telemetry graph","nodes":NODES,
               "edges":EDGES,"selected_nodes":["filter"],"selected_edges":["first"]}),
        widget("Media","media",14,463,402,98,{"label":"Local silent transit","source":None}),
        widget("OldBadge","badge",461,466,100,28,{"label":"Old type survives"}),
        ordinary("Legacy","edit",605,507,262,34,text="Unrelated legacy file edit"),
    ]}


class Gate:
    def __init__(self, h, report, clip):
        self.h=h
        self.report=report
        self.clip=clip
        self.accept=report["state_proofs"]=[]
        self.refusal=report["refusals"]=[]
        self.identity=("Chart","Editor","Markdown","Graph","Media","OldBadge")

    def snapshot(self):
        return {ident:self.h.state(ident) for ident in self.identity}

    def apply(self,target,changes,case,*,expected=None,noop=False):
        before=self.snapshot()
        rc=self.h.patch_bytes(target,edit_packet(before[target],changes))
        require(rc==OK,f"{case}: an exact permitted owner patch returned {rc}")
        after=self.snapshot()
        value=after[target]
        require(value["generation"]==before[target]["generation"] and
                value["revision"]==before[target]["revision"]+(not noop),
                f"{case}: wrong revision/generation after assignment")
        require(all(after[k]==v for k,v in before.items() if k!=target),
                f"{case}: owner assignment changed an unrelated widget")
        fields=changes if expected is None else expected
        require(all(value["widget"].get(k)==v for k,v in fields.items()),f"{case}: incorrect owner readback")
        if noop:
            require(value==before[target],f"{case}: no-op touched the authoritative snapshot")
        self.accept.append({"case":case,"target":target,"revision":value["revision"]})
        return value

    def reject(self,target,changes,case,code=INVALID_SCHEMA,*,raw=None):
        before=self.snapshot()
        if raw is None:
            raw=edit_packet(before[target],changes)
        actual=self.h.patch_bytes(target,raw)
        require(actual==code,f"{case}: expected refusal {code}, got {actual}")
        require(self.snapshot()==before,f"{case}: rejected owner patch leaked partial state")
        self.refusal.append({"case":case,"target":target,"status":actual})

    def tree_refuse(self,case,mutate,code=INVALID_SCHEMA):
        scene=deepcopy(fixture())
        before=self.snapshot()
        mutate(scene)
        got=self.h.load(self.h.h,packet(scene))
        require(got==code,f"{case}: candidate tree expected {code}, got {got}")
        require(self.snapshot()==before,f"{case}: bad tree replaced live generation")
        self.refusal.append({"case":case,"status":got})

    def chart(self):
        f=self.h.state("Chart")
        self.apply("Chart",{},"quiet-chart-noop",noop=True)
        self.apply("Chart",{"selected_key":"day"},"equal-caption-different-category")
        self.reject("Chart",{"selected_key":"absent"},"selected-key-never-borrows-index")
        self.reject("Chart",{},"old-chart-revision",STALE,raw=edit_packet(f,{"selected_key":"dusk"}))
        self.apply("Chart",{"categories":list(reversed(CATS)),"series":[series("lux",[4,15,-9],INK)]},
                   "stable-key-on-category-reorder",
                   expected={"categories":list(reversed(CATS)),"selected_key":"day"})
        self.apply("Chart",{"categories":[CATS[0],CATS[2]],"series":[series("lux",[-9,4],INK)]},
                   "automatic-clear-when-selected-category-is-removed",expected={"selected_key":None})
        for case,patch in (
            ("category-key-duplicate",{"categories":[CATS[0],CATS[0]]}),
            ("series-too-short",{"series":[series("lux",[1],INK)]}),
            ("different-bar-series-not-overlay",{"series":[series("a",[1,2]),series("b",[3,4])]}),
            ("nonempty-bar-has-a-real-series",{"series":[]}),
            ("chart-color-must-be-rgb",{"series":[series("lux",[1,2],"system-accent")]}),
            ("out-of-f32-range",{"series":[series("lux",[1,1e99])]}),
            ("bad-horizontal-line",{"chart_kind":"line","horizontal":True}),
        ):
            self.reject("Chart",patch,case)
        cats=[category("key"+str(i)) for i in range(512)]
        ss=[series("s"+str(i),[]) for i in range(513)]
        self.reject("Chart",{"chart_kind":"line","categories":cats,"series":ss},"whole-chart-sample-budget",OUT_OF_RANGE)
        self.apply("Chart",{"chart_kind":"line","categories":CATS,
                            "series":[series("a",[-9,15,4],INK),series("b",[3,6,9],"#2868B3")]},
                   "two-distinct-signed-line-series")
        self.reject("Chart",{"series":[series("dup",[1,2,3]),series("dup",[6,7,8])]},"line-series-key-duplicate")
        self.apply("Chart",{"chart_kind":"bar","categories":[],"series":[],"selected_key":None},"explicitly-empty-chart")
        self.apply("Chart",{"categories":CATS,"series":[series("lux",[-9,15,4],INK)],"horizontal":True},
                   "genuine-horizontal-bar-data")
        self.apply("Chart",{"horizontal":False},"return-to-signed-upright-bars")

    def editor(self):
        pos=u16(CODE.partition("🧭")[0])
        self.apply("Editor",{"selection":{"anchor":pos+2,"focus":pos}},
                   "backward-native-utf16-range-keeps-whole-astral-value")
        for case,pos2 in (("do-not-split-surrogates",pos+1),("utf16-focus-past-end",u16(CODE)+1),
                          ("negative-selection-offset",-1)):
            self.reject("Editor",{"selection":{"anchor":pos,"focus":pos2}},case)
        self.reject("Editor",{"text":"short","selection":{"anchor":pos,"focus":pos}},"text-and-selection-rollback")
        limit="Ж"*(524_288+1)
        self.reject("Editor",{"text":limit},"editor-byte-not-scalar-budget",OUT_OF_RANGE)
        self.reject("Editor",{"text":"bad\0text"},"editor-nul")
        self.apply("Editor",{"text":"λ🛰"},"shorter-owner-document-caret-falls-to-end",
                   expected={"text":"λ🛰","selection":{"anchor":3,"focus":3}})
        self.apply("Editor",{"text":CODE,"language":"rust","wrap":True,"read_only":True,
                              "selection":{"anchor":0,"focus":0}},"owner-updates-readonly-rust")
        self.apply("Editor",{"wrap":True,"read_only":True},"readonly-identical-owner-noop",noop=True)
        self.apply("Editor",{"read_only":False},"editor-restores-availability")
        self.reject("Editor",{"language":"rust\nplain"},"language-single-line-key")

    def markdown(self):
        m=self.h.state("Markdown")
        require(m["widget"]["source"]==DOC,"Markdown source was not preserved as inert data")
        self.apply("Markdown",{"source":DOC},"idempotent-markdown-source",noop=True)
        self.apply("Markdown",{"source":"# Updated\n\n" + DOC},"real-owner-document-replacement")
        self.reject("Markdown",{"source":"unsafe\0field"},"markdown-nul")
        self.reject("Markdown",{"fetch_remote":True},"markdown-no-remote-resolver-field")
        self.reject("Markdown",{"html_mode":"active"},"markdown-no-executing-html-mode")
        self.reject("Markdown",{},"markdown-bad-UTF8",BAD_UTF8,raw=b"\xff")
        self.reject("Markdown",{"source":DOC+"\n"+"Я"*(524_288+1)},"markdown-byte-budget",OUT_OF_RANGE)

    def graph(self):
        self.apply("Graph",{"nodes":list(reversed(NODES))},"graph-ids-survive-owner-reorder",
                   expected={"nodes":list(reversed(NODES)),"selected_nodes":["filter"],"selected_edges":["first"]})
        self.apply("Graph",{"selected_nodes":["sensor","log"],"selected_edges":["second"]},"exact-graph-selection")
        self.apply("Graph",{"read_only":True},"graph-readonly-owner-flag")
        self.apply("Graph",{"read_only":False},"graph-unlock")
        for case,update in (
            ("duplicate-node-id",{"nodes":NODES+[NODES[0]]}),
            ("duplicate-edge-id",{"edges":EDGES+[edge("first","sensor","value","log","raw")]}),
            ("duplicate-port-id",{"nodes":[dict(NODES[0],inputs=[port("value")]),*NODES[1:]]}),
            ("missing-edge-endpoint",{"edges":EDGES+[edge("missing","sensor","value","no-node","p")]}),
            ("missing-edge-port",{"edges":EDGES+[edge("missing","sensor","not-an-output","log","raw")]}),
            ("edge-input-versus-input-rejected",{"edges":EDGES+[edge("invalid","sensor","feedback","log","raw")]}),
            ("incorrect-port-type-rejected",{"edges":EDGES+[edge("invalid","sensor","note","log","raw")]}),
            ("parallel-connection-rejected",{"edges":EDGES+[edge("extra","sensor","value","filter","input")]}),
            ("would-create-directed-cycle",{"edges":EDGES+[edge("back","log","reexport","sensor","feedback")]}),
            ("self-loop-rejected",{"edges":EDGES+[edge("self","sensor","value","sensor","feedback")]}),
            ("stale-owner-selection",{"selected_nodes":["removed"]}),
            ("duplicate-selected-edge",{"selected_edges":["second","second"]}),
            ("invalid-coordinate",{"nodes":[dict(NODES[0],x=1e90),*NODES[1:]]}),
        ):
            self.reject("Graph",update,case)
        branch=EDGES+[edge("sensor-raw","sensor","value","log","raw")]
        self.apply("Graph",{"edges":branch},"one-new-valid-edge-no-user-echo")
        self.apply("Graph",{"selected_edges":["sensor-raw"]},"select-stable-new-edge")
        self.apply("Graph",{"edges":EDGES},"authoritative-edge-removal-clears-missing-selection",
                   expected={"edges":EDGES,"selected_edges":[]})
        self.apply("Graph",{"allow_cycles":True,"edges":[*EDGES,edge("back","log","reexport","sensor","feedback")]},
                   "explicit-cycle-policy-atomic")
        self.reject("Graph",{"allow_cycles":False},"cannot-revoke-rule-with-incompatible-topology")
        self.apply("Graph",{"allow_cycles":False,"edges":EDGES},"valid-topology-and-cycle-policy-batch")
        self.apply("Graph",{"allow_self_loops":True,"edges":[*EDGES,edge("self","sensor","value","sensor","feedback")]},
                   "self-loop-is-an-independent-opt-in")
        self.reject("Graph",{"edges":[*EDGES,edge("back","log","reexport","sensor","feedback")]},
                    "self-loop-permission-does-not-enable-multinode-cycles")
        self.apply("Graph",{"allow_self_loops":False,"edges":EDGES},"restore-default-graph-rules")
        self.apply("Graph",{"allow_parallel_edges":True,"edges":[*EDGES,edge("extra","sensor","value","filter","input")]},
                   "explicit-parallel-edge-with-distinct-identity")
        self.reject("Graph",{"allow_parallel_edges":False},"no-half-update-revoking-parallel-policy")
        self.apply("Graph",{"allow_parallel_edges":False,"edges":EDGES},"restore-unique-connections")

    def media(self):
        expect={"source":None,"transport":"stopped","position_ms":0,"status":"unloaded"}
        blank=self.h.state("Media")
        require(all(blank["widget"].get(k)==v for k,v in expect.items()),"inactive clip state misreports playback")
        self.reject("Media",{"source":{"mime":"video/mp4","path":"not-an-authored-source.mp4"}},
                    "media-does-not-resolve-source-path")
        self.reject("Media",{"source":{"mime":"video/mp4","url":"https://example.invalid/media.mp4"}},
                    "media-does-not-resolve-source-url")
        self.reject("Media",{"source":{"mime":"video/mp4","data_base64":"!!!not-base64!!!"}},
                    "media-source-must-be-valid-base64")
        self.reject("Media",{"source":media_source(b"this is not an mp4")},
                    "media-source-must-be-an-mp4-container")
        self.reject("Media",{"source":media_source(self.clip[:9])},"media-truncated-container")
        self.reject("Media",{"source":dict(media_source(self.clip),mime="audio/mpeg")},"media-audio-not-allowed")
        self.reject("Media",{"status":"playing"},"status-is-observation-not-owner-intent")
        self.reject("Media",{"duration_ms":5000},"duration-is-observation-not-owner-field")
        self.reject("Media",{"error":"dummy"},"error-is-readonly")
        s=media_source(self.clip)
        new=self.apply("Media",{"source":s},"load-local-mp4-into-stopped-descriptor",expected=dict(expect,source=s))
        self.apply("Media",{"source":s},"same-verified-media-source-is-quiet",noop=True)
        self.reject("Media",{},"stale-source-replacement-token",STALE,raw=edit_packet(blank,{"source":None}))
        self.reject("Media",{"source":media_source(self.clip[:9]),"position_ms":450},"media-failure-publishes-no-tuple")
        self.tree_refuse("no-authored-autoplay",lambda s0:s0["children"][4]["widget"].update(source=s,transport="playing"))
        self.tree_refuse("no-authored-preseek",lambda s0:s0["children"][4]["widget"].update(source=s,position_ms=400))
        require(self.h.state("Media")==new,"failed authored media replacement mutated existing source")
        # No OS window/renderer/player is created. This verifies authoritative
        # transport intent and the scope fence, not decoder behaviour.
        active=self.apply("Media",{"transport":"playing","position_ms":400},
                          "headless-owner-play-intent-is-not-decoder-status",
                          expected={"transport":"playing","position_ms":400,"status":"unloaded",
                                    "duration_ms":None,"error":None})
        def visible(flag):
            rc=self.h.visibility(self.h.h,packet([{"name":"Media","visible":flag}]))
            require(rc==OK,"could not change real Media visibility")
        visible(False)
        parked=self.h.state("Media")
        require(parked["generation"]==active["generation"] and parked["revision"]==active["revision"]+1
                and parked["widget"]==dict(active["widget"],transport="paused"),
                "hiding live intent did not park without inventing a decoder status")
        self.reject("Media",{"transport":"playing"},"hidden-media-denies-new-play",STALE)
        self.reject("Media",{},"pre-hide-token-is-stale",STALE,raw=edit_packet(active,{"position_ms":420}))
        visible(True)
        require(self.h.state("Media")==parked,"showing media silently reopened its transport")
        self.accept.append({"case":"media-hidden-park-and-visible-no-autoplay","target":"Media",
                            "revision":parked["revision"]})
        self.apply("Media",{"source":None},"remove-media-without-decoder",expected=expect)

    def paint(self):
        scan={}
        plot=(44,60,433,178)
        edit_box=(500,26,869,150)
        other=(606,508,864,539)
        ink=bytes.fromhex(INK[1:])
        for mode,label in ((1,"light"),(2,"dark"),(0,"system")):
            require(self.h.theme(self.h.h,mode)==OK,f"could not select {label}")
            baseline=[series("lux",[-9,15,4],INK)]
            same=self.h.state("Chart")["widget"]["series"]==baseline
            self.apply("Chart",{"series":baseline},f"{label}-signed-chart-baseline",noop=same)
            media=self.h.state("Media")["widget"]
            require(media.get("source") is None and media.get("transport")=="stopped",
                    "the color comparison unexpectedly started media")
            pre=self.h.image(f"{label}-signed")
            self.apply("Chart",{"series":[series("lux",[14,-6,9],INK)]},f"{label}-signed-chart-reversal")
            post=self.h.image(f"{label}-changed")
            self.apply("Editor",{"language":"plain"},f"{label}-disable-lexer-with-same-text")
            mono=self.h.image(f"{label}-plain")
            self.apply("Editor",{"language":"rust"},f"{label}-restore-lexer")
            color=self.h.image(f"{label}-rust")
            require(all(x.channels==pre.channels for x in (post,mono,color)),"headless capture pixel schema changed")
            ch=pre.channels
            a,b=pre.crop(plot),post.crop(plot)
            paint_delta=sum((a[i:i+3]==ink)!=(b[i:i+3]==ink) for i in range(0,len(a),ch))
            require(paint_delta>70,f"{label}: no real plotted ink moved, only labels could be different")
            c,d=mono.crop(edit_box),color.crop(edit_box)
            syntax_delta=sum(c[i:i+3]!=d[i:i+3] for i in range(0,len(c),ch))
            require(syntax_delta>10,f"{label}: lexer setting did not produce visible token colour differences")
            require(all(a.crop(other)==pre.crop(other) for a in (post,mono,color)),
                    f"{label}: new editor or chart disturbed the legacy edit region")
            scan[label]={"real_chart_ink_changed_pixels":paint_delta,"syntax_changed_pixels":syntax_delta,
                         "legacy_roi_identical":True}
        self.report["paint"]=scan

    def run(self, no_paint=False):
        scene=fixture()
        require(self.h.load(self.h.h,packet(scene))==OK,"complete rich scene not accepted (old/incomplete bridge?)")
        initial=self.snapshot()
        self.report["actual_widgets"]={k:v["widget"]["type"] for k,v in initial.items()}
        require(len({v["generation"] for v in initial.values()})==1 and
                all(v["revision"]==1 for v in initial.values()),"unexpected initial authoritative revisions")
        bar=self.h.state("Chart",buffer_test=True)
        for func in (self.chart,self.editor,self.markdown,self.graph,self.media):
            func()
        self.tree_refuse("old-kind-cannot-disguise-rich-descriptor",
                         lambda v:v["children"][0].update(kind="rect"))
        other=deepcopy(scene)
        other["children"][0]["widget"]["label"]="Replacement chart"
        require(self.h.load(self.h.h,packet(other))==OK,"valid new tree refused")
        require(self.h.state("Chart")["generation"]!=bar["generation"],"tree epoch not renewed")
        self.reject("Chart",{},"old-tree-chart-token-fenced",STALE,raw=edit_packet(bar,{"selected_key":"day"}))
        if not no_paint:
            self.paint()
        require(not self.h.notices,"owner-direct operations emitted gestures or started media in the headless test")
        self.report["owner_events"]=len(self.h.notices)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bridge",type=Path,required=True)
    parser.add_argument("--bridge-sha",required=True)
    parser.add_argument("--clip",type=Path,default=DEFAULT_CLIP)
    parser.add_argument("--out",type=Path,required=True)
    parser.add_argument("--abi-only",action="store_true")
    args=parser.parse_args()
    lib=args.bridge.resolve(strict=True)
    clip=args.clip.resolve(strict=True)
    digest=sha(lib)
    require(digest==args.bridge_sha.lower(),"wrong pinned candidate")
    require(sha(clip)==CLIP_SHA,"wrong authored silent MP4 fixture")
    out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False)
    report={"scope":"Wave5 public ABI and optional non-playing headless pixels, not native input or playback.",
            "bridge_sha256":digest,"media_sha256":CLIP_SHA,"abi_only":args.abi_only,"ok":False}
    try:
        with Host(lib,out) as host:
            Gate(host,report,clip.read_bytes()).run(args.abi_only)
        report["ok"]=True
        print(f"PASS Wave5: {len(report['state_proofs'])} owner proofs; "
              f"{len(report['refusals'])} refusals; {report['owner_events']} echoes; "
              f"{'ABI only' if args.abi_only else 'actual chart/lexer pixels in 3 palettes'}")
    except (AssertionError,OSError,RuntimeError) as err:
        report["failure"]=str(err)
        raise
    finally:
        (out/"receipt.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")


if __name__=="__main__":
    main()
