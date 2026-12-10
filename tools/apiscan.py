#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""拿 Roblox 官方 API dump 核对 selfblox.lua 里用到的类 / 属性 / 事件 / 方法 / 枚举 / 服务。

真机上「取一个不存在的属性」本身就会抛错, 加载期取一次整份脚本就不加载 (131 / 132 就是这么死的:
UserInputService.KeyboardInputBegan 不存在)。本脚本把这一类错误在提交前找出来。

用法 (仓库根目录):
    python3 tools/apiscan.py --api /path/to/API-Dump.json [selfblox.lua]
API dump 不进仓库 (7 MB+), 自己下一份:
    gh api 'repos/MaximumADHD/Roblox-Client-Tracker/contents/API-Dump.json?ref=roblox' \
        -H 'Accept: application/vnd.github.raw' > /tmp/API-Dump.json
退出码: 0 = 没有问题; 1 = 有问题或读不到 dump。

查什么:
    · Enum.X.Y                      X 是枚举, Y 是它的项
    · game:GetService("X")          X 是带 Service 标签的类
    · mk("Class", { 属性 = ... })   Class 存在, 每个属性都是这个类 (含父类) 的 Property
    · 类型已知的变量上的 .成员 / :方法   成员在这个类 (含父类) 上存在
    · 类型未知的变量上的 PascalCase 成员  只在「任何类上都没有这个名字」时列出来给人看
不查什么:
    · 不做类型推断: 变量被赋过认不出的值就不查它 (宁漏勿误报)
    · Vector3 / CFrame / RaycastParams 这些数据类型不在 dump 的 Classes 里, 它们的成员只会出现在「给人看」那一段
    · 动态拼出来的类名 / 属性名 (字符串拼接) 查不到
