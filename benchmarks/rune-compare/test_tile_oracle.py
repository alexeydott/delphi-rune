import unittest
from PIL import Image, ImageDraw
from tile_oracle import box, check_images, COLORS, N
from visual_oracle import STEP_COUNTS, CLIENT

def fixture(dpi,wrong=False):
    scale=dpi/96
    bits=[0]*N
    images=[]
    for step,count in enumerate((0,*STEP_COUNTS)):
        for i in range(count):
            bits[i]^=1
        if wrong and step==1:
            bits[3]^=1
        im=Image.new("RGB",tuple(round(x*scale) for x in CLIENT),(21,26,34))
        d=ImageDraw.Draw(im)
        for i in range(N):
            x,y,r,b=box(i,scale)
            d.rectangle((x,y,r-1,b-1),fill=COLORS[bits[i]])
        images.append(im)
    return images

class TileTests(unittest.TestCase):
    def test_exact_area(self):
        for dpi in (96,144):
            result=check_images(fixture(dpi),dpi)
            self.assertTrue(result["pass_"])
            for c,n in zip(result["checks"][1:],STEP_COUNTS):
                self.assertEqual(c["measured_fraction"],n/N)
    def test_extra_tile(self):
        self.assertFalse(check_images(fixture(144,True),144)["pass_"])

if __name__=="__main__":unittest.main()
