"""Regression coverage for timeline correlation; no GUI is required."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from compare import analyze, stats


class CorrelationTests(unittest.TestCase):
    def test_timer_attempt_cannot_rewrite_completed_frame(self):
        with TemporaryDirectory() as work:
            trace = Path(work) / "trace.csv"
            trace.write_text(
                "wall_ns,1000000000\n"
                "tier,90,Some(SoftwareCpu),None,\n"
                "stage,0,Begin,100\nstage,0,End,190\nframe,0,Drawn,189\n"
                "stage,0,Begin,310\nstage,0,End,400\n"
                "stage,1,Begin,500\nstage,1,End,600\nframe,1,Drawn,599\n"
                "stage,1,Begin,620\nstage,1,End,900\n"
                "present,1,720\n", encoding="utf-8"
            )
            p = analyze(trace, [("scroll", 1_000_000_000, 1_001_000_000)],
                        [("scroll", 1_000_080_000), ("scroll", 1_000_450_000),
                         ("scroll", 1_000_470_000)])["phases"]["scroll"]
            self.assertEqual(p["redraw"], [90, 100])
            self.assertEqual(p["input_response"], [110, 130])
            self.assertEqual(p["input_scanout"], [250])
            self.assertEqual(p["sent"], 3)

    def test_nearest_rank_p95_and_no_samples(self):
        self.assertEqual(stats([]), {"n": 0})
        self.assertEqual(stats([x*1000 for x in range(1,21)])["p95_ms"], 19.0)


if __name__ == "__main__":
    unittest.main()

