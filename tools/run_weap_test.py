#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑飞机页武器段自测，并验证武器段仍作为独立安装器由飞机页调用。"""
import argparse
import json
import os
import sys
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src" / "features" / "plane_weapons.luau"
PLANE = ROOT / "src" / "features" / "plane.luau"
MANIFEST = ROOT / "src" / "manifest.json"
TPL = ROOT / "tools" / "weap_test.lua"
MARK = "--@@WEAP@@"
START = "-- ═════════ 武:"
END = "-- ═════════ 武 完"
BODY = "\t-- ── 武段主体 ──"


def weap_section(text):
    """武器段的函数体 (不含依赖表头与 return 两行), 并核对飞机页仍以显式上下文调用它。"""
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if START in l and l.startswith("local function installPlaneWeapons(P)"))
        b = next(i for i in range(a + 1, len(lines)) if END in lines[i] and lines[i].startswith("end"))
        m = next(i for i in range(a + 1, b) if lines[i] == BODY)
        r = next(i for i in range(m + 1, b) if lines[i] == "\treturn weapStatus")
    except StopIteration:
        sys.exit("plane_weapons.luau 里找不到武器段的起止行或主体标记 (改了注释的话, 同步改本脚本的 START/END/BODY)")
    if r != b - 1:
        sys.exit("武段主体应以 return weapStatus 结束")
    body = lines[m + 1:r]
    if not body or not all(l.startswith("\t\t") for l in body if l.strip()):
        sys.exit("武器段的函数体应该缩进两级")
    pressure = PLANE.read_text(encoding="utf-8")
    if "local weapStatus" not in pressure or "weapStatus = installPlaneWeapons({" not in pressure:
        sys.exit("plane.luau 里缺少 weapStatus 前向声明或 installPlaneWeapons 调用")
    if "weapStatus = function" not in "\n".join(body):
        sys.exit("武器段里没有给 weapStatus 赋值")
    sources = json.loads(MANIFEST.read_text(encoding="utf-8"))["sources"]
    if "src/features/plane_weapons.luau" not in sources or "src/features/plane.luau" not in sources:
        sys.exit("manifest 缺少 plane_weapons.luau 或 plane.luau")
    if sources.index("src/features/plane_weapons.luau") > sources.index("src/features/plane.luau"):
        sys.exit("plane_weapons.luau 必须排在 plane.luau 之前, 飞机页才能在安装时调用它")
    return "\n".join(body)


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
        section = weap_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/weap_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    return run_luau_test(
        merged, executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="weap_test_", label="武器段", success_marker="WEAP_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
