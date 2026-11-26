#!/usr/bin/env python3
"""检查全部 Dart / Flutter 依赖（含传递依赖）的许可证。

项目规定：只允许 MIT / BSD / Apache-2.0 等宽松协议，禁止 GPL / AGPL / LGPL。

用法（在仓库根目录、执行过 `flutter pub get` 之后）：
    python3 tools/check_licenses.py            # 只检查打进 App 的运行时依赖
    python3 tools/check_licenses.py --all      # 连同开发依赖（代码生成、lint 等）一起检查
    python3 tools/check_licenses.py --markdown # 输出打进 App 的依赖清单（Markdown 表格，写 THIRD_PARTY_NOTICES.md 用）

发现 copyleft 协议或无法识别的协议时以非零状态退出，需要人工复核。
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parent.parent

ALLOWED = {"MIT", "BSD-2-Clause", "BSD-3-Clause", "Apache-2.0", "Zlib", "ISC",
           "Flutter SDK (BSD-3-Clause)"}
FORBIDDEN = {"GPL", "AGPL", "LGPL"}


def classify(text: str) -> str:
    """根据许可证全文粗略识别协议类型。多协议并存时返回最严格的那个。"""
    t = re.sub(r"\s+", " ", text)
    if re.search(r"GNU AFFERO GENERAL PUBLIC LICENSE", t, re.I):
        return "AGPL"
    if re.search(r"GNU (LESSER|LIBRARY) GENERAL PUBLIC LICENSE", t, re.I):
        return "LGPL"
    if re.search(r"GNU GENERAL PUBLIC LICENSE", t, re.I):
        return "GPL"
    if re.search(r"Mozilla Public License", t, re.I):
        return "MPL-2.0"
    if re.search(r"Apache License,? Version 2\.0", t, re.I):
        return "Apache-2.0"
    if "Permission is hereby granted, free of charge" in t:
        return "MIT"
    if "Redistribution and use in source and binary forms" in t:
        return "BSD-3-Clause" if re.search(r"Neither the name|names of its contributors", t) else "BSD-2-Clause"
    if "Permission to use, copy, modify, and/or distribute this software" in t:
        return "ISC"
    if "This software is provided 'as-is'" in t:
        return "Zlib"
    return "UNKNOWN"


def load_packages() -> dict[str, dict]:
    cfg_path = ROOT / ".dart_tool" / "package_config.json"
    if not cfg_path.exists():
        sys.exit("找不到 .dart_tool/package_config.json，请先运行 flutter pub get")
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    pkgs = {}
    for p in cfg["packages"]:
        uri = p["rootUri"]
        if uri.startswith("file://"):
            path = Path(unquote(urlparse(uri).path))
        else:
            path = (cfg_path.parent / uri).resolve()
        pkgs[p["name"]] = {"path": path}
    return pkgs


def dependency_graph() -> tuple[str, dict[str, dict]]:
    out = subprocess.run(["flutter", "pub", "deps", "--json"], cwd=ROOT,
                         capture_output=True, text=True, check=True).stdout
    data = json.loads(out[out.index("{"):])
    return data["root"], {p["name"]: p for p in data["packages"]}


def runtime_closure(root: str, graph: dict[str, dict]) -> set[str]:
    seen: set[str] = set()
    stack = list(graph[root].get("directDependencies", []))
    while stack:
        name = stack.pop()
        if name in seen:
            continue
        seen.add(name)
        stack.extend(graph.get(name, {}).get("dependencies", []))
    return seen


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--all", action="store_true", help="同时检查开发依赖")
    ap.add_argument("--markdown", action="store_true", help="输出依赖清单（Markdown 表格）")
    args = ap.parse_args()

    root, graph = dependency_graph()
    pkgs = load_packages()
    runtime = runtime_closure(root, graph)
    names = sorted(n for n in graph if n != root and (args.all or n in runtime))

    if args.markdown:
        print("| Package | Version | License |")
        print("|---|---|---|")
    problems = 0
    if not args.markdown:
        print(f"{'包名':<32}{'版本':<14}{'范围':<8}许可证")
    for name in names:
        info = graph[name]
        path = pkgs.get(name, {}).get("path")
        if info.get("source") == "sdk":
            lic = "Flutter SDK (BSD-3-Clause)"
        else:
            files = sorted(path.glob("LICENSE*")) + sorted(path.glob("COPYING*")) if path else []
            lic = classify("\n".join(f.read_text(encoding="utf-8", errors="replace") for f in files)) if files else "NO LICENSE FILE"
        scope = "运行时" if name in runtime else "开发"
        flag = ""
        if lic in FORBIDDEN:
            flag = "  ✗ 禁止（copyleft）"
            problems += 1
        elif lic not in ALLOWED:
            flag = "  ? 需人工复核"
            problems += 1
        if args.markdown:
            url = f"https://pub.dev/packages/{name}" if info.get("source") == "hosted" else ""
            shown = f"[{name}]({url})" if url else name
            print(f"| {shown} | {info.get('version', '')} | {lic} |")
        else:
            print(f"{name:<32}{info.get('version', ''):<14}{scope:<8}{lic}{flag}")

    if args.markdown:
        return 1 if problems else 0
    print()
    if problems:
        print(f"发现 {problems} 个需要处理的依赖。")
        return 1
    print(f"共 {len(names)} 个依赖，全部为宽松协议。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
