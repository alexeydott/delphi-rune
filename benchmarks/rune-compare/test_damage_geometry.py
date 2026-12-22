import unittest

from damage_geometry import analyze, bounds_px, union


class DamageTest(unittest.TestCase):
    def test_overlap_clipping_edge_and_duplicates(self):
        r=[(-10,-5,6,6),(4,4,10,10),(4,4,10,10),(10,0,20,1),(-1,4,4,5)]
        self.assertEqual(union(r,(0,0,10,10)),68)
        self.assertEqual(union(r,(2,2,6,6)),16)
        self.assertEqual(bounds_px(2/3,2/3,2/3,4/3,1.5),(1,1,2,3))

    def test_missing_is_not_zero_and_whole_is_not_inferred(self):
        rows=[["meta","diagnostic_damage","1"],["frame","2","encoded","85","20","20","96","0","7"],
              ["frame","2","encoded","86","20","20","96","0","8"],
              ["frame","2","encoded","87","20","20","96","0","9"],
              ["damage_geometry","2","7","whole","resize"],
              ["damage_geometry","2","8","rects","0"]]
        a,b,c=analyze(rows,[18,18,8,7])
        self.assertEqual([a["roi_redrawn_px"],b["client_redrawn_pct"],c["client_redrawn_px"]],[4,0,""])
        self.assertEqual(c["plan"],"unreported")

    def test_incomplete_or_wrong_frame_can_never_be_valid(self):
        f=["frame","10","encoded","200","20","20","96","0","11"]
        base=[["meta","diagnostic_damage","1"], f]
        for data in ([f],base+[f],base+[["damage_geometry","9","11","whole","a"]],
                     base+[["damage_geometry","10","11","rects","2"]],
                     base+[["error","bad trace"]],base+[["damage_rect","10","11","1","1","1","1"]]):
            with self.assertRaises(ValueError):
                analyze(data)


if __name__ == "__main__":
    unittest.main()
