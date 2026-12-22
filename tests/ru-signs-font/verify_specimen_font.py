"""Verify the bundled RuSignsFont specimen's manifest, cmap and liga table.

This verifies font DATA, not whether a particular runtime actually loads and
shapes the font. Runtime GUI witness remains a separate acceptance gate.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
from fontTools.ttLib import TTFont

def verify(root):
    specimen=(root/"specimen.html").read_text(encoding="utf-8")
    signs=json.loads(re.search(r"var SIGNS = (\[.*?\]);",specimen).group(1))
    manifest=json.loads((root/"build_manifest.json").read_text(encoding="utf-8"))
    font_path=root/"RuSignsFont-Regular.ttf"
    sha=hashlib.sha256(font_path.read_bytes()).hexdigest()
    if sha!=manifest["ttf_sha256"]:
        raise ValueError("TTF hash mismatch")
    if len(signs)!=len({a[0] for a in signs}) or len(signs)!=len({a[1] for a in signs}):
        raise ValueError("duplicate code or PUA")
    if {tuple(a) for a in signs}!={(a["code"],a["pua"]) for a in manifest["glyphs"]}:
        raise ValueError("HTML and manifest disagree")
    with TTFont(font_path) as f:
        cmap=f.getBestCmap(); gsub=f["GSUB"].table; rules={}
        idx={i for record in gsub.FeatureList.FeatureRecord if record.FeatureTag=="liga" for i in record.Feature.LookupListIndex}
        for i in idx:
            lookup=gsub.LookupList.Lookup[i]
            if lookup.LookupType!=4:
                raise ValueError("unexpected liga lookup type")
            for t in lookup.SubTable:
                for start, matches in t.ligatures.items():
                    for lig in matches:
                        key=(start,*lig.Component)
                        if key in rules and rules[key]!=lig.LigGlyph:
                            raise ValueError("conflicting ligature")
                        rules[key]=lig.LigGlyph
        compact=[]
        for code,pua in sorted(signs,key=lambda x:tuple(map(int,x[0].split(".")))):
            if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*",code):
                raise ValueError("invalid code")
            glyph=cmap[pua]
            if rules.get(tuple(cmap[ord(ch)] for ch in code))!=glyph:
                raise ValueError(f"{code}: liga and direct PUA disagree")
            compact.append(dict(code=code,pua=pua,glyph=glyph))
        if len(compact)!=manifest["sign_count"] or len(rules)!=len(compact):
            raise ValueError("unexpected sign/ligature count")
        return dict(catalog_version=1,ttf_sha256=sha,ttf_family=f["name"].getDebugName(1),
                    font_style=f["name"].getDebugName(2),sign_count=len(compact),
                    font_glyph_count=len(f.getGlyphOrder()),color_tables=[s for s in ("COLR","CPAL","SVG ") if s in f],
                    colr_version=f["COLR"].version if "COLR" in f else None,
                    liga_count=len(rules),signs=compact)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture",type=Path)
    parser.add_argument("--out",type=Path,required=True)
    opt=parser.parse_args()
    result=verify(opt.fixture)
    with opt.out.open("x",encoding="utf-8") as file:
        json.dump(result,file,ensure_ascii=False,indent=2);file.write("\n")
    print(f"{result['sign_count']} entries, {result['liga_count']} ligatures, {result['font_glyph_count']} glyphs, verified TTF SHA-256 {result['ttf_sha256']}")

if __name__=="__main__":main()
