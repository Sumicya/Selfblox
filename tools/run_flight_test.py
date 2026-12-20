#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑飞行增强自测: 从 src/features/plane.luau 提取真实代码并执行测试模板。"""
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
TPL = ROOT / "tools" / "flight_test.lua"
MARK = "--@@FLIGHT@@"
START = "\t-- ── 飞行增强"
END = '\tfeature{ kind = "dump", key = "plane", dump = planeLines }'


def flight_section(text):
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if l.startswith(START))
        b = next(i for i, l in enumerate(lines) if l.startswith(END))
    except StopIteration:
        sys.exit("selfblox.lua 里找不到飞行段的起止行 (改了注释/feature 行的话, 同步改本脚本的 START/END)")
    if b <= a:
        sys.exit("飞行段的结束行在起始行之前")
    return "\n".join(lines[a:b + 1])


def verify_damage_guard_policy(source):
    """Static safety regression: only confirmed self ownership may block; hooks stay out of hangar/UI."""
    required = {
        "local ownership is recognized": "if localRef then return true end" in source,
        "confirmed foreign ownership is distinguished": "if foreignRef and evidence and complete then return false end" in source,
        "unknown ownership fails open": "return nil -- 归属不明/扫描不完整一律放行" in source,
        "only confirmed self ownership is blocked": "if not hit or owner ~= true then" in source,
        "damage hooks are gated by explicit airborne state": "snap ~= nil and snap.airborne == true" in source and "if not flying() then" in source,
        "damage hooks are restored outside flight": "离开飞行状态，已恢复 Damage 原函数" in source,
    }
    missing = [name for name, ok in required.items() if not ok]
    if missing:
        sys.exit("飞机不损坏安全回归失败: " + "; ".join(missing))
    print("GUARD_POLICY_OK: unknown/foreign calls pass; only confirmed self damage is blocked; hangar hooks are restored")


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
        source = f.read()
    verify_damage_guard_policy(source)
    section = flight_section(source)
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/flight_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    return run_luau_test(
        merged, executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="flight_test_", label="飞行段", success_marker="FLIGHT_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
