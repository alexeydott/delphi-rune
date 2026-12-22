from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from check_fps_trace import inspect_trace


class TraceTest(unittest.TestCase):
    def check(self, data, idle=True):
        with TemporaryDirectory() as work:
            path = Path(work) / "trace.csv"
            path.write_text(data, encoding="utf-8")
            return inspect_trace(path, idle)

    def test_idle_uses_completed_paints_not_wakes(self):
        r = self.check("clock,monotonic_us_from_open\nframe,1,Painted,200\n"
                       "frame,2,Skipped,300\nfps,1000100,100,1,1\n"
                       "fps,1200100,200100,0,1\n")
        self.assertTrue(r["pass"])
        self.assertEqual((r["exact_samples"], r["counted_frames"]), (2, 1))

    def test_bad_rate_is_not_accepted(self):
        r = self.check("wall_ns,100000\nframe,1,Drawn,100\n"
                       "fps,1000050,50,2,1\nfps,1100150,100150,0,1\n")
        self.assertFalse(r["pass"])

    def test_distinguishes_rounding_at_boundary(self):
        r = self.check("wall_ns,100000\nframe,1,Drawn,100\n"
                       "fps,1000100,100,1,1\nfps,1100150,100150,0,1\n")
        self.assertTrue(r["pass"])
        self.assertEqual(r["timestamp_rounded_samples"], 1)

    def test_rejects_mixed_frame_origins(self):
        r = self.check("wall_ns,100000\nframe,1,Drawn,100\nframe,2,Painted,200\n"
                       "fps,1000050,50,2,2\nfps,1100150,100150,0,2\n")
        self.assertFalse(r["pass"])


if __name__ == "__main__":
    unittest.main()

