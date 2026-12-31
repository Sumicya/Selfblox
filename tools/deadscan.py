#!/usr/bin/env python3
"""死代码、死引用与盲区检查:
1. Luau `local` 标识符在剔除注释与字符串字面量(含反引号插值外文本)的源码里出现 <= 1 次 = 疑似死码；`--manifest` 按 manifest 顺序将源文件作为一个 chunk 扫描；
2. 校验 `save("k", ...)` 键均有对应的 `opt("k", ...)` 或 `num`/`key` 注册读取;
3. 校验 `tools/*.py` 无未使用的 import;
4. 校验 Markdown 文档中的相对本地链接(`死引用`)指向真实文件;
5. 校验 `tools/blindspots.json` 三类盲区(`excluded`/`deferred`/`open_questions`)非空,
   每条含非空 `why`/`limit`, 且 `path` 真实存在于仓库内但不指向仓库根目录(`.`)。
用法: python3 tools/deadscan.py [--manifest] [文件...]   (默认 selfblox.lua；--manifest 按 src/manifest.json 拼接扫描)
退出码: 0 干净, 1 有问题。
"""
import ast
import json
from pathlib import Path
import re
import sys

try:
    from .luau_lexer import LexError, tokenize
except ImportError:  # 直接运行 python3 tools/deadscan.py
    from luau_lexer import LexError, tokenize

IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
LOCAL = re.compile(
    r"\blocal\s+(?:function\s+)?([A-Za-z_][A-Za-z0-9_]*(?:\s*,\s*[A-Za-z_][A-Za-z0-9_]*)*)"
)
MD_LINK = re.compile(r"\[[^\]]+\]\(([^)]+)\)")


def source_views(src: str, tokens):
    """共享 tokenizer 生成两种视图；空白化保留换行，插值表达式仍作为代码保留。"""
    code = list(src)
    comment_free = list(src)
    for token in tokens:
        if token.kind == "comment":
            targets = (code, comment_free)
        elif token.kind in ("string", "string_delim"):
            targets = (code,)
        else:
            continue
        for target in targets:
            for i in range(token.start, token.end):
                if target[i] not in "\r\n":
                    target[i] = " "
    return "".join(code), "".join(comment_free)



def scan_config_keys(tokens):
    """从词法 token 中识别配置读写；字符串内容本身绝不作为代码扫描。"""
    code = [
        token for token in tokens
        if token.kind not in ("comment", "string_delim", "eof")
    ]
    reads, saves = set(), set()
    for i, token in enumerate(code):
        if token.kind != "id":
            continue
        nxt = code[i + 1] if i + 1 < len(code) else None
        arg = code[i + 2] if i + 2 < len(code) else None
        after_arg = code[i + 3] if i + 3 < len(code) else None
        if (token.text in ("opt", "save") and nxt and nxt.text == "("
                and arg and arg.kind == "string"
                and after_arg and after_arg.text in (",", ")")):
            (reads if token.text == "opt" else saves).add(arg.value)
        if (token.text == "key" and nxt and nxt.text == "="
                and arg and arg.kind == "string"):
            reads.add(arg.value)
        if (token.text == "save" and nxt and nxt.text == "="
                and arg and arg.kind == "string"):
            saves.add(arg.value)
        if (token.text == "num" and nxt and nxt.text == "="
                and arg and arg.text == "{"):
            first = code[i + 3] if i + 3 < len(code) else None
            if first and first.kind == "string":
                reads.add(first.value)
    return reads, saves

def _scan_luau_text(raw: str):
    """Return (offset, line, name) diagnostics for one concatenated chunk."""
    try:
        tokens = tokenize(raw)
    except LexError as exc:
        return [(None, exc.line, f"Luau 词法错误: {exc}")], []
    src, _ = source_views(raw, tokens)
    counts = {}
    for m in IDENT.finditer(src):
        w = m.group(0)
        counts[w] = counts.get(w, 0) + 1
    dead = []
    seen = set()
    for m in LOCAL.finditer(src):
        for name in re.split(r"\s*,\s*", m.group(1)):
            key = (m.start(), name)
            if counts.get(name, 0) <= 1 and key not in seen:
                seen.add(key)
                dead.append((m.start(), src[: m.start()].count("\n") + 1, name))
    reads, saves = scan_config_keys(tokens)
    write_only = sorted(saves - reads)
    return dead, write_only


def scan_luau(path: Path):
    dead, write_only = _scan_luau_text(path.read_text(encoding="utf-8"))
    return [(line, name) for _, line, name in dead], write_only


def _line_offset(raw: str, line: int) -> int:
    if line <= 1:
        return 0
    offset = -1
    for _ in range(line - 1):
        offset = raw.find("\n", offset + 1)
        if offset < 0:
            return len(raw)
    return offset + 1


