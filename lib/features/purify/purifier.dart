import '../reader/render/content.dart';
import 'ad_score.dart';

/// 净化：显示时去掉广告文字，原文件永不修改。
///
/// 只处理正文段落，章节标题和补出来的标题不动。删除分两种：
/// - 整段删除：短段落里有网址或明确的引流句式（"天才一秒记住本站地址""加入书友QQ群""本书由××整理"）
/// - 段内删除：长段落里夹着的广告（"（最新章节请访问 www.××.com）"），只删广告那一截
///
/// 内置规则宁可漏删、不可误删：一律要求"广告特征"，单独出现"最新章节""公众号""请访问"这类词不删。

/// 规则来源
enum RuleSource {
  /// 内置
  builtin,

  /// 用户添加（选中文字 → 净化此文字）
  user,

  /// 重复行自动识别
  auto,

  /// "这不是广告"：读者点开"广"字标记后恢复显示的文字，以后不再隐藏
  allow,
}

/// 一条净化规则（内置规则之外的：用户添加的和自动识别的）。
class PurifyRule {
  const PurifyRule({
    required this.id,
    required this.pattern,
    required this.source,
    this.isRegex = false,
    this.bookId,
    this.enabled = true,
  });

  final String id;

  /// 要删掉的文字（[isRegex] 为 true 时是正则表达式）
  final String pattern;
  final bool isRegex;
  final RuleSource source;

  /// 只对这本书生效；null 表示所有书
  final String? bookId;
  final bool enabled;
}

/// 内置规则：[line] 命中时整段删除（只看短段落），[inline] 命中的部分在段内删除。
class BuiltinRule {
  const BuiltinRule(this.id, {this.line, this.inline, this.test});

  final String id;
  final RegExp? line;
  final RegExp? inline;

  /// 不是正则能写的整段判断（广告特征打分）
  final bool Function(String text)? test;
}

// 网址：域名（含"点com"这类中文写法、全角点）
const _tld =
    'com|net|org|cc|info|me|la|xyz|top|cn|tv|vip|club|site|io|co|biz|us|wang|'
    'cloud|ink|so|cx|tw|hk|ws|pw|asia|online|live|life|fun|work|link';
const _domain =
    r'(?:https?://)?[a-z0-9][a-z0-9-]{1,30}(?:\s*[.．点]\s*[a-z0-9-]{1,30})*'
    '\\s*[.．点]\\s*(?:$_tld)(?![a-z0-9])';
// 和网址一起出现时说明是广告的词
final _adHint = RegExp(
  '本站|地址|访问|最新|更新|首发|阅读|小说|书屋|书城|书友|手机|浏览|一秒|记住|弹窗|'
  '下载|收藏|书签|网址|网站|域名|章节|全文|免费|请|搜索|整理',
);

