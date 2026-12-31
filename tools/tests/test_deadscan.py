#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.deadscan import scan_config_keys, scan_luau, scan_luau_group, source_views
from tools.luau_lexer import tokenize


class DeadscanLexicalViewTests(unittest.TestCase):
    def test_comments_and_strings_are_masked_without_shifting_lines(self):
        source = (
            'local x = "hiddenIdentifier" -- hiddenComment\n'
            '--[=[ anotherHiddenComment\n'
            'stillHidden ]=]\n'
            'local y = 1\n'
        )
        code, comment_free = source_views(source, tokenize(source))
        self.assertNotIn("hiddenIdentifier", code)
        self.assertNotIn("hiddenComment", code)
        self.assertNotIn("anotherHiddenComment", code)
        self.assertNotIn("stillHidden", code)
        self.assertIn("hiddenIdentifier", comment_free)
        self.assertEqual(code.count("\n"), source.count("\n"))

    def test_masking_preserves_exact_lf_and_crlf_positions(self):
        for newline in ("\n", "\r\n"):
            source = (
                'local hidden = "quoted text" -- comment' + newline
                + 'local live = 1' + newline
                + 'print(live)' + newline
            )
            code, comment_free = source_views(source, tokenize(source))
            expected = [i for i, char in enumerate(source) if char in "\r\n"]
            self.assertEqual([i for i, char in enumerate(code) if char in "\r\n"], expected)
            self.assertEqual([i for i, char in enumerate(comment_free) if char in "\r\n"], expected)
            self.assertEqual(len(code), len(source))
            self.assertEqual(len(comment_free), len(source))

    def test_interpolation_expression_remains_code(self):
        source = 'local s = `literal {Enum.Material.SmoothPlastic} tail`'
        code, _ = source_views(source, tokenize(source))
        self.assertIn("Enum", code)
        self.assertIn("SmoothPlastic", code)
        self.assertNotIn("literal", code)
        self.assertNotIn("tail", code)

    def test_config_keys_ignore_string_literal_contents(self):
        source = (
            'local note = \'save("ghost", 1) opt("ghost") key = "ghost" num = {"ghost"}\'\n'
            'local a = opt("real")\n'
            'save("real", 1)\n'
        )
        reads, saves = scan_config_keys(tokenize(source))
        self.assertEqual(reads, {"real"})
        self.assertEqual(saves, {"real"})

    def test_dynamic_config_keys_are_not_treated_as_static(self):
        source = 'save("prefix" .. suffix, 1); local x = opt("prefix" .. suffix)'
        reads, saves = scan_config_keys(tokenize(source))
        self.assertEqual(reads, set())
        self.assertEqual(saves, set())

    def test_feature_registration_save_field_is_a_write(self):
        source = 'feature{ kind = "cycle", key = "pchan", save = "pchan" }'
        reads, saves = scan_config_keys(tokenize(source))
        self.assertIn("pchan", reads)
        self.assertIn("pchan", saves)

    def test_config_keys_scan_interpolation_code(self):
        source = 'local s = `{opt("live")}`'
        reads, saves = scan_config_keys(tokenize(source))
        self.assertEqual(reads, {"live"})
        self.assertEqual(saves, set())

    def test_lexical_error_is_reported_as_diagnostic_not_dead_local(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "broken.luau"
            path.write_text('local x = "unterminated', encoding="utf-8")
            dead, writes = scan_luau(path)
        self.assertEqual(writes, [])
        self.assertEqual(len(dead), 1)
        self.assertIn("Luau 词法错误:", dead[0][1])
        self.assertNotIn("疑似死码", dead[0][1])

    def test_comments_inside_interpolation_are_masked(self):
        source = 'local s = `{Enum.Material.SmoothPlastic -- fakeMember\n + 1}`'
        code, _ = source_views(source, tokenize(source))
        self.assertIn("SmoothPlastic", code)
        self.assertNotIn("fakeMember", code)

    def test_group_scan_resolves_cross_file_locals(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = Path(tmp) / "first.luau"
            second = Path(tmp) / "second.luau"
            first.write_text("local shared = 1\n", encoding="utf-8")
            second.write_text("print(shared)\n", encoding="utf-8")
            dead, writes = scan_luau_group([first, second])
        self.assertEqual(dead, [])
        self.assertEqual(writes, [])

    def test_group_scan_reports_real_dead_local_with_source_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            first = Path(tmp) / "first.luau"
            second = Path(tmp) / "second.luau"
            first.write_text("local shared = 1\n", encoding="utf-8")
            second.write_text("local unused = 1\nprint(shared)\n", encoding="utf-8")
            dead, writes = scan_luau_group([first, second])
        self.assertEqual(dead, [(second, 1, "unused")])
        self.assertEqual(writes, [])


if __name__ == "__main__":
    unittest.main()
