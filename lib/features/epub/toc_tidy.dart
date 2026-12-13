import '../txt/chapter_rules.dart';
import 'epub_book.dart';

/// 目录里显示的一项：标题已经写全序号，层级统一成 1 = 卷、2 = 章、3 及以上 = 小节。
typedef TidyTocEntry = ({String title, int level});

/// 把 EPUB 自带的目录整理成和 TXT 一样的分级、写全序号（只改目录里的显示，正文不动）：
///
/// - 层级：目录有好几层、而且第一层是卷（第一层写着"第一卷""上卷"，或者第二层是"第一章"这样的章）时，
///   第一层是卷、第二层是章；否则第一层就是章，更深的是小节。
///   整本目录只有一层、但里面有"第一卷"这样的条目时，按卷 / 章重新分级。
/// - 序号：正文里（封面、版权、简介、序、后记、附录这些不算）的卷和章没有序号时，按顺序补上
///   "第N卷""第N章"；已经有序号的按 TXT 的规则写全（"卷一 名称" → "第一卷 名称"）。
///   正文里大部分条目本来就有序号时不补（混着补会和原来的序号对不上）。
List<TidyTocEntry> tidyEpubToc(List<EpubTocEntry> toc) {
  if (toc.isEmpty) return const [];
  final minLevel = toc.map((e) => e.level).reduce((a, b) => a < b ? a : b);
  final flat = toc.every((e) => e.level == minLevel);
  bool isVolume(String t) => matchTitle(t)?.kind == TitleKind.volume;
  bool isChapter(String t) {
    final k = matchTitle(t)?.kind;
    return k == TitleKind.chapter || k == TitleKind.numbered;
  }

  final levels = <int>[];
  if (flat) {
    if (toc.any((e) => isVolume(e.title))) {
      // 一层目录里夹着卷：卷是 1，卷后面的章是 2；第一卷之前的（封面、序）也是 1
      var inVolume = false;
      for (final e in toc) {
        if (isVolume(e.title)) {
          inVolume = true;
          levels.add(1);
        } else {
          levels.add(inVolume && !isFrontMatterTitle(e.title) ? 2 : 1);
        }
      }
    } else {
      levels.addAll(List.filled(toc.length, 2));
    }
  } else {
    final top = [
      for (final e in toc)
        if (e.level == minLevel) e,
    ];
    final second = [
      for (final e in toc)
        if (e.level == minLevel + 1) e,
    ];
    final volumes =
        top.any((e) => isVolume(e.title)) ||
        second.where((e) => isChapter(e.title)).length * 2 >= second.length &&
            second.isNotEmpty;
    for (final e in toc) {
      final rel = e.level - minLevel; // 0 = 第一层
      levels.add(volumes ? rel + 1 : rel + 2);
    }
  }

  // 补序号：只在正文范围里（第一个像正文开始的条目起；没有的话跳过封面、简介这类）
  final story = toc.indexWhere((e) => isStoryStartTitle(e.title));
  bool inBody(int i) =>
      (story < 0 || i >= story) && !isFrontMatterTitle(toc[i].title);
  String fill(int level) => level == 1 ? '卷' : '章';
  final out = <TidyTocEntry>[];
  final counters = <int, int>{};
  // 每一层里正文条目大部分没有序号才补
  final needs = <int, bool>{};
  for (final lv in {1, 2}) {
    final body = [
      for (var i = 0; i < toc.length; i++)
        if (levels[i] == lv && inBody(i)) toc[i].title,
    ];
    final bare = body.where((t) => !titleHasNumber(t)).length;
    needs[lv] = body.isNotEmpty && bare * 10 >= body.length * 6;
  }
  for (var i = 0; i < toc.length; i++) {
    final lv = levels[i];
    final raw = toc[i].title.trim();
    var title = tocDisplayTitle(raw, lv);
    if (lv <= 2 && inBody(i)) {
      if (titleHasNumber(raw)) {
        // 有序号的条目把计数接上（"第五章"后面没有序号的是第六章）
        final n = matchTitle(raw)?.number;
        if (n != null) counters[lv] = n;
      } else if (needs[lv] ?? false) {
        final n = (counters[lv] ?? 0) + 1;
        counters[lv] = n;
        title = '第${_cn(n)}${fill(lv)} $raw';
      }
    }
    // 新的一卷：章的计数不清零（大多数书跨卷连续编号）
    out.add((title: title, level: lv));
  }
  return out;
}

const _units = ['', '十', '百', '千'];
const _digits = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];

/// 1 → 一，12 → 十二，105 → 一百零五（补序号用；一万以内够用，更大的直接写阿拉伯数字）
String _cn(int n) {
  if (n <= 0 || n >= 10000) return '$n';
  final s = '$n';
  final buf = StringBuffer();
  var zero = false;
  for (var i = 0; i < s.length; i++) {
    final d = s.codeUnitAt(i) - 48;
    final unit = _units[s.length - 1 - i];
    if (d == 0) {
      zero = true;
      continue;
    }
    if (zero) buf.write('零');
    zero = false;
    // "十二"不写成"一十二"
    if (!(d == 1 && unit == '十' && buf.isEmpty)) buf.write(_digits[d]);
    buf.write(unit);
  }
  return buf.toString();
}