/// 内置规则。改动时补充测试样本，保证误删 0。
final builtinRules = <BuiltinRule>[
  // 短段落里有网址 + 广告词（"天才一秒记住本站地址：××.net""手机用户请浏览 m.××.cc 阅读"）
  BuiltinRule(
    'builtin:url-line',
    line: RegExp(
      '^(?=.*$_domain)(?=.*(?:${_adHint.pattern}))',
      caseSensitive: false,
    ),
  ),
  // 明确的引流句式（不带网址也删）
  BuiltinRule(
    'builtin:promo-line',
    line: RegExp(
      [
        r'(?:加入|加|进)书友(?:QQ|qq|Ｑ|Q)?群',
        r'(?:QQ|qq)群\s*[号：:]?\s*\d{5,}',
        r'群号\s*[：:]?\s*\d{5,}',
        r'关注(?:微信)?公众号\s*[【\[「“"《]',
        r'关注(?:微信)?公众号.{0,12}(?:回复|获取|免费|领取|阅读|更新)',
        r'最新章节.{0,4}请.{0,4}(?:访问|搜索|百度)',
        r'百度搜索.{0,20}(?:小说网|书名)',
        r'本书由.{1,12}(?:整理|提供|收集|上传)',
        r'(?:^|[^“"「])求(?:月票|推荐票|订阅|打赏)[！!，,。]',
        r'本书首发.{0,12}(?:网|书屋|书城|中文)',
        r'请支持正版',
        r'(?:天才)?一秒记住',
        r'无弹窗.{0,6}(?:广告|阅读|小说)',
        r'(?:手机|移动)(?:用户|版).{0,6}(?:浏览|访问|阅读)',
        r'(?:TXT|txt)(?:全集)?下载',
      ].join('|'),
    ),
  ),
  // 广告特征：不在上面的句式里、也不重复出现的广告（"××店欢迎您""加微信××领取全本"）
  const BuiltinRule('builtin:ad-feature', test: looksLikeAdLine),
  // 段内夹着的网址广告
  BuiltinRule(
    'builtin:inline',
    inline: RegExp(
      [
        // （最新章节请访问 www.××.com）
        '[（(【\\[〔][^（）()【】\\[\\]〔〕]{0,24}?$_domain[^（）()【】\\[\\]〔〕]{0,24}?[）)】\\]〕]',
        // 一秒记住【××.net】，精彩小说无弹窗免费阅读！
        '(?:天才)?一秒记住[^。！!]{0,40}?$_domain[^。！!]{0,30}[。！!]?',
        // 最新章节请访问：www.××.com
        '(?:最新章节|更多好书|全文阅读|本书最新)\\s*请?(?:访问|浏览|搜索)\\s*[:：]?\\s*$_domain[^。！!]{0,10}[。！!]?',
      ].join('|'),
      caseSensitive: false,
    ),
  ),
];

/// 整段删除只看这么长以内的段落（长段落里的广告走段内删除）
const _lineMaxChars = 80;

/// 安全阀：一条规则在一章里删掉超过这个比例的字，就不对这一章生效（规则写错时不至于整章被清空）
const _valveRatio = 0.2;
const _valveMinChars = 500;

final _onlyPunct = RegExp(r'^[\s\p{P}\p{S}]*$', unicode: true);

/// 按规则净化章节内容。规则编译一次，可以反复使用。
class Purifier {
  Purifier({
    List<PurifyRule> rules = const [],
    Set<String> disabledBuiltins = const {},
    this.enabled = true,
    this.showMarkers = false,
  }) : _builtins = [
         for (final b in builtinRules)
           if (!disabledBuiltins.contains(b.id)) b,
       ],
       _rules = [
         for (final r in rules)
           if (r.enabled &&
               r.source != RuleSource.allow &&
               r.pattern.trim().isNotEmpty)
             if (_compile(r) case final re?) (r.id, re),
       ],
       _allow = {
         for (final r in rules)
           if (r.enabled && r.source == RuleSource.allow) r.pattern.trim(),
       };

  /// 关闭时原样显示（一键关闭净化查看原文）
  final bool enabled;

  /// 隐藏的地方留一个"广"字标记；false 时完全隐藏
  final bool showMarkers;

  /// 读者说"这不是广告"的文字
  final Set<String> _allow;
  final List<BuiltinRule> _builtins;
  final List<(String, Pattern)> _rules;

  static Pattern? _compile(PurifyRule r) {
    if (!r.isRegex) return r.pattern;
    try {
      return RegExp(r.pattern);
    } on FormatException {
      return null;
    }
  }

  bool get isNoop => !enabled || (_builtins.isEmpty && _rules.isEmpty);

  /// 净化一章。返回新的内容（没有任何改动时返回原对象）。
  SectionContent apply(SectionContent c) {
    if (isNoop) return c;
    final r = purify(c.blocks);
    if (identical(r.blocks, c.blocks)) return c;
    return SectionContent(
      index: c.index,
      start: c.start,
      end: c.end,
      title: c.title,
      blocks: r.blocks,
      endsChapter: c.endsChapter,
    );
  }

