#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Luau lexical scanner shared by static-analysis tools.

This is a lexer, not a complete Luau parser. It preserves source positions,
recognizes long-bracket delimiters and scans code inside interpolated strings.
Unsupported syntax remains tokenized conservatively; malformed strings/comments
raise LexError rather than silently shifting the scan.
"""
from dataclasses import dataclass
import re


@dataclass(frozen=True)
class Token:
    kind: str
    text: str
    start: int
    end: int
    line: int
    column: int
    end_line: int
    end_column: int
    value: str = ""


class LexError(ValueError):
    def __init__(self, message: str, line: int, column: int):
        super().__init__(f"{message} at {line}:{column}")
        self.message = message
        self.line = line
        self.column = column


class Lexer:
    # Longest first: ... must not be split into .. and .
    OPERATORS = (
        "...", "..=", "//=", "==", "~=", "<=", ">=", "+=", "-=", "*=",
        "/=", "%=", "^=", "::", "->", "//", "..", "??", "?.",
    )

    def __init__(self, source: str):
        self.source = source
        self.length = len(source)
        self.index = 0
        self.line = 1
        self.column = 1
        self.tokens = []

    def _advance(self, end: int) -> None:
        chunk = self.source[self.index:end]
        newlines = chunk.count("\n")
        if newlines:
            self.line += newlines
            self.column = len(chunk.rsplit("\n", 1)[-1]) + 1
        else:
            self.column += len(chunk)
        self.index = end

    def _emit(self, kind: str, start: int, line: int, column: int,
              value: str = "") -> None:
        self.tokens.append(Token(
            kind, self.source[start:self.index], start, self.index,
            line, column, self.line, self.column, value,
        ))

    def _long_open(self, position: int):
        match = re.match(r"\[(=*)\[", self.source[position:])
        if not match:
            return None, None
        return match.group(0), match.group(1)

    def _long_body(self, comment: bool = False, token_start=None) -> None:
        start, line, column = token_start or (self.index, self.line, self.column)
        opener, equals = self._long_open(self.index)
        if opener is None:
            raise LexError("invalid long-bracket opener", line, column)
        closer = "]" + equals + "]"
        body_start = self.index + len(opener)
        end = self.source.find(closer, body_start)
        if end < 0:
            label = "long comment" if comment else "long string"
            raise LexError(f"unterminated {label}", line, column)
        value = self.source[body_start:end]
        self._advance(end + len(closer))
        self._emit("comment" if comment else "string", start, line, column, value)

    def _short_string(self) -> None:
        start, line, column = self.index, self.line, self.column
        quote = self.source[self.index]
        self._advance(self.index + 1)
        body_start = self.index
        while self.index < self.length:
            char = self.source[self.index]
            if char == quote:
                body_end = self.index
                value = self.source[body_start:body_end]
                self._advance(self.index + 1)
                self._emit("string", start, line, column, value)
                return
            if char == "\\":
                if self.index + 1 >= self.length:
                    raise LexError("unterminated string escape", self.line, self.column)
                # Escaped newline is legal and still advances the source line.
                self._advance(self.index + 2)
                continue
            if char == "\n":
                raise LexError("newline in short string", self.line, self.column)
            self._advance(self.index + 1)
        raise LexError("unterminated short string", line, column)

    def _backtick_string(self) -> None:
        start, line, column = self.index, self.line, self.column
        self._advance(self.index + 1)  # opening backtick
        self._emit("string_delim", start, line, column)
        chunk_start, chunk_line, chunk_column = self.index, self.line, self.column
        while self.index < self.length:
            char = self.source[self.index]
            if char == "`":
                if self.index > chunk_start:
                    value = self.source[chunk_start:self.index]
                    self._emit("string", chunk_start, chunk_line, chunk_column, value)
                start, line, column = self.index, self.line, self.column
                self._advance(self.index + 1)
                self._emit("string_delim", start, line, column)
                return
            if char == "\\":
                if self.index + 1 >= self.length:
                    raise LexError("unterminated backtick escape", self.line, self.column)
                self._advance(self.index + 2)
                continue
            if char == "{":
                if self.index > chunk_start:
                    value = self.source[chunk_start:self.index]
                    self._emit("string", chunk_start, chunk_line, chunk_column, value)
                start, line, column = self.index, self.line, self.column
                self._advance(self.index + 1)
                self._emit("symbol", start, line, column)
                self._scan_interpolation()
                chunk_start, chunk_line, chunk_column = self.index, self.line, self.column
                continue
            self._advance(self.index + 1)
        raise LexError("unterminated interpolated string", chunk_line, chunk_column)

    def _skip_space_comments(self) -> None:
        while self.index < self.length:
            char = self.source[self.index]
            if char.isspace():
                self._advance(self.index + 1)
                continue
            if self.source.startswith("--", self.index):
                opener, _ = self._long_open(self.index + 2)
                if opener is not None:
                    start, line, column = self.index, self.line, self.column
                    self._advance(self.index + 2)
                    self._long_body(comment=True, token_start=(start, line, column))
                else:
                    start, line, column = self.index, self.line, self.column
                    end = self.source.find("\n", self.index)
                    self._advance(self.length if end < 0 else end)
                    self._emit("comment", start, line, column)
                continue
            break

    def _scan_interpolation(self) -> None:
        """Scan expression tokens up to its matching }, respecting nested braces."""
        depth = 0
        while self.index < self.length:
            self._skip_space_comments()
            if self.index >= self.length:
                break
            char = self.source[self.index]
            if char == "}" and depth == 0:
                start, line, column = self.index, self.line, self.column
                self._advance(self.index + 1)
                self._emit("symbol", start, line, column)
                return
            if char == "{":
                start, line, column = self.index, self.line, self.column
                self._advance(self.index + 1)
                self._emit("symbol", start, line, column)
                depth += 1
                continue
            if char == "}":
                start, line, column = self.index, self.line, self.column
                self._advance(self.index + 1)
                self._emit("symbol", start, line, column)
                depth -= 1
                continue
            self._scan_one()
        raise LexError("unterminated interpolation", self.line, self.column)

    def _scan_number(self) -> None:
        start, line, column = self.index, self.line, self.column
        if self.source.startswith(("0x", "0X"), self.index):
            self._advance(self.index + 2)
            while self.index < self.length and (
                self.source[self.index].isalnum() or self.source[self.index] == "_"
            ):
                self._advance(self.index + 1)
        elif self.source.startswith(("0b", "0B"), self.index):
            self._advance(self.index + 2)
            while self.index < self.length and self.source[self.index] in "01_":
                self._advance(self.index + 1)
        else:
            while self.index < self.length and (
                self.source[self.index].isdigit() or self.source[self.index] == "_"
            ):
                self._advance(self.index + 1)
            if (self.index < self.length and self.source[self.index] == "."
                    and not self.source.startswith("..", self.index)):
                self._advance(self.index + 1)
                while self.index < self.length and (
                    self.source[self.index].isdigit() or self.source[self.index] == "_"
                ):
                    self._advance(self.index + 1)
            if self.index < self.length and self.source[self.index] in "eE":
                self._advance(self.index + 1)
                if self.index < self.length and self.source[self.index] in "+-":
                    self._advance(self.index + 1)
                while self.index < self.length and (
                    self.source[self.index].isdigit() or self.source[self.index] == "_"
                ):
                    self._advance(self.index + 1)
        self._emit("number", start, line, column)

    def _scan_one(self) -> None:
        self._skip_space_comments()
        if self.index >= self.length:
            return
        char = self.source[self.index]
        if char in "\"'":
            self._short_string()
            return
        if char == "`":
            self._backtick_string()
            return
        if char == "[" and self._long_open(self.index)[0] is not None:
            self._long_body(comment=False)
            return
        if char.isalpha() or char == "_":
            start, line, column = self.index, self.line, self.column
            self._advance(self.index + 1)
            while self.index < self.length and (
                self.source[self.index].isalnum() or self.source[self.index] == "_"
            ):
                self._advance(self.index + 1)
            self._emit("id", start, line, column)
            return
        if char.isdigit() or (
            char == "." and self.index + 1 < self.length
            and self.source[self.index + 1].isdigit()
        ):
            self._scan_number()
            return
        start, line, column = self.index, self.line, self.column
        for operator in self.OPERATORS:
            if self.source.startswith(operator, self.index):
                self._advance(self.index + len(operator))
                self._emit("symbol", start, line, column)
                return
        self._advance(self.index + 1)
        self._emit("symbol", start, line, column)

    def tokenize(self):
        while self.index < self.length:
            self._scan_one()
        self.tokens.append(Token(
            "eof", "", self.length, self.length,
            self.line, self.column, self.line, self.column,
        ))
        return self.tokens


def tokenize(source: str):
    return Lexer(source).tokenize()
