/// 精简的 CSS 解析：只为"书籍自带样式"模式读取最常见的几个属性。
///
/// 认这几种选择器：`p`、`.indent`、`p.indent`（可以多个类）、`#id`，以及用空格（后代）、
/// `>`（子元素）连起来的组合，如 `div.content p`、`.chapter > p.first`。
/// 伪类、属性、`+`、`~`、`*` 的规则直接忽略——宁可少套一些样式，也不能把样式套错地方。
library;

/// 选择器里的一节（`p.a.b`、`#x`、`.c`）。
class CssCompound {
  const CssCompound(this.tag, this.classes, [this.id]);

  /// 小写标签名；null 表示任何标签
  final String? tag;
  final List<String> classes;
  final String? id;

  int get specificity =>
      (id != null ? 100 : 0) + classes.length * 10 + (tag != null ? 1 : 0);

  bool matches(CssElement e) =>
      (tag == null || tag == e.tag) &&
      (id == null || id == e.id) &&
      classes.every(e.classes.contains);
}

/// 匹配用的元素信息
class CssElement {
  const CssElement(this.tag, this.classes, [this.id]);

  final String tag;
  final Set<String> classes;
  final String? id;
}

class CssRule {
  const CssRule(this.parts, this.childOf, this.declarations, this.order);

  /// 从外到里的各节；最后一节是规则作用的元素
  final List<CssCompound> parts;

  /// `childOf[i]`：第 i 节和第 i+1 节之间是 `>`（直接子元素）还是空格（任意后代）
  final List<bool> childOf;
  final Map<String, String> declarations;

  /// 在样式表中的先后顺序（同样优先级时后面的覆盖前面的）
  final int order;

  String? get tag => parts.last.tag;
  List<String> get classes => parts.last.classes;

  int get specificity => parts.fold(0, (s, p) => s + p.specificity);

  /// [chain]：从根元素到当前元素
  bool matches(List<CssElement> chain) {
    if (chain.isEmpty || !parts.last.matches(chain.last)) return false;
    return _match(parts.length - 2, chain.length - 2, chain);
  }

  /// 第 [part] 节（往外）要匹配第 [at] 个元素或它的祖先
  bool _match(int part, int at, List<CssElement> chain) {
    if (part < 0) return true;
    final child = childOf[part];
    for (var i = at; i >= 0; i--) {
      if (parts[part].matches(chain[i]) && _match(part - 1, i - 1, chain)) {
        return true;
      }
      if (child) return false;
    }
    return false;
  }
}

class StyleSheet {
  StyleSheet(this.rules);

  static final empty = StyleSheet(const []);

  final List<CssRule> rules;

  static final _comment = RegExp(r'/\*.*?\*/', dotAll: true);
  static final _compound = RegExp(
    r'^([a-zA-Z][\w-]*)?(#[\w-]+)?((?:\.[\w-]+)*)$',
  );

  /// 解析样式表文本；不认识的规则跳过，不会抛异常。
  static StyleSheet parse(String css, {int orderBase = 0}) {
    final text = css.replaceAll(_comment, ' ');
    final rules = <CssRule>[];
    var order = orderBase;
    var i = 0;
    while (i < text.length) {
      final open = text.indexOf('{', i);
      if (open < 0) break;
      final prelude = text.substring(i, open).trim();
      // 找到配对的右括号（@media 等规则里面还有大括号）
      var depth = 1, j = open + 1;
      while (j < text.length && depth > 0) {
        final c = text.codeUnitAt(j);
        if (c == 0x7B) depth++;
        if (c == 0x7D) depth--;
        j++;
      }
      final body = text.substring(open + 1, j - 1);
      i = j;
      // @media、@font-face、@page 等全部跳过
      if (prelude.startsWith('@')) continue;
      final decls = parseDeclarations(body);
      if (decls.isEmpty) continue;
      for (final sel in prelude.split(',')) {
        final parsed = _selector(sel);
        if (parsed == null) continue;
        rules.add(CssRule(parsed.$1, parsed.$2, decls, order++));
      }
    }
    return StyleSheet(rules);
  }