  /// 净化一组内容块；同时返回删掉的段落位置和改动过的段落（测试、统计用）。
  PurifyResult purify(List<ContentBlock> blocks) {
    if (isNoop) return PurifyResult(blocks, const [], const {});
    // 第一遍：每段先找段内要删的部分，再看剩下的文字是不是整段广告。
    // 先删段内、后判整段：段尾夹着广告的短段落，正文留下、只删广告。
    final lineHits = <int, String>{}; // 块下标 → 整段删除的规则
    final inlineHits = <int, List<(int, int, String)>>{}; // 块下标 → 段内删除范围
    final removedBy = <String, int>{}; // 规则 → 删掉的字数（安全阀用）
    var total = 0;
    for (var k = 0; k < blocks.length; k++) {
      final b = blocks[k];
      if (b is! TextBlock || b.generated || b.style.role != BlockRole.body) {
        continue;
      }
      final text = b.text;
      total += text.length;
      if (_allow.contains(text.trim())) continue;
      final ranges = <(int, int, String)>[];
      for (final br in _builtins) {
        final re = br.inline;
        if (re == null) continue;
        for (final m in re.allMatches(text)) {
          ranges.add((m.start, m.end, br.id));
        }
      }
      for (final (id, p) in _rules) {
        for (final m in p.allMatches(text)) {
          if (m.end > m.start) ranges.add((m.start, m.end, id));
        }
      }
      // 读者恢复过的文字：不删，判断整段时也不算在内
      final allowed = <(int, int, String)>[];
      if (_allow.isNotEmpty) {
        for (final r in ranges) {
          if (_allow.contains(text.substring(r.$1, r.$2).trim())) {
            allowed.add(r);
          }
        }
        ranges.removeWhere(allowed.contains);
      }
      final rest = ranges.isEmpty && allowed.isEmpty
          ? text
          : _cutText(text, [...ranges, ...allowed]);
      // 删完只剩标点：整段都是广告。原文本来就只有符号的段落（"※※※""……"这类分隔）不是广告，
      // 也没有规则命中——这时不能去取"第一条命中的规则"（根本没有），否则整章都显示不出来
      final lineRule = _onlyPunct.hasMatch(rest)
          ? ranges.firstOrNull?.$3
          : _lineRule(rest);
      if (lineRule != null) {
        lineHits[k] = lineRule;
        removedBy[lineRule] = (removedBy[lineRule] ?? 0) + text.length;
        continue;
      }
      if (ranges.isEmpty) continue;
      inlineHits[k] = ranges;
      for (final (s, e, id) in ranges) {
        removedBy[id] = (removedBy[id] ?? 0) + (e - s);
      }
    }
    if (lineHits.isEmpty && inlineHits.isEmpty) {
      return PurifyResult(blocks, const [], const {});
    }
    // 安全阀
    final skipped = <String>{
      if (total >= _valveMinChars)
        for (final MapEntry(key: id, value: n) in removedBy.entries)
          if (n > total * _valveRatio) id,
    };

    // 第二遍：生成结果
    final out = <ContentBlock>[];
    final removed = <int>[];
    final edited = <int, String>{};
    void hide(TextBlock b, String ruleId) {
      removed.add(b.offset);
      if (!showMarkers) return;
      // 连在一起的几段广告合成一个标记
      final last = out.lastOrNull;
      if (last is HiddenBlock) {
        out[out.length - 1] = HiddenBlock(
          offset: last.offset,
          hidden: HiddenText(
            '${last.hidden.text}\n${b.text}',
            last.hidden.ruleId,
          ),
        );
      } else {
        out.add(
          HiddenBlock(offset: b.offset, hidden: HiddenText(b.text, ruleId)),
        );
      }
    }

    for (var k = 0; k < blocks.length; k++) {
      final b = blocks[k];
      final line = lineHits[k];
      if (line != null && !skipped.contains(line)) {
        hide(b as TextBlock, line);
        continue;
      }
      final ranges = [
        for (final r in inlineHits[k] ?? const <(int, int, String)>[])
          if (!skipped.contains(r.$3)) r,
      ];
      if (ranges.isEmpty) {
        out.add(b);
        continue;
      }
      final t = b as TextBlock;
      final cut = _cut(t, ranges, markers: showMarkers);
      if (cut == null) {
        hide(t, ranges.first.$3);
      } else {
        edited[b.offset] = cut.text;
        out.add(cut);
      }
    }
    return PurifyResult(out, removed, edited);
  }

