"""Independent solid-tile area witness, with no text/font confound.

The controlled region is 880 x 480 DIP (400 equal tiles), at scroll top.
The marker and Step are outside it. This verifies changed output pixels;
renderer damage/invalidated area must be recorded separately.
"""
import argparse
import json
from pathlib import Path
from PIL import Image, ImageChops
from visual_oracle import CLIENT, STEP_COUNTS, read

COLORS = ((0x29, 0x45, 0x62), (0x39, 0x51, 0x6c))
N = 400

def box(i, scale):
    row, col = divmod(i, 20)
    x, y = 30 + 44*col, 80 + 24*row
    return tuple(round(v*scale) for v in (x,y,x+44,y+24))

def check_images(images, dpi, threshold=6, min_fraction=.95):
    if len(images) != 5:
        raise ValueError("need baseline + 4 witness images")
    scale=dpi/96
    size=tuple(round(v*scale) for v in CLIENT)
    if any(im.size!=images[0].size or any(abs(a-b)>1 for a,b in zip(im.size,size)) for im in images):
        raise ValueError("inconsistent client pixels or DPI")
    parity=[0]*N
    errors, checks=[], []
    for k, image in enumerate(images):
        count=0 if k==0 else STEP_COUNTS[k-1]
        for i in range(count):
            parity[i]^=1
        color_bad=[]
        for i in range(N):
            l,t,r,b=box(i,scale)
            center=image.getpixel(((l+r)//2,(t+b)//2))
            if max(abs(a-b) for a,b in zip(center,COLORS[parity[i]]))>threshold:
                color_bad.append(i)
        if color_bad:
            errors.append(f"step {k}: center color mismatch for {len(color_bad)} tiles")
        if not k:
            checks.append(dict(step=0,color_mismatch=color_bad))
            continue
        bands=ImageChops.difference(images[k-1], image).split()
        magnitude=ImageChops.lighter(ImageChops.lighter(*bands[:2]),bands[2])
        actual_changed=0
        actual_total=0
        missing, unexpected=[], []
        for i in range(N):
            rect=box(i,scale)
            crop=magnitude.crop(rect)
            area=crop.width*crop.height
            changed=sum(crop.histogram()[threshold+1:])
            actual_changed+=changed
            actual_total+=area
            fraction=changed/area
            if i<count and fraction<min_fraction:
                missing.append([i,round(fraction,5)])
            elif i>=count and fraction>1-min_fraction:
                unexpected.append([i,round(fraction,5)])
        if missing or unexpected:
            errors.append(f"step {k}: not equivalent output area")
        checks.append(dict(step=k, requested_tiles=count, target_fraction=count/N,
                           changed_pixels=actual_changed, controlled_region_pixels=actual_total,
                           measured_fraction=actual_changed/actual_total,
                           color_mismatch=color_bad, missing=missing, unexpected=unexpected))
    return dict(pass_=not errors, dpi=dpi, client_px=images[0].size, checks=checks, errors=errors,
                note="solid tile pixel changes, not actual GPU/CPU render damage")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dpi",type=int,required=True)
    parser.add_argument("--out",type=Path)
    parser.add_argument("images",type=Path,nargs=5)
    args=parser.parse_args()
    if args.dpi<=0:parser.error("dpi must be positive")
    result=check_images([read(p) for p in args.images],args.dpi)
    payload=json.dumps(result,indent=2)
    if args.out:
        with args.out.open("x",encoding="utf-8") as file:file.write(payload)
    print(payload)
    return 0 if result["pass_"] else 1

if __name__=="__main__":
    raise SystemExit(main())