"""
import argparse
import collections
import json
import os
import re
import sys

ap = argparse.ArgumentParser()
ap.add_argument("src", nargs="?", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "selfblox.lua"))
ap.add_argument("--api", default=os.environ.get("ROBLOX_API_DUMP"), help="API-Dump.json 的路径 (或设环境变量 ROBLOX_API_DUMP)")
args = ap.parse_args()
if not args.api or not os.path.isfile(args.api):
    sys.exit("找不到 API dump: 用 --api 指定, 或设环境变量 ROBLOX_API_DUMP (怎么下见本文件开头)")

d = json.load(open(args.api, encoding="utf-8"))
classes = {c["Name"]: c for c in d["Classes"]}
enums = {e["Name"]: {i["Name"] for i in e["Items"]} for e in d["Enums"]}


def members_of(name):
    out = set()
    while name and name in classes:
        for m in classes[name]["Members"]:
            out.add((m["Name"], m["MemberType"]))
        name = classes[name].get("Superclass")
    return out


M = {n: members_of(n) for n in classes}
ALL = {m for n in classes for (m, _) in M[n]}
services = {n for n, c in classes.items() if "Service" in (c.get("Tags") or [])}

# ── 词法: 去掉注释, 保留字符串 ────────────────────────────────────────────────
src = open(args.src, encoding="utf-8").read()
toks = []  # (kind, text, line)  kind: id / str / num / op
i, n, line = 0, len(src), 1
while i < n:
    c = src[i]
    if c == "\n":
        line += 1
        i += 1
        continue
    if c in " \t\r":
        i += 1
        continue
    if src.startswith("--", i):
        if src.startswith("--[[", i):
            j = src.find("]]", i)
            line += src.count("\n", i, j)
            i = j + 2
        else:
            j = src.find("\n", i)
            i = n if j < 0 else j
        continue
    m = re.match(r"\[(=*)\[", src[i:])
    if m:
        close = "]" + m.group(1) + "]"
        j = src.find(close, i)
        body = src[i:j + len(close)]
        line += body.count("\n")
        toks.append(("str", body, line))
        i = j + len(close)
        continue
    if c in "\"'`":
        j = i + 1
        while j < n:
            if src[j] == "\\":
                j += 2
                continue
            if src[j] == c:
                break
            if src[j] == "\n":
                line += 1
            j += 1
        toks.append(("str", src[i + 1:j], line))
        i = j + 1
        continue
    if c.isalpha() or c == "_":
        j = i
        while j < n and (src[j].isalnum() or src[j] == "_"):
            j += 1
        toks.append(("id", src[i:j], line))
        i = j
        continue
    if c.isdigit():
        j = i
        while j < n and (src[j].isalnum() or src[j] == "."):
            j += 1
        toks.append(("num", src[i:j], line))
        i = j
        continue
    two = src[i:i + 2]
    if two in ("..", "==", "~=", "<=", ">=", "+=", "-=", "*=", "/=", "%=", "^=", "::", "->"):
        toks.append(("op", two, line))
        i += 2
        continue
    if src.startswith("...", i):
        toks.append(("op", "...", line))
        i += 3
        continue
    toks.append(("op", c, line))
    i += 1


def is_op(k, s):
    return k < len(toks) and toks[k][0] == "op" and toks[k][1] == s


def is_id(k, s):
    return k < len(toks) and toks[k][0] == "id" and toks[k][1] == s


problems = []


def bad(ln, what):
    problems.append((ln, what))


# ── 变量 → 类 ────────────────────────────────────────────────────────────────
varmap = {"workspace": "Workspace", "game": "DataModel", "me": "Player", "Lighting": "Lighting", "cam0": "Camera"}
unknown = set()


def infer(k):
    """从 toks[k] 开始的表达式推断类型; 认不出返回 (None, k)。"""
    if is_id(k, "game") and is_op(k + 1, ":") and is_id(k + 2, "GetService") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
        return toks[k + 4][1], k + 5
    if is_id(k, "mk") and is_op(k + 1, "(") and toks[k + 2][0] == "str":
        return toks[k + 2][1], k + 3
    if is_id(k, "Instance") and is_op(k + 1, ".") and is_id(k + 2, "new") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
        return toks[k + 4][1], k + 5
    if is_id(k, "workspace") and is_op(k + 1, ".") and is_id(k + 2, "CurrentCamera"):
        return "Camera", k + 3
    if is_id(k, "root") and is_op(k + 1, "("):
        return "BasePart", k + 2
    if is_id(k, "hum") and is_op(k + 1, "("):
        return "Humanoid", k + 2
    if toks[k][0] == "id" and is_op(k + 1, ":") and is_id(k + 2, "FindFirstChildOfClass") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
        return toks[k + 4][1], k + 5
    if toks[k][0] == "id" and is_op(k + 1, ".") and is_id(k + 2, "Character"):
        return "Model", k + 3
    if toks[k][0] == "id" and is_op(k + 1, ".") and is_id(k + 2, "CurrentCamera"):
        return "Camera", k + 3
    return None, k


for k, (kind, text, line) in enumerate(toks):
    if kind != "id":
        continue
    if is_op(k + 1, "=") and not is_op(k + 2, "="):
        cls, _ = infer(k + 2)
        if cls is None:
            unknown.add(text)
        else:
            varmap.setdefault(text, cls)
    elif is_id(k - 1, "local") and not is_op(k + 1, "="):  # local a, b, c = expr
        j, names = k, [text]
        while is_op(j + 1, ",") and toks[j + 2][0] == "id":
            names.append(toks[j + 2][1])
            j += 2
        cls = infer(j + 2)[0] if is_op(j + 1, "=") else None
        for nm in names:
            if cls is None:
                unknown.add(nm)
            else:
                varmap.setdefault(nm, cls)
for nm in unknown:
    varmap.pop(nm, None)


# ── 逐项核对 ─────────────────────────────────────────────────────────────────
def table_keys(k):
    """toks[k] 是 '{': 返回 (顶层键列表, '}' 的下标)。"""
    depth, keys, j = 0, [], k
    while j < len(toks):
        kind, text, line = toks[j]
        if kind == "op" and text in "({[":
            depth += 1
        elif kind == "op" and text in ")}]":
            depth -= 1
            if depth == 0:
                return keys, j
        elif depth == 1 and kind in ("id", "str") and is_op(j + 1, "=") and not is_op(j + 2, "="):
            keys.append((text, line))
        j += 1
    return keys, j


def has_member(cls, name):
    return any(m == name for (m, _) in M[cls])


global_unknown = collections.defaultdict(list)
k = 0
while k < len(toks):
    kind, text, line = toks[k]
    if kind == "id":
        if text == "Enum" and is_op(k + 1, ".") and toks[k + 2][0] == "id" and is_op(k + 3, ".") and toks[k + 4][0] == "id":
            e, it = toks[k + 2][1], toks[k + 4][1]
            if e not in enums:
                bad(line, "Enum.%s 不存在" % e)
            elif it not in enums[e]:
                bad(line, "Enum.%s.%s 不存在" % (e, it))
            k += 5
            continue
        if text == "game" and is_op(k + 1, ":") and is_id(k + 2, "GetService") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
            s = toks[k + 4][1]
            if s not in classes:
                bad(line, "GetService(%r): 没有这个类" % s)
            elif s not in services:
                bad(line, "GetService(%r): 这个类不是服务" % s)
            k += 5
            continue
        cls = None
        if text == "mk" and is_op(k + 1, "(") and toks[k + 2][0] == "str":
            cls, j = toks[k + 2][1], k + 3
        elif text == "Instance" and is_op(k + 1, ".") and is_id(k + 2, "new") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
            cls, j = toks[k + 4][1], k + 5
        if cls:
            if cls not in classes:
                bad(line, "Instance.new(%r): 没有这个类" % cls)
            elif is_op(j, ",") and is_op(j + 1, "{"):
                for key, kl in table_keys(j + 1)[0]:
                    if (key, "Property") not in M[cls]:
                        kinds = [t for (m, t) in M[cls] if m == key]
                        bad(kl, "%s 没有属性 %s" % (cls, key) if not kinds else "%s.%s 是 %s, 不是属性" % (cls, key, "/".join(kinds)))
            k = j
            continue
        if (is_op(k + 1, ".") or is_op(k + 1, ":")) and toks[k + 2][0] == "id" and text in varmap:
            mem = toks[k + 2][1]
            if mem not in ALL:
                bad(line, "%s.%s: 任何类上都没有这个成员" % (text, mem))
            elif not has_member(varmap[text], mem):
                have = sorted({t for (m, t) in M[varmap[text]] if m == mem})
                bad(line, "%s (%s) 没有成员 %s%s" % (text, varmap[text], mem, (" (它在别的类上是 %s)" % "/".join(have)) if have else ""))
            k += 3
            continue
        if (is_op(k + 1, ".") or is_op(k + 1, ":")) and toks[k + 2][0] == "id" and re.match(r"^[A-Z]", toks[k + 2][1]) and toks[k + 2][1] not in ALL:
            global_unknown[toks[k + 2][1]].append(line)
    k += 1

print("== %s: %d 个问题 ==" % (os.path.basename(args.src), len(problems)))
for ln, what in sorted(problems):
    print("  行 %-5d %s" % (ln, what))
print("== 类型未知的变量上、任何类都没有的 PascalCase 成员 (人工看: 数据类型 / 自己的表 / 拼错) ==")
for name, lines in sorted(global_unknown.items()):
    print("  %-28s %s" % (name, ", ".join(map(str, sorted(set(lines))[:8]))))
print("== 查过成员的类型已知变量: %s ==" % ", ".join("%s:%s" % kv for kv in sorted(varmap.items())))
sys.exit(1 if problems else 0)
