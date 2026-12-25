#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑飞机 dump 的自动日志差分自测: 从 plane.luau 提取 logFmt 并执行。"""
import argparse
import os
import sys
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src" / "features" / "plane.luau"
TPL = ROOT / "tools" / "plane_log_test.lua"
MARK = "--@@PLANELOG@@"
START = "\tlocal logFmt = {}"
END = "\tlocal function envKey"


def log_section(text):
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if l.startswith(START))
        b = next(i for i, l in enumerate(lines) if l.startswith(END))
    except StopIteration:
        sys.exit("plane.luau 里找不到 logFmt 段 (改了声明的话, 同步改本脚本的 START/END)")
    if b <= a:
        sys.exit("logFmt 段结束行在起始行之前")
    section = "\n".join(lines[a:b])
    for wired in ("logFmt.diff(lastUI", "logFmt.diff(lastAim", "logFmt.esc(full", "logFmt.esc(d:GetFullName()"):
        if wired not in text:
            sys.exit("planeLines/uiSummary/uiAimSummary 未接到 " + wired)
    return section


def main():
    verify_runtime_version(ROOT)
    ap = argparse.ArgumentParser()
    ap.add_argument("--luau", default=os.environ.get("LUAU"))
    ap.add_argument("--timeout", type=float, default=180.0, help="Luau 自测超时秒数")
    ap.add_argument("--keep", action="store_true", help="保留合并出来的临时文件 (打印路径)")
    args = ap.parse_args()
    args.luau = resolve_executable(args.luau)
    if args.timeout <= 0:
        ap.error("--timeout 必须大于 0")
    if not args.luau:
        sys.exit("找不到 luau: 用 --luau 指定, 或设环境变量 LUAU, 或把 luau 放进 PATH")

    with open(SRC, encoding="utf-8") as f:
        section = log_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/plane_log_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    return run_luau_test(
        merged, executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="plane_log_test_", label="飞机日志差分", success_marker="PLANE_LOG_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
