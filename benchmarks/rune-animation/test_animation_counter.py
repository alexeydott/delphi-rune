"""No GUI: synthetic observed titles, same-QPC Drawn trace, tight negative controls."""

import unittest

from animation_counter import audit, possible_rolling, valid_total_window


class CounterTests(unittest.TestCase):
    def trace(self, mode):
        return {
            "meta": {"qpc_frequency": "1000", "mode": mode},
            "frame": [
                (t, "painted" if mode == "fmx" else "encoded", i, 1)
                for i, t in enumerate(range(100, 3001, 50))
            ],
        }

    def test_exact_rolling_support_includes_interior(self):
        self.assertIn(3, possible_rolling([500, 1000, 1100, 1500], 1000, 1600, 1000))

    def test_fmx_and_rune(self):
        for mode in ("fmx", "rune"):
            t = self.trace(mode)
            d = {
                "measurement": [1000, 3000],
                "idle": {"after": [4600, 5500]},
                "foreground": [
                    {"tick": 1601, "title": "20 FPS painted"},
                    {"tick": 4650, "title": "0 FPS painted"},
                ],
            }
            self.assertEqual(audit(t, d)["status"], "consistent")
            d["foreground"][0]["title"] = "200 FPS painted"
            self.assertEqual(audit(t, d)["status"], "inconsistent_with_sampling_bounds")

    def test_total_latched_count(self):
        self.assertEqual(valid_total_window([10, 20, 30], 2, 5, 50), (20, 29))
        self.assertIsNone(valid_total_window([10, 20], 2, 1, 18))

    def test_missing_publications_are_not_fabricated(self):
        self.assertEqual(
            audit(self.trace("bridge"), {"foreground": [], "measurement": [0, 0]})[
                "status"
            ],
            "inconclusive",
        )

    def test_real_bucket_and_false_rate(self):
        t = self.trace("bridge")
        ss = []
        for tick in range(600, 5201, 200):
            count = (
                0 if tick < 1000 else 19 if tick < 2000 else 39 if tick < 3000 else 59
            )
            rate = 0 if tick < 1000 or tick >= 4000 else 19.0 if tick < 2000 else 20.0
            ss.append(
                {
                    "tick": tick,
                    "title_read_begin": tick - 1,
                    "title": f"Rune Animation - Bridge | {rate} FPS drawn | frames {count}",
                }
            )
        d = {
            "foreground": ss,
            "measurement": [1000, 3000],
            "idle": {"after": [4500, 5300]},
        }
        self.assertEqual(audit(t, d)["status"], "consistent")
        for s in ss:
            if 2000 <= s["tick"] < 3000:
                s["title"] = s["title"].replace("20.0", "95.0")
        self.assertEqual(audit(t, d)["status"], "inconsistent_with_sampling_bounds")


if __name__ == "__main__":
    unittest.main()
