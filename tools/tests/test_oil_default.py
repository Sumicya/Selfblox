import re
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "src" / "features" / "plane.luau"


class OilDefaultTest(unittest.TestCase):
    """补油默认档 = 首版的「补满」: 液体油和氧化剂都顶到容量。"""

    def setUp(self):
        self.text = SRC.read_text(encoding="utf-8")

    def test_cycle_default_is_fill(self):
        m = re.search(r'key = "oil", save = "oil", def = "(\w+)"', self.text)
        self.assertIsNotNone(m)
        self.assertEqual(m.group(1), "fill")

    def test_runtime_fallback_is_fill(self):
        self.assertIn('F.oil or "fill"', self.text)
        self.assertNotIn('F.oil or "hold"', self.text)

    def test_no_oil_migration(self):
        self.assertNotIn("oilhold1", self.text)


if __name__ == "__main__":
    unittest.main()