def scan_luau_group(paths):
    """Scan ordered source files as the single chunk produced by build.py."""
    paths = list(paths)
    texts = [p.read_bytes().decode("utf-8") for p in paths]
    raw = "".join(texts)
    dead, write_only = _scan_luau_text(raw)
    spans = []
    start = 0
    for path, text in zip(paths, texts):
        spans.append((start, start + len(text), path))
        start += len(text)

    def locate(offset, line):
        if offset is None:
            offset = _line_offset(raw, line)
        for span_start, span_end, path in spans:
            if span_start <= offset < span_end or (offset == len(raw) and span_end == len(raw)):
                return path, line - raw[:span_start].count("\n")
        return paths[-1], line

    mapped = []
    for offset, line, name in dead:
        path, local_line = locate(offset, line)
        mapped.append((path, local_line, name))
    return mapped, write_only


def scan_py_imports(py_files):
    unused = []
    for p in py_files:
        tree = ast.parse(p.read_text(encoding="utf-8"), filename=str(p))
        imported = {}
        used = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    name = alias.asname or alias.name.split(".")[0]
                    imported[name] = node.lineno
            elif isinstance(node, ast.ImportFrom):
                for alias in node.names:
                    if alias.name != "*":
                        name = alias.asname or alias.name
                        imported[name] = node.lineno
            elif isinstance(node, ast.Name):
                used.add(node.id)
        for name, line in imported.items():
            if name not in used:
                unused.append((str(p), line, name))
    return unused


def scan_doc_refs(md_files):
    broken = []
    for p in md_files:
        if not p.exists():
            continue
        in_code = False
        for lineno, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if line.strip().startswith("```"):
                in_code = not in_code
                continue
            if in_code:
                continue
            for m in MD_LINK.finditer(line):
                tgt = m.group(1).strip()
                if "://" in tgt or tgt.startswith("#") or not tgt:
                    continue
                rel = tgt.split("#", 1)[0]
                if rel and not (p.parent / rel).exists():
                    broken.append((str(p), lineno, tgt))
    return broken


def check_blindspots(path: Path, repo_root: Path):
    errs = []
    if not path.exists():
        return [f"缺少盲区清单: {path}"]
    root = repo_root.resolve()
    data = json.loads(path.read_text(encoding="utf-8"))
    for cat in ("excluded", "deferred", "open_questions"):
        items = data.get(cat)
        if not isinstance(items, list) or len(items) == 0:
            errs.append(f"{path}: {cat} 必须为非空列表")
            continue
        for idx, item in enumerate(items):
            if not isinstance(item, dict):
                errs.append(f"{path}: {cat}[{idx}] 必须为对象")
                continue
            p = item.get("path")
            if not isinstance(p, str) or not p.strip():
                errs.append(f"{path}: {cat}[{idx}] 缺少非空字段 path")
            else:
                target = (root / p).resolve()
                if target == root:
                    errs.append(f"{path}: {cat}[{idx}] 的 path 不许指向仓库根目录: {p!r}")
                elif not target.is_relative_to(root):
                    errs.append(f"{path}: {cat}[{idx}] 的 path 越出仓库根目录: {p!r}")
                elif not target.exists():
                    errs.append(f"{path}: {cat}[{idx}] 的 path 不是真实存在的路径: {p!r}")
            for req in ("why", "limit"):
                val = item.get(req)
                if not isinstance(val, str) or not val.strip():
                    errs.append(f"{path}: {cat}[{idx}] 缺少非空字段 {req}")
    return errs


def main() -> int:
    args = sys.argv[1:]
    manifest_mode = args == ["--manifest"]
    if "--manifest" in args and not manifest_mode:
        print("用法: python3 tools/deadscan.py [--manifest] [文件...]", file=sys.stderr)
        return 2
    bad = 0
    if manifest_mode:
        manifest_path = Path("src/manifest.json")
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        paths = [Path(p) for p in data["sources"]]
        dead, write_only = scan_luau_group(paths)
        for p, line, name in dead:
            if name.startswith("Luau 词法错误: "):
                print(f"{p}:{line}: {name}")
            else:
                print(f"{p}:{line}: 疑似死码 local {name}")
            bad += 1
        for key in write_only:
            print(f"{manifest_path}: 只写不读配置键 save(\"{key}\")")
            bad += 1
        label = f"{len(paths)} manifest 源文件"
    else:
        paths = [Path(p) for p in (args or ["selfblox.lua"])]
        for p in paths:
            dead, write_only = scan_luau(p)
            for line, name in dead:
                if name.startswith("Luau 词法错误: "):
                    print(f"{p}:{line}: {name}")
                else:
                    print(f"{p}:{line}: 疑似死码 local {name}")
                bad += 1
            for key in write_only:
                print(f"{p}: 只写不读配置键 save(\"{key}\")")
                bad += 1
        label = f"{len(paths)} Luau 文件"
    for p, line, name in scan_py_imports(sorted(Path("tools").glob("*.py"))):
        print(f"{p}:{line}: 未使用 import {name}")
        bad += 1
    for p, line, tgt in scan_doc_refs([Path("README.md"), Path("CHANGELOG.md")]):
        print(f"{p}:{line}: 死引用 {tgt}")
        bad += 1
    for err in check_blindspots(Path("tools/blindspots.json"), Path(".")):
        print(err)
        bad += 1
    print(f"deadscan: {label}, 问题 {bad}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
