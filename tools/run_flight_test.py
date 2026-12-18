#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑飞行增强自测: 从 src/features/plane.luau 读取飞行增强子路径, 塞进 tools/flight_test.lua 的 --@@FLIGHT@@, 再用 luau 跑合并出来的临时文件。

用法 (仓库根目录):
    python3 tools/run_flight_test.py [--luau /path/to/luau]
luau 可执行文件: --luau > 环境变量 LUAU > PATH 里的 luau。
退出码: 0 = 全过 (FLIGHT_OK); 1 = 有失败或 luau 跑不起来。
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from luau_runner import resolve_executable, run_tool, verify_runtime_version

ROOT = Path(__file__).resolve().parents[1]
verify_runtime_version(ROOT)
import os
import shutil
import subprocess
import sys
import tempfile

SRC = os.path.join(ROOT, "src", "features", "plane.luau")
TPL = os.path.join(ROOT, "tools", "flight_test.lua")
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


def main():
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
        section = flight_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/flight_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    fd, path = tempfile.mkstemp(prefix="flight_test_", suffix=".lua")
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(merged)
    try:
        print("飞行段 %d 行 → %s" % (section.count("\n") + 1, path))
        r = run_tool(args.luau, [path], cwd=ROOT, timeout=args.timeout)
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            print("luau 退出码 %d" % r.returncode)
            return 1
        if "FLIGHT_OK" not in r.stdout: # 自测跑完但有失败项时 luau 自己还是退出 0, 所以退出码不够, 还得看有没有打印 OK 标记
            print("自测没打印 FLIGHT_OK: 有失败项")
            return 1
        return 0
    finally:
        if args.keep:
            print("保留: " + path)
        else:
            os.unlink(path)


if __name__ == "__main__":
    sys.exit(main())
