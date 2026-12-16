#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Regression guards for the coroutine-scoped resource lifecycle."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORE = ROOT / "src" / "core.luau"


class LifecycleContractTests(unittest.TestCase):
    def test_hold_release_is_registered_in_current_scope(self):
        source = CORE.read_text(encoding="utf-8")
        self.assertIn("currentScope():defer(releaseOnClose)", source)
        self.assertNotRegex(source, r"\\bactiveScope\\s*:")

    def test_resource_registration_uses_coroutine_scope(self):
        source = CORE.read_text(encoding="utf-8")
        self.assertIn("local function currentScope()", source)
        self.assertIn("currentScope():defer(function()", source)
        self.assertIn("local owner = currentScope()", source)


if __name__ == "__main__":
    unittest.main()
