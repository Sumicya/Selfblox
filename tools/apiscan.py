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
    · 类型已知的变量上的 .成员 / :方法   成员在这个类 (含父类) 上存在; 冒号调用必须是 Function
    · 类型未知的变量上的 PascalCase 成员  只在「任何类上都没有这个名字」时列出来给人看
    · 类型采集只认变量赋值目标; 表字段与 obj.field 赋值不参与推断
不查什么:
    · 不做完整类型推断: 变量被赋过无法推断的值或冲突类型就不查它 (宁漏勿误报)
    · Vector3 / CFrame / RaycastParams 这些数据类型不在 dump 的 Classes 里, 它们的成员只会出现在「给人看」那一段
    · 动态拼出来的类名 / 属性名 (字符串拼接) 查不到
"""
import argparse
import collections
import json
import os
import re
import sys

def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("src", nargs="?", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "selfblox.lua"))
    ap.add_argument("--api", default=os.environ.get("ROBLOX_API_DUMP"), help="API-Dump.json 的路径 (或设环境变量 ROBLOX_API_DUMP)")
    args = ap.parse_args(argv)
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

    # ── 词法: 使用与 deadscan 共用的 Luau tokenizer ──────────────────────────────
    try:
        from .luau_lexer import LexError, tokenize
    except ImportError:  # 直接运行 python3 tools/apiscan.py
        from luau_lexer import LexError, tokenize

    src = open(args.src, encoding="utf-8").read()
    try:
        _lexed = tokenize(src)
    except LexError as exc:
        sys.exit(f"Luau 词法错误: {exc}")

    _KIND = {"id": "id", "string": "str", "number": "num", "symbol": "op", "eof": "eof"}
    _EOF = ("eof", "", _lexed[-1].line)


    class SafeTokens(list):
        """越界与负索引统一返回 EOF，扫描器不会因截断表达式抛 IndexError。"""
        def __getitem__(self, index):
            if isinstance(index, int) and (index < 0 or index >= len(self)):
                return _EOF
            return super().__getitem__(index)


    toks = SafeTokens(
        (_KIND[t.kind], t.value if t.kind == "string" else t.text, t.line)
        for t in _lexed if t.kind not in ("comment", "string_delim")
    )

    def is_op(index, value):
        return 0 <= index < len(toks) and toks[index][0] == "op" and toks[index][1] == value


    def is_id(index, value):
        return 0 <= index < len(toks) and toks[index][0] == "id" and toks[index][1] == value



    problems = []


    def bad(ln, what):
        problems.append((ln, what))


    # ── 变量 → 类 ────────────────────────────────────────────────────────────────
    varmap = {"workspace": "Workspace", "game": "DataModel", "me": "Player", "Lighting": "Lighting", "cam0": "Camera"}
    unknown = set()

    # 词法名称映射不是词法作用域: 一旦某名称可能被局部变量、参数或循环变量遮蔽,
    # 就全局关闭该名称的类型推断。宁可少报, 也不把外层/内建类型套到内层同名变量。
    declarations = collections.Counter()
    ambiguous_names = set()
    for i, token in enumerate(toks):
        if token[0] != "id":
            continue
        if is_id(i - 1, "local") and is_id(i, "function") and toks[i + 1][0] == "id":
            declarations[toks[i + 1][1]] += 1
            ambiguous_names.add(toks[i + 1][1])
        elif is_id(i - 1, "local"):
            j = i
            while toks[j][0] == "id":
                declarations[toks[j][1]] += 1
                if not is_op(j + 1, ","):
                    break
                j += 2
        if is_id(i - 1, "for"):
            j = i
            while toks[j][0] == "id":
                ambiguous_names.add(toks[j][1])
                if not is_op(j + 1, ","):
                    break
                j += 2
    # 函数参数可能遮蔽任意外层变量。只从 function 声明定位参数列表，
    # 不把普通函数调用的实参误当形参。
    for i, token in enumerate(toks):
        if token[0] != "id" or token[1] != "function":
            continue
        if toks[i + 1][0] == "id" and (is_op(i + 2, "(") or is_op(i + 2, "<")):
            ambiguous_names.add(toks[i + 1][1])
        j = i + 1
        while j < len(toks) and not is_op(j, "("):
            if is_op(j, "=") or is_op(j, ";") or is_id(j, "end"):
                break
            j += 1
        if not is_op(j, "("):
            continue
        depth = 1
        j += 1
        while j < len(toks) and depth:
            if is_op(j, "("):
                depth += 1
            elif is_op(j, ")"):
                depth -= 1
            elif depth == 1 and toks[j][0] == "id":
                ambiguous_names.add(toks[j][1])
            j += 1
    ambiguous_names.update(name for name, count in declarations.items() if count > 1)


    def record_type(name, cls):
        """只保留无冲突的静态类型; 重赋不同类型或未知值时放弃成员推断。"""
        if cls is None:
            unknown.add(name)
            return
        previous = varmap.get(name)
        if previous is not None and previous != cls:
            unknown.add(name)
            return
        varmap.setdefault(name, cls)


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
        if is_id(k - 1, "local") and not is_op(k + 1, "="):
            # 多变量声明的 RHS 与 LHS 需要逐项解析; 当前只支持单目标推断, 多目标一律降为 unknown。
            j, names = k, [text]
            while is_op(j + 1, ",") and toks[j + 2][0] == "id":
                names.append(toks[j + 2][1])
                j += 2
            cls = infer(j + 2)[0] if len(names) == 1 and is_op(j + 1, "=") else None
            for nm in names:
                record_type(nm, cls)
        elif (is_op(k + 1, ",")
                and not any(is_op(k - 1, op) for op in (".", ":", "{", ",", ";"))):
            # 多目标重赋值不能继续沿用任一目标的旧类型。
            j, names = k, [text]
            while is_op(j + 1, ",") and toks[j + 2][0] == "id":
                names.append(toks[j + 2][1])
                j += 2
            if is_op(j + 1, "="):
                for nm in names:
                    record_type(nm, None)
        elif (is_op(k + 1, "=") and not is_op(k + 2, "=")
                and not any(is_op(k - 1, op) for op in (".", ":", "{", ",", ";"))):
            cls, _ = infer(k + 2)
            record_type(text, cls)
    for nm in unknown | ambiguous_names:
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


    def member_types(cls, name):
        return {kind for (member, kind) in M[cls] if member == name}


    def has_member(cls, name):
        return bool(member_types(cls, name))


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
            if text == "game" and "game" not in ambiguous_names and is_op(k + 1, ":") and is_id(k + 2, "GetService") and is_op(k + 3, "(") and toks[k + 4][0] == "str":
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
                cls = varmap[text]
                if cls not in M:
                    bad(line, "%s 的推断类型 %s 不在 API Dump 类表中" % (text, cls))
                elif mem not in ALL:
                    bad(line, "%s.%s: 任何类上都没有这个成员" % (text, mem))
                elif not has_member(cls, mem):
                    have = sorted({t for (m, t) in M[cls] if m == mem})
                    bad(line, "%s (%s) 没有成员 %s%s" % (text, cls, mem, (" (它在别的类上是 %s)" % "/".join(have)) if have else ""))
                elif is_op(k + 1, ":") and "Function" not in member_types(cls, mem):
                    kinds = "/".join(sorted(member_types(cls, mem)))
                    bad(line, "%s:%s 是 %s, 不是方法" % (text, mem, kinds))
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
    return 1 if problems else 0



if __name__ == "__main__":
    sys.exit(main())
