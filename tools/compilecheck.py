#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""用 luau-compile 把 selfblox.lua 在 -O0 / -O1 / -O2 各编一遍, 任何一档编不过就退出 1。

为什么: Luau 一个函数里同时在作用域内的局部变量最多 200 个, 超了直接 CompileError; 脚本本身还没跑,
loadstring 就返回 nil —— 真机上的表现是「直连能访问到脚本, 但没菜单」, 执行器控制台什么都不说。
新一点的编译器在 -O1 / -O2 会回收已经用完的局部变量, 执行器自带的旧编译器回收得少, 所以三档都要过。
(-O0 一档最严: 在作用域里的全算。140 就是主块顶到 209 个、-O1/-O2 在新编译器上能过、在旧编译器上编不过。)

用法 (仓库根目录):
    python3 tools/compilecheck.py [--luau-compile /path/to/luau-compile] [selfblox.lua]
luau-compile: --luau-compile > 环境变量 LUAU_COMPILE > 和 luau 放在一起的 luau-compile > PATH 里的 luau-compile。
退出码: 0 = 三档都编得过; 1 = 有编不过的, 或找不到 luau-compile。
"""
import argparse
import os
import sys

try:
    from .luau_runner import resolve_executable, run_tool
except ImportError:
    from luau_runner import resolve_executable, run_tool

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "selfblox.lua")


def find_compiler(arg):
    configured = arg or os.environ.get("LUAU_COMPILE")
    if configured:
        return resolve_executable(configured)
    luau = resolve_executable(name="luau")
    if luau:
        sibling = os.path.join(os.path.dirname(luau), "luau-compile")
        resolved = resolve_executable(sibling)
        if resolved:
            return resolved
    return resolve_executable(name="luau-compile")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src", nargs="?", default=SRC)
    ap.add_argument("--luau-compile", default=None)
    ap.add_argument("--timeout", type=float, default=180.0, help="每档编译超时秒数")
    args = ap.parse_args()
    lc = find_compiler(args.luau_compile)
    if args.timeout <= 0:
        ap.error("--timeout 必须大于 0")
    if not lc:
        sys.exit("找不到 luau-compile: 用 --luau-compile 指定, 或设环境变量 LUAU_COMPILE, 或把它和 luau 放在同一个目录")
    if not os.path.isfile(args.src):
        sys.exit("找不到要编的文件: " + args.src)

    bad = 0
    for level in (0, 1, 2):
        r = run_tool(lc, ["-O%d" % level, args.src], cwd=os.getcwd(), timeout=args.timeout)
        out = r.stdout
        if r.returncode == 0 and "CompileError" not in out and "SyntaxError" not in out:
            print("ok   -O%d  %s" % (level, os.path.basename(args.src)))
            continue
        bad += 1
        msg = next((l for l in out.splitlines() if "Error" in l), out.strip()[:300] or "luau-compile 退出码 %d" % r.returncode)
        print("FAIL -O%d  %s" % (level, msg))
    if bad:
        print("compilecheck: %d 档编不过" % bad)
        return 1
    print("compilecheck: 三档都编得过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
