#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑「动」页速度模块自测，直接加载 movement.luau 的 installMovement(C)。"""
import argparse
import os
import sys
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src" / "features" / "movement.luau"
TPL = ROOT / "tools" / "moc_test.lua"
MARK = "--@@MOC@@"


def moc_section(text):
    if not text.startswith("local function installMovement(C)") or not text.rstrip().endswith("installMovement(C)"):
        sys.exit("src/features/movement.luau 缺少显式上下文工厂或安装调用")
    return text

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
        section = moc_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/moc_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    return run_luau_test(
        merged, executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="moc_test_", label="「动」段", success_marker="MOC_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
