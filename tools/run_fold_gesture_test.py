#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""从 core/runtime.luau 提取真实标题栏手势状态机并运行回归。"""
import argparse
import os
import sys
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src" / "core" / "runtime.luau"
TPL = ROOT / "tools" / "fold_gesture_test.lua"
MARK = "--@@FOLD_GESTURE@@"


def main():
    verify_runtime_version(ROOT)
    ap = argparse.ArgumentParser()
    ap.add_argument("--luau", default=os.environ.get("LUAU"))
    ap.add_argument("--timeout", type=float, default=60.0)
    ap.add_argument("--keep", action="store_true")
    args = ap.parse_args()
    args.luau = resolve_executable(args.luau)
    if not args.luau:
        sys.exit("找不到 luau: 用 --luau 指定, 或设环境变量 LUAU, 或把 luau 放进 PATH")
    if args.timeout <= 0:
        ap.error("--timeout 必须大于 0")

    source = SRC.read_text(encoding="utf-8")
    start, end = "local function tap(i)", "local function hum()"
    a, b = source.find(start), source.find(end)
    if a < 0 or b < 0 or b <= a:
        sys.exit("core/runtime.luau 缺少标题栏手势 helper")
    helpers = source[a:b].strip()
    template = TPL.read_text(encoding="utf-8")
    if template.count(MARK) != 1:
        sys.exit(f"tools/fold_gesture_test.lua 必须恰有一个 {MARK}")
    return run_luau_test(
        template.replace(MARK, helpers),
        executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="fold_gesture_test_", label="顶栏折叠手势", success_marker="FOLD_GESTURE_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
