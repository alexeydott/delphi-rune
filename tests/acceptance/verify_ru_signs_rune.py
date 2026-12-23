"""Pixel oracle for the pinned 332-sign fixture, not a font/format capability claim.
Usage: python verify_ru_signs_rune.py --dll ... --assets ... --out NEW_DIRECTORY
"""
import argparse
import ctypes as C
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageChops

FAMILY = 'RuSignsFont Hybrid'
EXPECTED_SHA = '236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12'

def check(condition, msg):
    if not condition:
        raise RuntimeError(msg)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('dll', 'assets', 'out'):
        parser.add_argument('--' + name, type=Path, required=True)
    opt = parser.parse_args()
    opt.out.mkdir(parents=True, exist_ok=False)
    b = (opt.assets / 'RuSignsFont-Regular.ttf').read_bytes()
    cat = json.loads((opt.assets / 'signs-catalog.json').read_text('utf-8-sig'))
    check(cat['ttf_sha256'] == hashlib.sha256(b).hexdigest() == EXPECTED_SHA,
          'Font fixture mismatch')
    ent = cat['signs']
    check(len(ent) == 332, 'Catalog fixture mismatch')
    d = C.CDLL(str(opt.dll.resolve()))
    d.rune_bridge_register_font_v1.argtypes=[C.c_void_p,C.c_size_t,C.c_char_p]
    data=C.create_string_buffer(b)
    reg=lambda n: d.rune_bridge_register_font_v1(data,len(b),n.encode())
    check(reg('Wrong Face') == -3 and reg('Inter') == 2, 'Wrong/reserved family was not refused')
    check(reg(FAMILY) == reg(FAMILY) == 0, 'Registration or idempotent retry failed')
    check(d.rune_bridge_register_font_v1(None,len(b),b'X') == -1, 'Expected null refusal')
    d.rune_host_create.argtypes=[C.c_void_p,C.c_void_p]; d.rune_host_create.restype=C.c_void_p
    h=d.rune_host_create(None,None); check(h, 'Cannot create Rune host')
    d.rune_bridge_load_tree.argtypes=[C.c_void_p,C.c_char_p]
    d.rune_bridge_render_headless_png.argtypes=[C.c_void_p,C.c_uint32,C.c_uint32,C.c_char_p]
    d.rune_host_destroy.argtypes=[C.c_void_p];d.rune_host_destroy.restype=C.c_int32
    w,step,nx=56,48,6; cw=w*2
    try:
        def render(entries, negative, path):
            dims=(cw*nx,step*((len(entries)+nx-1)//nx))
            root=dict(name='font',kind='form',w=dims[0],h=dims[1],fill='#ffffffff',children=[])
            for i,v in enumerate(entries):
                raw,pua=v['code'],v['pua']
                pua=chr(pua if isinstance(pua,int) else int(pua.replace('U+',''),16))
                for j,txt in enumerate((raw,pua)):
                    root['children'].append(dict(name=f't{i}_{j}',kind='label',x=(i%nx)*cw+w*j,
                          y=(i//nx)*step,w=w,h=step,text=txt,font_family=FAMILY,font_size=36,ligatures=not(j or negative)))
            rc=d.rune_bridge_load_tree(h,json.dumps(root).encode())
            check(rc==0,f'load tree: {rc}')
            rc=d.rune_bridge_render_headless_png(h,*dims,str(path.resolve()).encode())
            check(rc==0,f'render: {rc}')
            with Image.open(path) as im: return im.convert('RGB')
        im=render(ent,False,opt.out/'liga-pua.png')
        selected=[ent[i] for i in [0,1,2,9,10,26,137,331]]
        ng=render(selected,True,opt.out/'liga-off-pua.png')
        check(reg(FAMILY)==0 and reg('Unregistered Late Family')==2,'Late registration/lifecycle contract broken')
    finally:
        if d.rune_host_destroy(h) != 0: raise RuntimeError("idle host was not consumed")
    def pair(src,i):
        x=(i%nx)*cw;y=(i//nx)*step
        return [src.crop((x+j*w,y,x+(j+1)*w,y+step)) for j in range(2)]
    equal=0;uni=set();color=[];empty=[];diff=[]
    for i,e in enumerate(ent):
        a,b=pair(im,i)
        if ImageChops.difference(a,b).getbbox() is None: equal+=1
        else: diff.append(e['code'])
        uni.add(hashlib.sha256(a.tobytes()).digest())
        colors=set(a.get_flattened_data() if hasattr(a,"get_flattened_data") else a.getdata())
        if any(max(c)-min(c)>44 for c in colors): color.append(e['code'])
        if len(colors)<3: empty.append(e['code'])
    off=[e['code'] for i,e in enumerate(selected) if ImageChops.difference(*pair(ng,i)).getbbox()]
    report=dict(total=len(ent),identical_raster_pairs=equal,unique_raw_rasters=len(uni),strongly_chromatic=len(color),
        chromatic_codes=color,different=diff,empty=empty,disabled_liga_changed=off,
        expected_font_sha256=EXPECTED_SHA,dll_sha256=hashlib.sha256(opt.dll.read_bytes()).hexdigest())
    (opt.out/'result.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    signature = hashlib.sha256('\n'.join(color).encode()).hexdigest()
    check(signature=='111f166c9f6401472912f56578143a6fbd99364ecb03f2f8ecf62c3d4e819e51', 'Unexpected per-glyph chromatic signature')
    check((equal,len(uni),len(color)) == (332,332,255) and not empty and len(off)==len(selected),
          f'quality gate failed, inspect {opt.out / "result.json"}: {equal}, {len(uni)}, {len(color)}, {len(off)}')
    print(f'PASS: 332 identical nonempty unique pairs, 255 strongly chromatic, {len(off)} GSUB-off negatives')

if __name__ == '__main__':
    main()
