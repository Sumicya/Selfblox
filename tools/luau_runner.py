#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Shared, bounded execution primitives for the repository's Luau checks."""
from pathlib import Path
import os
import re
import shutil
import subprocess


def resolve_executable(value=None, *, name="luau"):
    """Resolve an explicit path or PATH command; return an executable absolute path."""
    candidate = os.fspath(value) if value is not None else name
    if not candidate:
        return None
    path_like = os.path.isabs(candidate) or os.path.dirname(candidate) != ""
    if path_like:
        path = Path(candidate).expanduser()
        if not path.is_file() or not os.access(path, os.X_OK):
            return None
        return str(path.resolve())
    return shutil.which(candidate)


def run_tool(executable, arguments, *, cwd, timeout=180):
    """Run a tool with merged output and a hard timeout; convert OS failures to exit codes."""
    command = [os.fspath(executable), *(os.fspath(arg) for arg in arguments)]
    try:
        return subprocess.run(
            command, cwd=os.fspath(cwd), stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, errors="replace",
            timeout=timeout, check=False,
        )
    except subprocess.TimeoutExpired as exc:
        output = exc.stdout or ""
        if isinstance(output, bytes):
            output = output.decode("utf-8", "replace")
        return subprocess.CompletedProcess(
            command, 124, output + f"\nTIMEOUT: exceeded {timeout:g}s",
        )
    except OSError as exc:
        return subprocess.CompletedProcess(command, 126, f"EXEC_ERROR: {exc}")


def verify_runtime_version(root):
    """Require exactly one non-empty runtime VERSION declaration matching VERSION."""
    root = Path(root)
    declared = (root / "VERSION").read_text(encoding="utf-8").strip()
    source = (root / "selfblox.lua").read_text(encoding="utf-8")
    values = re.findall(r'^local VERSION = "([^"]*)"(?:\s*--[^\n]*)?\s*
    if not declared:
        raise ValueError("VERSION file is empty")
    if len(values) != 1:
        raise ValueError(f"runtime must contain exactly one VERSION declaration; found {len(values)}")
    if not values[0] or values[0] != declared:
        raise ValueError(f"VERSION mismatch: file {declared!r}, runtime {values[0]!r}")


def run_luau_test(source, *, executable, cwd, timeout=180, prefix="luau_test_",
                  label="Luau", success_marker=None, keep=False):
    """Write and run a temporary Luau test, enforce its success marker, and always clean up."""
    import tempfile

    fd, path = tempfile.mkstemp(prefix=prefix, suffix=".luau")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(source)
        print(f"{label} {source.count(chr(10)) + 1} 行 → {path}")
        result = run_tool(executable, [path], cwd=cwd, timeout=timeout)
        print(result.stdout, end="")
        if result.returncode:
            print(f"luau 退出码 {result.returncode}")
            return result.returncode
        if success_marker and success_marker not in result.stdout:
            print(f"自测未输出成功标记 {success_marker}")
            return 1
        return 0
    finally:
        if keep:
            print("保留: " + path)
        elif os.path.exists(path):
            os.unlink(path)
, source, re.MULTILINE)
    if not declared:
        raise ValueError("VERSION file is empty")
    if len(values) != 1:
        raise ValueError(f"runtime must contain exactly one VERSION declaration; found {len(values)}")
    if not values[0] or values[0] != declared:
        raise ValueError(f"VERSION mismatch: file {declared!r}, runtime {values[0]!r}")


def run_luau_test(source, *, executable, cwd, timeout=180, prefix="luau_test_",
                  label="Luau", success_marker=None, keep=False):
    """Write and run a temporary Luau test, enforce its success marker, and always clean up."""
    import tempfile

    fd, path = tempfile.mkstemp(prefix=prefix, suffix=".luau")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(source)
        print(f"{label} {source.count(chr(10)) + 1} 行 → {path}")
        result = run_tool(executable, [path], cwd=cwd, timeout=timeout)
        print(result.stdout, end="")
        if result.returncode:
            print(f"luau 退出码 {result.returncode}")
            return result.returncode
        if success_marker and success_marker not in result.stdout:
            print(f"自测未输出成功标记 {success_marker}")
            return 1
        return 0
    finally:
        if keep:
            print("保留: " + path)
        elif os.path.exists(path):
            os.unlink(path)
, source, re.MULTILINE)
    if not declared:
        raise ValueError("VERSION file is empty")
    if len(values) != 1:
        raise ValueError(f"runtime must contain exactly one VERSION declaration; found {len(values)}")
    if not values[0] or values[0] != declared:
        raise ValueError(f"VERSION mismatch: file {declared!r}, runtime {values[0]!r}")


def run_luau_test(source, *, executable, cwd, timeout=180, prefix="luau_test_",
                  label="Luau", success_marker=None, keep=False):
    """Write and run a temporary Luau test, enforce its success marker, and always clean up."""
    import tempfile

    fd, path = tempfile.mkstemp(prefix=prefix, suffix=".luau")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(source)
        print(f"{label} {source.count(chr(10)) + 1} 行 → {path}")
        result = run_tool(executable, [path], cwd=cwd, timeout=timeout)
        print(result.stdout, end="")
        if result.returncode:
            print(f"luau 退出码 {result.returncode}")
            return result.returncode
        if success_marker and success_marker not in result.stdout:
            print(f"自测未输出成功标记 {success_marker}")
            return 1
        return 0
    finally:
        if keep:
            print("保留: " + path)
        elif os.path.exists(path):
            os.unlink(path)
, source, re.MULTILINE)
    if not declared:
        raise ValueError("VERSION file is empty")
    if len(values) != 1:
        raise ValueError(f"runtime must contain exactly one VERSION declaration; found {len(values)}")
    if not values[0] or values[0] != declared:
        raise ValueError(f"VERSION mismatch: file {declared!r}, runtime {values[0]!r}")


def run_luau_test(source, *, executable, cwd, timeout=180, prefix="luau_test_",
                  label="Luau", success_marker=None, keep=False):
    """Write and run a temporary Luau test, enforce its success marker, and always clean up."""
    import tempfile

    fd, path = tempfile.mkstemp(prefix=prefix, suffix=".luau")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(source)
        print(f"{label} {source.count(chr(10)) + 1} 行 → {path}")
        result = run_tool(executable, [path], cwd=cwd, timeout=timeout)
        print(result.stdout, end="")
        if result.returncode:
            print(f"luau 退出码 {result.returncode}")
            return result.returncode
        if success_marker and success_marker not in result.stdout:
            print(f"自测未输出成功标记 {success_marker}")
            return 1
        return 0
    finally:
        if keep:
            print("保留: " + path)
        elif os.path.exists(path):
            os.unlink(path)
