#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""跑「志」页自测: 把 selfblox.lua 的「志」段抠出来, 塞进 tools/log_test.lua 的 --@@LOG@@, 再用 luau 跑合并出来的临时文件。

用法 (仓库根目录):
    python3 tools/run_log_test.py [--luau /path/to/luau]
luau 可执行文件: --luau > 环境变量 LUAU > PATH 里的 luau。
退出码: 0 = 全过 (LOG_OK); 1 = 有失败或 luau 跑不起来。
"""
# 版本一致: VERSION 文件 == selfblox.lua 里的常量 (156 漏升过, 面板冒充旧版; 157 起每套测试先核对)
import pathlib as _pl, re as _re
_vf = _pl.Path("VERSION").read_text().strip()
_m = _re.search(r'local VERSION = "([^"]+)"', _pl.Path("selfblox.lua").read_text())
assert _m and _m.group(1) == _vf, f"VERSION 不一致: 文件 {_vf} vs 代码 {_m.group(1) if _m else '?'}"


import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "selfblox.lua")
TPL = os.path.join(ROOT, "tools", "log_test.lua")
MARK = "--@@LOG@@"
START = "(function() -- ═════════ 志:"
PAGE = re.compile(r'\s*feature\{ kind = "page", id = "(\w+)"')
FEAT = re.compile(r'\s*feature\{(.*)')
LABEL = re.compile(r'label = "([^"]*)"')
# 录制相关的控件 (139 起全在志页): 清单里每个都应该只在志页出现一次
MOVED = ["重扫", "写报告", "发侦听", "收侦听", "全录", "抓GC表", "自动 5s", "清空记录",
         "武器诊断 (开一炮, 看差在哪)", "探针"]


def check_moved(lines):
    """按清单顺序数一遍每个控件落在哪一页; 录制相关的那 10 个应该只在志页。"""
    page, where = None, {}
    for l in lines:
        m = PAGE.match(l)
        if m:
            page = m.group(1)
            continue
        m = FEAT.match(l)
        if m and page:
            lab = LABEL.search(m.group(1))
            if lab:
                where.setdefault(lab.group(1), []).append(page)
    bad = ["%s: %s" % (lab, where.get(lab, [])) for lab in MOVED if where.get(lab, []) != ["log"]]
    if bad:
        sys.exit("录制相关的控件应该只在志页 (log) 出现一次: " + "; ".join(bad))


def log_section(text):
    lines = text.split("\n")
    try:
        a = next(i for i, l in enumerate(lines) if l.startswith(START))
    except StopIteration:
        sys.exit("selfblox.lua 里找不到「志」段的起始行 (改了注释的话, 同步改本脚本的 START)")
    b = next((i for i in range(a + 1, len(lines)) if lines[i] == "end)();"), None)
    if b is None:
        sys.exit("selfblox.lua 里找不到「志」段自己的收尾行 (顶格的一行 end)();)")
    if not any(l.startswith('\tfeature{ kind = "page", id = "log"') for l in lines[a + 1:b]):
        sys.exit("「志」段里没有志页自己的页行 (feature{ kind = \"page\", id = \"log\" …)")
    check_moved(lines)
    return "\n".join(lines[a + 1:b])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--luau", default=os.environ.get("LUAU") or shutil.which("luau"))
    ap.add_argument("--keep", action="store_true", help="保留合并出来的临时文件 (打印路径)")
    args = ap.parse_args()
    if not args.luau or not os.path.isfile(args.luau):
        sys.exit("找不到 luau: 用 --luau 指定, 或设环境变量 LUAU, 或把 luau 放进 PATH")

    with open(SRC, encoding="utf-8") as f:
        section = log_section(f.read())
    with open(TPL, encoding="utf-8") as f:
        tpl = f.read()
    if tpl.count(MARK) != 1:
        sys.exit("tools/log_test.lua 里应该正好有一行 " + MARK)
    merged = tpl.replace(MARK, section)

    fd, path = tempfile.mkstemp(prefix="log_test_", suffix=".lua")
    with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
        f.write(merged)
    try:
        print("「志」段 %d 行 → %s" % (section.count("\n") + 1, path))
        r = subprocess.run([args.luau, path], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            print("luau 退出码 %d" % r.returncode)
            return 1
        if "LOG_OK" not in r.stdout: # 自测跑完但有失败项时 luau 自己还是退出 0, 所以退出码不够, 还得看有没有打印 OK 标记
            print("自测没打印 LOG_OK: 有失败项")
            return 1
        return 0
    finally:
        if args.keep:
            print("保留: " + path)
        else:
            os.unlink(path)


if __name__ == "__main__":
    sys.exit(main())
