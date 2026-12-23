"""Fixture-specific video pixel oracle for the real Wave5 Atlas viewport.

No decoder or app state is consulted here. The input must be actual RGB
pixels from the displayed *video slot*, not from a file thumbnail, control
label, or the whole screenshot. Self-test uses the authored raw picture
generator only and never counts as native playback.
"""
from __future__ import annotations

import argparse
from dataclasses import asdict, dataclass
import importlib.util
import json
from pathlib import Path
from statistics import median

SOURCE_W, SOURCE_H = 192, 108


@dataclass(frozen=True)
class Picture:
    phase: str
    sky_rgb: tuple[int, int, int]
    fixed_reticle_hits: int
    moving_disc_x: float
    moving_disc_y: float
    exposure_progress: float
    rect: tuple[int, int, int, int]


def fit_video(viewport):
    """Integer 16:9 fit, viewport x0/y0/x1/y1 in witness physical pixels."""
    x,y,r,b=viewport
    w,h=r-x,b-y
    if w<70 or h<45:
        raise AssertionError(f"real video viewport too small: {viewport}")
    scale=min(w/SOURCE_W,h/SOURCE_H)
    if scale<.4:
        raise AssertionError(f"actual media picture too small for reticle: {viewport}")
    aw,ah=round(SOURCE_W*scale),round(SOURCE_H*scale)
    left=x+(w-aw)//2
    top=y+(h-ah)//2
    return left,top,left+aw,top+ah


def picture(rgb, width, height, viewport, *, already_fitted=False):
    """Recognize the authored sky, fixed reticle, moving disc and exposure strip."""
    if len(rgb)!=width*height*3:
        raise AssertionError("RGB witness stride/size differs from actual capture")
    x,y,r,b=viewport if already_fitted else fit_video(viewport)
    if not (0<=x<r<=width and 0<=y<b<=height):
        raise AssertionError(f"video witness outside owned frame: {(x,y,r,b)}")
    if min((r-x)/SOURCE_W,(b-y)/SOURCE_H)<.4:
        raise AssertionError("fitted video rect too small for a reliable reticle")
    if abs((r-x)*SOURCE_H-(b-y)*SOURCE_W) > 2*SOURCE_W:
        raise AssertionError("selected capture is not the 16:9 video picture")
    fw,fh=r-x,b-y

    def pixel(sx,sy):
        px=x+int((sx+.5)*fw/SOURCE_W)
        py=y+int((sy+.5)*fh/SOURCE_H)
        i=3*(py*width+px)
        return rgb[i],rgb[i+1],rgb[i+2]

    sky=[pixel(sx,sy) for sx in (49,67,86,109,128,147,168) for sy in (3,6,9,12)]
    rs,gs,bs=(round(median(c[i] for c in sky)) for i in range(3))
    if bs-gs>18 and bs-rs>30:
        phase="blue"
    elif rs-gs>32 and gs-bs>10:
        phase="amber"
    elif abs(bs-gs)<17 and gs-rs>22:
        phase="green"
    else:
        raise AssertionError(f"picture lacks a recognized authored sky phase: {(rs,gs,bs)}")

    def white(c):
        return min(c)>150 and max(c)-min(c)<55

    # Look for both horizontal and vertical legs, not an arbitrary white dot.
    cross=sum(white(pixel(sx,sy)) for sx,sy in
              ((14,11),(18,12),(22,11),(12,15),(13,18),(12,20)))
    if cross<4 or white(pixel(18,18)):
        raise AssertionError(f"picture does not contain the fixed reticle: {cross}/6")

    def warm(c):
        a,b,c=c
        return a>172 and b>139 and a-c>35 and b-c>27

    disk=[(sx,sy) for sx in range(6,187,2) for sy in range(14,58,2)
          if warm(pixel(sx,sy))]
    if len(disk)<32:
        raise AssertionError(f"no actual moving disk in media capture: {len(disk)} samples")
    disk_x=median(q[0] for q in disk)/SOURCE_W
    disk_y=median(q[1] for q in disk)/SOURCE_H
    exposed=sum(warm(pixel(sx,97)) for sx in range(14,178))
    if exposed<2:
        raise AssertionError("picture lacks the authored exposure strip")
    return Picture(phase,(rs,gs,bs),cross,disk_x,disk_y,exposed/164,(x,y,r,b))


def ordering(first, middle, late=None):
    """Require independent spatial progression, not just changing title/time."""
    witnesses=[first,middle]+([late] if late is not None else [])
    expected=["blue","amber","green"][:len(witnesses)]
    if [q.phase for q in witnesses]!=expected:
        raise AssertionError(f"not the ordered authored media phases: {witnesses}")
    for a,b in zip(witnesses,witnesses[1:]):
        if not (b.moving_disc_x-a.moving_disc_x>.14 and
                b.exposure_progress-a.exposure_progress>.13):
            raise AssertionError(f"media pixels do not advance along the authored clip: {a} -> {b}")


def self_test():
    fixture=Path(__file__).resolve().parents[1]/"fixtures/generate_observatory_clip.py"
    spec=importlib.util.spec_from_file_location("observatory_raw_fixture",fixture)
    m=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    stamps=[picture(m.frame(i),SOURCE_W,SOURCE_H,(0,0,SOURCE_W,SOURCE_H))
            for i in (5,29,49)]
    ordering(*stamps)
    padding=b"\0"*(SOURCE_W*66*3)
    boxed=picture(padding+m.frame(29)+padding,192,240,(0,0,192,240))
    if boxed.phase!="amber" or boxed.rect!=(0,66,192,174) or boxed.moving_disc_x!=stamps[1].moving_disc_x:
        raise AssertionError("observer was confused by non-video letterbox")
    try:
        picture(bytes((24,55,94))*SOURCE_W*SOURCE_H,SOURCE_W,SOURCE_H,
                (0,0,SOURCE_W,SOURCE_H))
    except AssertionError as bad:
        if "reticle" not in str(bad):
            raise
    else:
        raise AssertionError("a solid still with no reticle passed the pixel oracle")
    print(json.dumps({"scope":"raw oracle self-test; no decoder or native GUI",
                      "witnesses":[asdict(q) for q in stamps]},indent=2))


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test",action="store_true",required=True)
    parser.parse_args()
    self_test()
