#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑飞机页「武器」段自测: 把 selfblox.lua 的武器段抠出来, 塞进 tools/weap_test.lua 的 --@@WEAP@@, 再用 luau 跑合并出来的临时文件。

用法 (仓库根目录):
    python3 tools/run_weap_test.py [--luau /path/to/luau]
luau 可执行文件: --luau > 环境变量 LUAU > PATH 里的 luau。
退出码: 0 = 全过 (WEAP_OK); 1 = 有失败或 luau 跑不起来。
"""
# 版本一致: VERSION 文件 == selfblox.lua 里的常量 (156 漏升过, 面板冒充旧版; 157 起每套测试先核对)
import pathlib as _pl, re as _re
_vf = _pl.Path("VERSION").read_text().strip()
_m = _re.search(r'local VERSION = "([^"]+)"', _pl.Path("selfblox.lua").read_text())
assert _m and _m.group(1) == _vf, f"VERSION 不一致: 文件 {_vf} vs 代码 {_m.group(1) if _m else '?'}"


import argparse
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "selfblox.lua")
TPL = os.path.join(ROOT, "tools", "weap_test.lua")
MARK = "--@@WEAP@@"
START = "-- ═════════ 武:"
END = "-- ═════════ 武 完"
PAGE = 'feature{ kind = "page", id = "'


def weap_section(text):
    """武器段的函数体 (不含 do / end 两行), 并核对它在文件里的位置: 必须在飞机页里。"""
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if START in l and l.lstrip().startswith("local function installWeapons()"))
        b = next(i for i in range(a + 1, len(lines)) if END in lines[i] and lines[i].lstrip().startswith("end"))
    except StopIteration:
        sys.exit("selfblox.lua 里找不到武器段的起止行 (改了注释的话, 同步改本脚本的 START/END)")
    if not lines[a].startswith("\t") or lines[a].startswith("\t\t") or not lines[b].startswith("\t") or lines[b].startswith("\t\t"):
        sys.exit("武器段的起止行应该是飞机段里的一级语句 (一个制表符开头)")
    if not lines[a + 1].startswith("\t\t"):
        sys.exit("武器段的函数体应该缩进两级 (在飞机段里面)")
    prev = next((l for l in reversed(lines[:a]) if PAGE in l), None)
    nxt = next((l for l in lines[b + 1:] if PAGE in l), None)
    if prev is None or '"plane"' not in prev:
        sys.exit("武器段前面最近的页不是飞机页 (plane): 段里的控件会落到别的页上")
    if nxt is None or '"grab"' not in nxt:
        sys.exit("武器段后面最近的页不是抓 (grab): 武器段应该在飞机段的最后")
    if not any(lines[i].strip() == "installWeapons()" for i in range(b + 1, min(b + 4, len(lines)))):
        sys.exit("武器段的 end 后面没有 installWeapons(): 段没有装上")
    if not any("local weapStatus" in l for l in lines[:a]):
        sys.exit("飞机段里没有 weapStatus 的前向声明 (飞机页状态行用)")
    if "weapStatus = function" not in "\n".join(lines[a:b]):
        sys.exit("武器段里没有给 weapStatus 赋值")
    return "\n".join(lines[a + 1:b])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--luau", default=os.environ.get("LUAU") or shutil.which("luau"))
    ap.add_argument("--keep", action="store_true", help="保留合并出来的临时文件 (打印路径)")
    args = ap.parse_args()
    if not args.luau or not os.path.isfile(args.luau):
        sys.exit("找不到 luau: 用 --luau 指定, 或设环境变量 LUAU, 或把 luau 放进 PATH")

    with open(SRC, encoding="utf-8") as f:
        section = weap_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/weap_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    fd, path = tempfile.mkstemp(prefix="weap_test_", suffix=".lua")
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(merged)
    try:
        print("武器段 %d 行 → %s" % (section.count("\n") + 1, path))
        r = subprocess.run([args.luau, path], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            print("luau 退出码 %d" % r.returncode)
            return 1
        if "WEAP_OK" not in r.stdout: # 自测跑完但有失败项时 luau 自己还是退出 0, 所以退出码不够, 还得看有没有打印 OK 标记
            print("自测没打印 WEAP_OK: 有失败项")
            return 1
        return 0
    finally:
        if args.keep:
            print("保留: " + path)
        else:
            os.unlink(path)


if __name__ == "__main__":
    sys.exit(main())
