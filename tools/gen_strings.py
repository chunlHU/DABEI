#!/usr/bin/env python3
"""界面文案的三种语言：简体中文、繁体中文、英文。

- lib/app/strings_zh_hans.dart   简体中文（源头，手改）
- lib/app/strings_en.dart        英文（手改，没翻译的项显示简体中文）
- lib/app/strings_zh_hant.g.dart 繁体中文（本脚本用 OpenCC 从简体转换生成，不要手改）
- lib/app/strings.dart           S 门面（本脚本生成，不要手改）：代码里照旧写 S.xxx

加新文案：在 strings_zh_hans.dart 里加一项，strings_en.dart 里加英文，然后运行
    python3 tools/gen_strings.py
需要 OpenCC（Apache-2.0，只在开发时用，不进 App）：
    pip install opencc-python-reimplemented
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.path.join(ROOT, 'lib', 'app')
HANS = os.path.join(APP, 'strings_zh_hans.dart')
HANT = os.path.join(APP, 'strings_zh_hant.g.dart')
EN = os.path.join(APP, 'strings_en.dart')
FACADE = os.path.join(APP, 'strings.dart')


# ---------------- 简单的 Dart 扫描：跳过字符串、配对括号 ----------------

def skip_string(s, i):
    raw = False
    if s[i] == 'r':
        raw = True
        i += 1
    q = s[i]
    end = q * 3 if s[i:i + 3] == q * 3 else q
    i += len(end)
    while True:
        if s.startswith(end, i):
            return i + len(end)
        c = s[i]
        if not raw and c == '\\':
            i += 2
            continue
        if not raw and c == '$' and s[i + 1] == '{':
            i = scan(s, i + 2, '}')
            continue
        i += 1


def is_string_start(s, i):
    c = s[i]
    if c in '\'"':
        return True
    return c == 'r' and i + 1 < len(s) and s[i + 1] in '\'"' and (
        i == 0 or not (s[i - 1].isalnum() or s[i - 1] == '_'))


def scan(s, i, closer):
    """从 i 开始找到深度 0 的 closer，返回它后面的位置"""
    depth = 0
    while True:
        c = s[i]
        if is_string_start(s, i):
            i = skip_string(s, i)
            continue
        if s.startswith('//', i):
            i = s.index('\n', i)
            continue
        if depth == 0 and c == closer:
            return i + 1
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
        i += 1


MEMBER = re.compile(
    r'(?P<lead>(?:[ \t]*//[^\n]*\n|[ \t]*\n)*)[ \t]*'
    r'(?:(?P<type>String|List<String>)\s+get\s+(?P<gname>\w+)\s*=>'
    r'|(?P<mtype>String|List<String>)\s+(?P<mname>\w+)\((?P<params>[^)]*)\)\s*=>)'
)


def members(body):
    """解析一个类的成员：[(注释, 名字, 类型, 参数或 None, 表达式)]"""
    out = []
    i = 0
    while True:
        m = MEMBER.search(body, i)
        if not m:
            break
        end = scan(body, m.end(), ';')
        expr = body[m.end():end - 1].strip()
        if m.group('gname'):
            out.append((m.group('lead'), m.group('gname'), m.group('type'), None, expr))
        else:
            out.append((m.group('lead'), m.group('mname'), m.group('mtype'),
                        m.group('params').strip(), expr))
        i = end
    return out


def class_body(src, name):
    m = re.search(r'class ' + name + r'\b[^{]*\{', src)
    end = scan(src, m.end(), '}')
    return src[m.end():end - 1]


def arg_names(params):
    names = []
    for p in params.split(','):
        p = p.strip()
        if p:
            names.append(p.split()[-1])
    return ', '.join(names)


def signature(name, typ, params):
    return f'{typ} get {name}' if params is None else f'{typ} {name}({params})'


# ---------------- 生成 ----------------

def main():
    hans_src = open(HANS, encoding='utf8').read()
    hans = members(class_body(hans_src, 'StringsZhHans'))
    names = [n for _, n, _, _, _ in hans]
    dup = {n for n in names if names.count(n) > 1}
    if dup:
        sys.exit(f'重复的文案：{sorted(dup)}')

    # 繁体：OpenCC 简体 → 台湾正体（含常用词转换）
    from opencc import OpenCC
    cc = OpenCC('s2twp')
    lines = [
        '// 繁体中文：由 tools/gen_strings.py 用 OpenCC 从 strings_zh_hans.dart 转换生成，不要手改。',
        '// ignore_for_file: lines_longer_than_80_chars',
        "import 'strings_zh_hans.dart';",
        '',
        'class StringsZhHant extends StringsZhHans {',
        '  const StringsZhHant();',
    ]
    for _, name, typ, params, expr in hans:
        conv = cc.convert(expr)
        if conv == expr:
            continue
        lines.append('')
        lines.append('  @override')
        lines.append(f'  {signature(name, typ, params)} => {conv};')
    lines.append('}')
    open(HANT, 'w', encoding='utf8').write('\n'.join(lines) + '\n')

    # S 门面
    out = [
        '// 界面文案的门面：由 tools/gen_strings.py 从 strings_zh_hans.dart 生成，不要手改。',
        '// 加文案：改 strings_zh_hans.dart（简体）和 strings_en.dart（英文），再运行 python3 tools/gen_strings.py',
        "import 'strings_en.dart';",
        "import 'strings_zh_hans.dart';",
        "import 'strings_zh_hant.g.dart';",
        '',
        "export 'strings_zh_hans.dart' show formatWan;",
        '',
        '/// 界面语言',
        'enum AppLanguage { zhHans, zhHant, en }',
        '',
        '/// 全部界面文案：照旧写 S.xxx，按当前语言取。',
        'abstract final class S {',
        '  static AppLanguage _language = AppLanguage.zhHans;',
        '  static StringsZhHans _t = const StringsZhHans();',
        '',
        '  static AppLanguage get language => _language;',
        '  static set language(AppLanguage l) {',
        '    _language = l;',
        '    _t = switch (l) {',
        '      AppLanguage.zhHans => const StringsZhHans(),',
        '      AppLanguage.zhHant => const StringsZhHant(),',
        '      AppLanguage.en => const StringsEn(),',
        '    };',
        '  }',
    ]
    for _, name, typ, params, _ in hans:
        if params is None:
            out.append(f'  static {typ} get {name} => _t.{name};')
        else:
            out.append(f'  static {typ} {name}({params}) => _t.{name}({arg_names(params)});')
    out.append('}')
    open(FACADE, 'w', encoding='utf8').write('\n'.join(out) + '\n')

    # 英文缺了哪些（缺的显示简体中文）
    if os.path.exists(EN):
        en = {n for _, n, _, _, _ in members(class_body(open(EN, encoding='utf8').read(), 'StringsEn'))}
        missing = [n for n in names if n not in en]
        extra = sorted(en - set(names))
        if missing:
            print(f'英文还没翻译的 {len(missing)} 项：{", ".join(missing)}')
        if extra:
            print(f'英文里多出来的（简体里已经没有了）：{", ".join(extra)}')
    print(f'{len(hans)} 项文案；已生成 strings.dart、strings_zh_hant.g.dart')


if __name__ == '__main__':
    main()
