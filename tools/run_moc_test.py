#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑「动」页速度模块自测: 把 selfblox.lua 的「动」段抠出来, 塞进 tools/moc_test.lua 的 --@@MOC@@, 再用 luau 跑合并出来的临时文件。

用法 (仓库根目录):
    python3 tools/run_moc_test.py [--luau /path/to/luau]
luau 可执行文件: --luau > 环境变量 LUAU > PATH 里的 luau。
退出码: 0 = 全过 (MOC_OK); 1 = 有失败或 luau 跑不起来。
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
TPL = os.path.join(ROOT, "tools", "moc_test.lua")
MARK = "--@@MOC@@"
START = "local function installMovement(C) --"


def moc_section(text):
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if l.startswith(START))
    except StopIteration:
        sys.exit("selfblox.lua 里找不到「动」段的起始行 (改了注释的话, 同步改本脚本的 START)")
    b = next((i for i in range(a + 1, len(lines)) if lines[i] == "installMovement(C)"), None)
    if b is None:
        sys.exit("selfblox.lua 里找不到「动」模块的显式安装调用")
    return "\n".join(lines[a + 1:b])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--luau", default=os.environ.get("LUAU") or shutil.which("luau"))
    ap.add_argument("--keep", action="store_true", help="保留合并出来的临时文件 (打印路径)")
    args = ap.parse_args()
    if not args.luau or not os.path.isfile(args.luau):
        sys.exit("找不到 luau: 用 --luau 指定, 或设环境变量 LUAU, 或把 luau 放进 PATH")

    with open(SRC, encoding="utf-8") as f:
        section = moc_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/moc_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    fd, path = tempfile.mkstemp(prefix="moc_test_", suffix=".lua")
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(merged)
    try:
        print("「动」段 %d 行 → %s" % (section.count("\n") + 1, path))
        r = subprocess.run([args.luau, path], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            print("luau 退出码 %d" % r.returncode)
            return 1
        if "MOC_OK" not in r.stdout: # 自测跑完但有失败项时 luau 自己还是退出 0, 所以退出码不够, 还得看有没有打印 OK 标记
            print("自测没打印 MOC_OK: 有失败项")
            return 1
        return 0
    finally:
        if args.keep:
            print("保留: " + path)
        else:
            os.unlink(path)


if __name__ == "__main__":
    sys.exit(main())
