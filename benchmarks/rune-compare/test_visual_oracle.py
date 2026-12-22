import unittest
from PIL import Image, ImageDraw
from visual_oracle import cell_box, check_pair, STEP_COUNTS, CLIENT

class WitnessTests(unittest.TestCase):
    def test_exact_changes_at_two_dpis(self):
        for dpi in [96,144]:
            scale=dpi/96
            image=Image.new("RGB",tuple(round(x*scale) for x in CLIENT),(21,26,34))
            for n in STEP_COUNTS:
                after=image.copy()
                draw=ImageDraw.Draw(after)
                for i in range(n):
                    x,y,_,_=cell_box(i,scale)
                    color=tuple(255-c for c in image.getpixel((x+1,y+1)))
                    draw.rectangle((x+1,y+1,x+4,y+4),fill=color)
                self.assertTrue(check_pair(image,after,dpi,n)["pass_"])
                image=after
    def test_wrong_indices_rejected(self):
        image=Image.new("RGB",CLIENT,(0,0,0))
        after=image.copy()
        x,y,_,_=cell_box(1,1)
        ImageDraw.Draw(after).rectangle((x,y,x+2,y+2),fill=(255,255,255))
        actual=check_pair(image,after,96,1)
        self.assertFalse(actual["pass_"])
        self.assertEqual(actual["missing"],[0])
        self.assertEqual(actual["unexpected"],[1])
    def test_size_mismatch(self):
        with self.assertRaises(ValueError):
            check_pair(Image.new("RGB",CLIENT),Image.new("RGB",(800,600)),96,1)

if __name__ == "__main__":
    unittest.main()
