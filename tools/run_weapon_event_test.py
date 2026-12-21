#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""从 plane_weapons.luau 提取真实武器事件 helper，运行纯逻辑回归。"""
import argparse
import os
import sys
from pathlib import Path

try:
    from .luau_runner import resolve_executable, run_luau_test, verify_runtime_version
except ImportError:
    from luau_runner import resolve_executable, run_luau_test, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src" / "features" / "plane_weapons.luau"
TPL = ROOT / "tools" / "weapon_event_test.lua"
MARK = "--@@WEAPON_EVENTS@@"


def between(source, start, end):
    a = source.find(start)
    if a < 0:
        sys.exit(f"plane_weapons.luau 缺少起始标记: {start}")
    b = source.find(end, a + len(start))
    if b < 0:
        sys.exit(f"plane_weapons.luau 缺少结束标记: {end}")
    return source[a:b].strip()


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
    lines = source.splitlines()
    fire = next((line.strip() for line in lines if line.strip().startswith("local FIRE =")), None)
    wline = next((line.strip() for line in lines if line.strip().startswith("local function wLine(")), None)
    if not fire or not wline:
        sys.exit("plane_weapons.luau 缺少 FIRE / wLine 定义")
    helpers = [
        fire,
        wline,
        between(source, "local function verbInfo(v)", "local function wShot("),
        between(source, "local function shotInfo(v)", "local snapA, attrA, shotVerb"),
        between(source, "local function wRec(dir, verb, body)", "local function wFlush()"),
    ]
    with TPL.open(encoding="utf-8") as stream:
        template = stream.read()
    if template.count(MARK) != 1:
        sys.exit(f"tools/weapon_event_test.lua 必须恰有一个 {MARK}")
    return run_luau_test(
        template.replace(MARK, "\n\n".join(helpers)),
        executable=args.luau, cwd=ROOT, timeout=args.timeout,
        prefix="weapon_event_test_", label="武器事件逻辑", success_marker="WEAPON_EVENT_OK",
        keep=args.keep,
    )


if __name__ == "__main__":
    sys.exit(main())
