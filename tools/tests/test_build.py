#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import subprocess
import sys
import unittest
from pathlib import Path

from tools.build import verify_version

ROOT = Path(__file__).resolve().parents[2]


class BuildTests(unittest.TestCase):
    def test_version_must_match_exactly_one_runtime_declaration(self):
        version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
        verify_version(f'local VERSION = "{version}"'.encode("utf-8"))
        with self.assertRaisesRegex(ValueError, "VERSION mismatch"):
            verify_version(b'local VERSION = "stale"')
        with self.assertRaisesRegex(ValueError, "exactly one"):
            verify_version(b'local VERSION = "one"\\nlocal VERSION = "two"')

    def test_generated_runtime_matches_ordered_sources(self):
        result = subprocess.run(
            [sys.executable, str(ROOT / "tools" / "build.py"), "--check"],
            cwd=ROOT, text=True, capture_output=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("BUILD_OK", result.stdout)


if __name__ == "__main__":
    unittest.main()
