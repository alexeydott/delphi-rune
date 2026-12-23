"""Verify the ten shipped Gallery examples and the original Studio artwork.

Defaults to the source fixtures. --samples-dir may point at a clean release's
ribbon-samples; --guide can point at its docs/RIBBON-SURFACES.md. Supplying
--bridge tests the exact compiled loader and the guide's XML and JSON examples.
This is a source/ABI check, not a visual or mouse-input test.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = {"inspection", "publication", "drafting", "records", "icons", "surfaces",
           "mfc-fbx", "mfc-bim", "mfc-gadgets", "mfc-tulip"}
TARGET = b"Tools"
SCENE = b'{"name":"Root","kind":"form","w":920,"h":540,"children":[{"name":"Tools","kind":"ribbon","w":920,"h":136}]}'

def require(ok, text):
    if not ok:
        raise AssertionError(text)

def sha(b):
    return hashlib.sha256(b).hexdigest()

def bounded(p):
    require(p.is_file() and 0 < p.stat().st_size <= 1024 * 1024, str(p))
    return p.read_bytes()

def original_art(data):
    ids = {e.attrib["id"]: e for e in ET.fromstring(data).iter() if "id" in e.attrib}
    tree = ET.fromstring(data)
    require(len(ids) == sum("id" in e.attrib for e in tree.iter()), "duplicate occurrence")
    tiles = list(ids["surface_styles"].iter("item"))
    require([e.get("id") for e in tiles] == ["surface_vector", "surface_orbit", "surface_raster", "surface_bars"], "changed owner tile identity")
    vectors = [ET.fromstring(e.attrib["imageSvg"]) for e in tiles if "imageSvg" in e.attrib]
    require(len(vectors) == 3 and all(x.get("viewBox") == "0 0 32 24" and len(x) for x in vectors), "real vector content absent")
    art = bytes.fromhex(ids["surface_raster"].attrib["imagePng"])
    require(art.startswith(b"\x89PNG\r\n\x1a\n"), "not a PNG")
    pos, compressed, kinds = 8, [], []
    while pos < len(art):
        n = struct.unpack_from(">I", art, pos)[0]
        kind, payload = art[pos + 4:pos + 8], art[pos + 8:pos + 8 + n]
        require(pos + n + 12 <= len(art) and (zlib.crc32(kind + payload) & 0xFFFFFFFF)
                == struct.unpack_from(">I", art, pos + 8 + n)[0], "truncated or corrupt studio PNG")
        if kind == b"IHDR":
            require(struct.unpack(">IIBBBBB", payload) == (32, 24, 8, 6, 0, 0, 0), "PNG layout changed")
        elif kind == b"IDAT":
            compressed.append(payload)
        kinds.append(kind)
        pos += 12 + n
    require(kinds[0] == b"IHDR" and kinds[-1] == b"IEND" and compressed, "PNG chunks incomplete")
    stride = 32 * 4 + 1
    reader = zlib.decompressobj()
    raw = reader.decompress(b"".join(compressed), stride * 24 + 1)
    require(reader.eof and not reader.unused_data and not reader.unconsumed_tail, "unexpected size or trailing data in studio PNG")
    require(len(raw) == stride * 24 and all(raw[y * stride] == 0 for y in range(24)), "actual expected filter-zero image absent")
    palette = {tuple(raw[y * stride + 1 + x * 4:y * stride + 5 + x * 4]) for y in range(24) for x in range(32)}
    require(palette == {(0, 0, 0, 0), (239, 117, 86, 255), (45, 75, 111, 255), (145, 191, 185, 255)}, "original transparent four-color artwork changed")
    require(ids["surface_ink"].get("otherLabel") == "Use studio ink #8E3B63"
            and ids["surface_ink"].get("noneLabel") and ids["surface_ink"].get("automaticLabel"), "sample omitted distinct palette semantics")
    require([e.get("id") for e in ids["surface_undo"].findall("item")] == ["surface_move", "surface_rename", "surface_create"], "undo tape does not describe the example document")
    require(ids["surface_document"].get("label") == "Cover proof at (24, 12)", "undo source does not match model")
    require(ids["surface_picture_tools"].get("visible") == "false" and ids["surface_picture"] in list(ids["surface_picture_tools"]), "context must be revealed, not flattened")
    require(all(p.get("ref") in ids for p in ids["surface_quick"]), "unbound placement")
    require([p.get("tag") for p in ids["surface_recent"].findall("item")] == ["demo-cover", "demo-textile"], "recent must be fictional and owner supplied")
    return sha(art)

def test(samples, guide, library=None, pin=None):
    names = {p.stem.removeprefix("ribbon-sample-") for p in samples.glob("ribbon-sample-*.xml")}
    require(names == SAMPLES, f"expected all ten shipped XMLs, missing {SAMPLES-names}, extra {names-SAMPLES}")
    require((samples / "ribbon-sample-system-fonts-win.ribbonx").is_file(), "optional Windows-only sample was removed or turned into an automatic .xml")
    data = bounded(samples / "ribbon-sample-surfaces.xml")
    art_hash = original_art(data)
    md = bounded(guide).decode("utf-8")
    xml = re.findall(r"^~~~xml\n(.*?)\n~~~$", md.replace("\r\n","\n"), re.M|re.S)
    blocks = re.findall(r"^~~~json\n(.*?)\n~~~$", md.replace("\r\n","\n"), re.M|re.S)
    require(len(xml)==1 and len(blocks)==3,"the guide examples changed; verify them explicitly")
    ET.fromstring(xml[0]); bodies = [json.loads(value) for value in blocks]
    facts=dict(samples=sorted(names),studio_xml_sha256=sha(data),rgba_sha256=art_hash,original_svg_tiles=3)
    if library is None:
        require(not pin, "--bridge-sha256 requires --bridge")
        return facts
    from verify_mfc_ribbon_pascal import Bridge
    b = Bridge(library)
    require(not pin or b.sha256 == pin.lower(),"wrong DLL/SO")
    h = b.create(None, None)
    require(h,"no host")
    try:
        require(b.tree(h, SCENE) == 0, "could not mount Ribbon")
        require(b.load(h, TARGET, data) == 0, "packaged Studio XML rejected by exact bridge")
        s=b.state(h,TARGET)
        require(s["active_tab"]=="surface_home" and s["context_groups"]==["surface_picture_tools"],"unexpected initial tab")
        rows=s["controls"]["surface_styles"]["collection"]["entries"]
        require([i["icon"]["kind"] for i in rows]==["svg","svg","png","svg"] and bytes.fromhex(rows[2]["icon"]["png"])==bytes.fromhex(ET.fromstring(data).find(".//*[@id='surface_raster']").attrib["imagePng"]),"native importer lost actual PNG/SVGs")
        require(b.load(h,TARGET,xml[0].encode("utf-8"))==0, "the guide's authoring example is not importable")
        for patch in bodies:
            s=b.state(h,TARGET)
            wire=json.dumps(dict(generation=s["generation"],revision=s["revision"],**patch)).encode()
            require(b.patch(h,TARGET,wire)==0,f"guide patch rejected: {patch}")
        s=b.state(h,TARGET)
        require(s["active_tab"]=="picture" and s["backstage"]["open"] and s["backstage"]["active_page"]=="recent"
                and s["qat"]["position"]=="below" and [v["id"] for v in s["controls"]["undo"]["collection"]["entries"]]==["moveOp","resizeOp"],"guide end state wrong")
    finally:
        b.destroy(h)
    require(sha(library.read_bytes())==b.sha256,"DLL/SO changed")
    return dict(**facts,bridge_sha256=b.sha256,live_checked=["shipping-original-art","guide-load","guide-3-owner-transactions"])

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--samples-dir",type=Path,default=ROOT / "examples/pascal/RuneRibbonGallery/samples")
    parser.add_argument("--guide",type=Path,default=ROOT/"docs/RIBBON-SURFACES.md")
    parser.add_argument("--bridge",type=Path)
    parser.add_argument("--bridge-sha256")
    a=parser.parse_args()
    print(json.dumps(test(a.samples_dir,a.guide,a.bridge,a.bridge_sha256),sort_keys=True))

if __name__=="__main__":
    main()