  /// 整段删除：内置的整段规则（只看短段落），以及用户 / 自动规则把整段删光的情况。
  String? _lineRule(String text) {
    if (text.length > _lineMaxChars) return null;
    for (final br in _builtins) {
      final re = br.line;
      if (re != null && re.hasMatch(text)) return br.id;
      if (br.test?.call(text) ?? false) return br.id;
    }
    return null;
  }

  /// 删掉几段之后剩下的文字（判断是不是整段广告用）。
  static String _cutText(String text, List<(int, int, String)> ranges) {
    final sorted = [...ranges]..sort((a, c) => a.$1.compareTo(c.$1));
    final sb = StringBuffer();
    var pos = 0;
    for (final (s, e, _) in sorted) {
      if (s > pos) sb.write(text.substring(pos, s));
      if (e > pos) pos = e;
    }
    if (pos < text.length) sb.write(text.substring(pos));
    return sb.toString().trim();
  }

  /// 删掉段内的几段文字（[markers] 时每段换成一个"广"字标记）；删完只剩空白和标点时返回 null（整段隐藏）。
  static TextBlock? _cut(
    TextBlock b,
    List<(int, int, String)> ranges, {
    required bool markers,
  }) {
    final sorted = [...ranges]..sort((a, c) => a.$1.compareTo(c.$1));
    // 合并重叠（保留第一条规则）
    final merged = <(int, int, String)>[];
    for (final r in sorted) {
      final last = merged.lastOrNull;
      if (last != null && r.$1 <= last.$2) {
        merged[merged.length - 1] = (
          last.$1,
          r.$2 > last.$2 ? r.$2 : last.$2,
          last.$3,
        );
      } else {
        merged.add(r);
      }
    }
    final src = b.text;
    final kept = StringBuffer();
    var pos = 0;
    for (final (s, e, _) in merged) {
      kept.write(src.substring(pos, s));
      pos = e;
    }
    kept.write(src.substring(pos));
    if (_onlyPunct.hasMatch(kept.toString())) return null;

    // 原文位置（不在删掉的范围里）在新文字里的位置
    int map(int i) {
      var delta = 0;
      for (final (s, e, _) in merged) {
        if (i < e) break;
        delta += (e - s) - (markers ? 1 : 0);
      }
      return i - delta;
    }

    final sb = StringBuffer();
    pos = 0;
    final markerRuns = <StyledRun>[];
    for (final (s, e, id) in merged) {
      sb.write(src.substring(pos, s));
      if (markers) {
        markerRuns.add(
          StyledRun(
            sb.length,
            sb.length + 1,
            const RunStyle(),
            hidden: HiddenText(src.substring(s, e), id),
          ),
        );
        sb.write(objectCharacter);
      }
      pos = e;
    }
    sb.write(src.substring(pos));
    var text = sb.toString();
    if (!markers) text = text.trimRight();

    // 原来的样式片段：去掉被删的部分，剩下的挪到新位置
    final runs = <StyledRun>[...markerRuns];
    for (final r in b.runs) {
      var a = r.start;
      for (final (s, e, _) in merged) {
        if (e <= a || s >= r.end) continue;
        if (s > a) {
          runs.add(
            StyledRun(
              map(a),
              map(s),
              r.style,
              image: r.image,
              hidden: r.hidden,
              note: r.note,
            ),
          );
        }
        a = e > a ? e : a;
      }
      if (a < r.end) {
        runs.add(
          StyledRun(
            map(a),
            map(r.end),
            r.style,
            image: r.image,
            hidden: r.hidden,
            note: r.note,
          ),
        );
      }
    }
    runs.removeWhere((r) => r.start >= r.end || r.end > text.length);
    runs.sort((x, y) => x.start.compareTo(y.start));

    return TextBlock(
      offset: b.offset,
      text: text,
      style: b.style,
      generated: b.generated,
      runs: runs,
    );
  }
}

/// 行内占位字符（行内图片、"广"字标记）
const objectCharacter = '\uFFFC';

/// 净化结果：新的内容块，删掉的段落位置，改动过的段落（位置 → 新文字）。
class PurifyResult {
  const PurifyResult(this.blocks, this.removed, this.edited);

  final List<ContentBlock> blocks;
  final List<int> removed;
  final Map<int, String> edited;
}
