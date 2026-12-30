import re
import unittest
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "src" / "features" / "plane.luau"


class OilDefaultTest(unittest.TestCase):
    """无限油默认档必须是不扣: 补满会灌氧化剂改质量, 真机上表现为失控。"""

    def setUp(self):
        self.text = SRC.read_text(encoding="utf-8")

    def test_no_fill_fallback(self):
        self.assertNotIn('F.oil or "fill"', self.text)

    def test_fallback_is_hold(self):
        self.assertIn('F.oil or "hold"', self.text)

    def test_cycle_default_is_hold(self):
        m = re.search(r'key = "oil", save = "oil", def = "(\w+)"', self.text)
        self.assertIsNotNone(m)
        self.assertEqual(m.group(1), "hold")

    def test_one_time_migration_to_hold(self):
        self.assertIn('saved.oil, saved.oilhold1 = "hold", true', self.text)


if __name__ == "__main__":
    unittest.main()