  /// `div.a > p b` → 各节和它们之间的关系；有不认识的写法时返回 null
  static (List<CssCompound>, List<bool>)? _selector(String sel) {
    final tokens = sel
        .replaceAll('>', ' > ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;
    final parts = <CssCompound>[];
    final childOf = <bool>[];
    var pendingChild = false;
    for (final t in tokens) {
      if (t == '>') {
        if (parts.isEmpty || pendingChild) return null;
        pendingChild = true;
        continue;
      }
      final m = _compound.firstMatch(t);
      if (m == null || t.isEmpty) return null;
      if (parts.isNotEmpty) childOf.add(pendingChild);
      pendingChild = false;
      parts.add(
        CssCompound(
          m[1]?.toLowerCase(),
          (m[3] ?? '').split('.').where((c) => c.isNotEmpty).toList(),
          m[2]?.substring(1),
        ),
      );
    }
    if (pendingChild) return null;
    return (parts, childOf);
  }

  /// 合并多个样式表（按顺序，后面的覆盖前面的）。
  StyleSheet merge(StyleSheet other) => StyleSheet([...rules, ...other.rules]);

  /// 某个元素命中的全部声明，按优先级和顺序合并。[chain]：从根元素到这个元素。
  Map<String, String> matchChain(List<CssElement> chain) {
    final hits =
        [
          for (final r in rules)
            if (r.matches(chain)) r,
        ]..sort((a, b) {
          final s = a.specificity.compareTo(b.specificity);
          return s != 0 ? s : a.order.compareTo(b.order);
        });
    return {for (final r in hits) ...r.declarations};
  }

  /// 不看上级元素时（只有一层）命中的声明。
  Map<String, String> match(String tag, Set<String> classes) =>
      matchChain([CssElement(tag, classes)]);
}

/// 解析 `a: b; c: d`（style 属性或规则体）。属性名转小写，去掉 !important。
Map<String, String> parseDeclarations(String body) {
  final out = <String, String>{};
  for (final part in body.split(';')) {
    final k = part.indexOf(':');
    if (k <= 0) continue;
    final name = part.substring(0, k).trim().toLowerCase();
    final value = part
        .substring(k + 1)
        .replaceAll(RegExp(r'!\s*important', caseSensitive: false), '')
        .trim()
        .toLowerCase();
    if (name.isNotEmpty && value.isNotEmpty) out[name] = value;
  }
  return out;
}

/// 长度换算成"字号的倍数"：em、rem、%（相对字号）、px / pt（按 16px 字号换算）。
/// 不认识的单位返回 null。
double? cssLengthEm(String? value, {double percentBase = 1}) {
  if (value == null) return null;
  final v = value.trim();
  if (v == '0') return 0;
  final m = RegExp(r'^(-?\d*\.?\d+)(em|rem|%|px|pt|ex)?$').firstMatch(v);
  if (m == null) return null;
  final n = double.parse(m[1]!);
  return switch (m[2]) {
    'em' || 'rem' => n,
    '%' => n / 100 * percentBase,
    'px' => n / 16,
    'pt' => n / 12,
    'ex' => n / 2,
    _ => n == 0 ? 0 : null,
  };
}

/// font-size 换算成相对父元素的倍数。
double? cssFontScale(String? value) {
  if (value == null) return null;
  const keywords = {
    'xx-small': 0.6,
    'x-small': 0.75,
    'small': 0.89,
    'medium': 1.0,
    'large': 1.2,
    'x-large': 1.5,
    'xx-large': 2.0,
    'smaller': 0.83,
    'larger': 1.2,
  };
  final k = keywords[value.trim()];
  if (k != null) return k;
  return cssLengthEm(value);
}
