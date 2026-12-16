#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.luau_lexer import LexError, tokenize


class LuauLexerTests(unittest.TestCase):
    def words(self, source):
        return [t.text for t in tokenize(source) if t.kind == "id"]

    def test_long_comments_accept_arbitrary_equals(self):
        source = (
            "local a = 1 --[[ Enum.Bad.One ]]\n"
            "local b = 2 --[=[ Enum.Bad.Two ]=]\n"
            "local c = 3 --[==[ Enum.Bad.Three ]==]\n"
        )
        tokens = tokenize(source)
        self.assertEqual(self.words(source), ["local", "a", "local", "b", "local", "c"])
        self.assertEqual(sum(t.kind == "comment" for t in tokens), 3)

    def test_long_strings_preserve_body_and_line_positions(self):
        source = "local s = [==[first\nsecond]==]\nEnum.Good.Item"
        tokens = tokenize(source)
        literal = next(t for t in tokens if t.kind == "string")
        enum = next(t for t in tokens if t.text == "Enum")
        self.assertEqual(literal.value, "first\nsecond")
        self.assertEqual((literal.line, literal.end_line), (1, 2))
        self.assertEqual(enum.line, 3)

    def test_short_string_escapes_do_not_end_literal(self):
        tokens = tokenize(r'''local s = "quote: \" and slash: \\"; Enum.Good.Item''')
        self.assertEqual([t.text for t in tokens if t.text == "Enum"], ["Enum"])

    def test_varargs_and_concat_are_distinct(self):
        symbols = [t.text for t in tokenize("function f(...) return ... .. x end") if t.kind == "symbol"]
        self.assertEqual(symbols.count("..."), 2)
        self.assertIn("..", symbols)

    def test_interpolation_scans_code_and_ignores_braces_in_strings(self):
        source = 'local s = `x {f("}", {v = Enum.Good.Item}) -- comment { ignored\n + 1} y`'
        tokens = tokenize(source)
        self.assertEqual([t.text for t in tokens if t.text == "Enum"], ["Enum"])
        self.assertEqual(sum(t.text == "{" for t in tokens), 2)
        self.assertEqual(sum(t.text == "}" for t in tokens), 2)

    def test_interpolated_string_delimiters_are_separate_tokens(self):
        tokens = tokenize('local s = `literal {x} tail`')
        self.assertEqual(sum(t.kind == "string_delim" for t in tokens), 2)
        self.assertEqual([t.text for t in tokens if t.text == "x"], ["x"])

    def test_nested_interpolation(self):
        source = 'local s = `outer {f(`inner {Enum.Good.Item}`)} end`'
        self.assertEqual(self.words(source).count("Enum"), 1)

    def test_unterminated_constructs_fail_with_location(self):
        for source in ("--[=[ no close", "[==[ no close", '"no close', "`no close", "`{f(1)"):
            with self.subTest(source=source):
                with self.assertRaises(LexError) as caught:
                    tokenize(source)
                self.assertGreaterEqual(caught.exception.line, 1)
                self.assertGreaterEqual(caught.exception.column, 1)

    def test_token_offsets_are_monotonic(self):
        tokens = tokenize("local x = 1\nlocal y = `{x + 2}`")
        previous = 0
        for token in tokens:
            self.assertGreaterEqual(token.start, previous)
            self.assertGreaterEqual(token.end, token.start)
            previous = token.end


if __name__ == "__main__":
    unittest.main()
