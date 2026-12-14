import '../txt/chapter_rules.dart';
import 'epub_book.dart';

/// 目录里显示的一项：标题已经写全序号，层级统一成 1 = 卷、2 = 章、3 及以上 = 小节。
/// [hidden]：不显示的项（把全书章节包在里面的书名那一层，见 [tidyEpubToc]）。
typedef TidyTocEntry = ({String title, int level, bool hidden});

/// 把 EPUB 自带的目录整理成和 TXT 一样的分级、写全序号（只改目录里的显示，正文不动）：
///
/// - 书名那一层：第一层里只有一项下面挂着章节、而且它就是书名（[bookTitle]）时，这一层不显示，
///   下面的章节往上提一级——"白鹿原 > 第一章…第三十四章"直接列章。
/// - 层级：目录有好几层、而且第一层是卷（第一层写着"第一卷""上卷"，或者第二层是"第一章"这样的章）时，
///   第一层是卷、第二层是章；否则第一层就是章，更深的是小节。
///   整本目录只有一层、但里面有"第一卷"这样的条目时，按卷 / 章重新分级。
/// - 序号：正文里（封面、版权、简介、序、后记、附录这些不算）的章没有序号时，按顺序补上"第N章"；
///   已经有序号的按 TXT 的规则写全（"卷一 名称" → "第一卷 名称"）。
///   正文里大部分条目本来就有序号时不补（混着补会和原来的序号对不上）。
///   卷不补序号：没有序号的第一层多半是合集里的一本本书（"三体Ⅱ 黑暗森林""达尔文传"），补成"第一卷"反而错。
/// - 合集（至少两项下面的章各自从 1 开始编号，第一层又不是"第一卷""上部"这样的卷）：
///   第一层是书名、第二层是章，标题全部照原样，不写全也不补序号（"1.疯狂年代"不改成"第1章 疯狂年代"）。
List<TidyTocEntry> tidyEpubToc(List<EpubTocEntry> toc, {String? bookTitle}) {
  if (toc.isEmpty) return const [];
  final tidy = _tidy(toc);
  final wrapper = _bookTitleWrapper(toc, bookTitle);
  if (wrapper < 0) return tidy;
  // 按原来的结构整理好（书名是卷、下面是章），再藏起书名那一项；
  // 和它同一层的版权页、附录这些放到章那一级，和章并列
  final top = toc[wrapper].level;
  final chapterLevel = tidy[wrapper + 1].level;
  return [
    for (var i = 0; i < tidy.length; i++)
      if (i == wrapper)
        (title: tidy[i].title, level: tidy[i].level, hidden: true)
      else if (toc[i].level == top)
        (title: tidy[i].title, level: chapterLevel, hidden: false)
      else
        tidy[i],
  ];
}

/// 把全书章节包在里面的书名那一项（第一层里唯一一项有下一级的、名字和书名一样、
/// 下面至少挂着全书一半的条目）；没有时 -1
int _bookTitleWrapper(List<EpubTocEntry> toc, String? bookTitle) {
  final book = _normTitle(bookTitle ?? '');
  if (book.isEmpty) return -1;
  final minLevel = toc.map((e) => e.level).reduce((a, b) => a < b ? a : b);
  var found = -1, children = 0;
  for (var i = 0; i < toc.length; i++) {
    if (toc[i].level != minLevel) continue;
    var n = 0;
    while (i + 1 + n < toc.length && toc[i + 1 + n].level > minLevel) {
      n++;
    }
    if (n == 0) continue;
    if (found >= 0) return -1; // 不止一项有下一级：合集或者分卷，不动
    found = i;
    children = n;
  }
  if (found < 0 || children * 2 < toc.length) return -1;
  final name = _normTitle(toc[found].title);
  return name.length >= 2 &&
          (name == book || book.startsWith(name) || name.startsWith(book))
      ? found
      : -1;
}

/// 比较书名用：去掉空白、标点（书名号、括号）
String _normTitle(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '').toLowerCase();

List<TidyTocEntry> _tidy(List<EpubTocEntry> toc) {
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
    // 合集：至少两项下面的章各自从 1 开始编号（每本书自己的"第一章""1."）
    var restarts = 0;
    var seen = true;
    for (final e in toc) {
      if (e.level == minLevel) {
        seen = false;
      } else if (e.level == minLevel + 1 && !seen && titleHasNumber(e.title)) {
        seen = true;
        if (matchTitle(e.title)?.number == 1) restarts++;
      }
    }
    // 第一层是一本本书（不是"第一卷""上部"）：标题照原样，不写全序号、不补序号
    if (restarts >= 2 && !top.any((e) => isVolume(e.title))) {
      return [
        for (final e in toc)
          (title: e.title.trim(), level: e.level - minLevel + 1, hidden: false),
      ];
    }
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
  final out = <TidyTocEntry>[];
  final counters = <int, int>{};
  // 章：正文条目大部分没有序号才补（卷不补，见上）
  final chapters = [
    for (var i = 0; i < toc.length; i++)
      if (levels[i] == 2 && inBody(i)) toc[i].title,
  ];
  final bare = chapters.where((t) => !titleHasNumber(t)).length;
  final needs = chapters.isNotEmpty && bare * 10 >= chapters.length * 6;
  // 每卷的章各自从 1 编号（"第一部 / 第一章…""第二部 / 第一章…"）：补章号时每卷从头数
  var restarts = 0;
  var inVolume = false, seen = false;
  for (var i = 0; i < toc.length; i++) {
    if (levels[i] == 1) {
      inVolume = true;
      seen = false;
    } else if (levels[i] == 2 && inVolume && !seen && inBody(i)) {
      final n = titleHasNumber(toc[i].title)
          ? matchTitle(toc[i].title)?.number
          : null;
      if (n == null) continue;
      seen = true;
      if (n == 1) restarts++;
    }
  }
  final perVolume = restarts >= 2;
  for (var i = 0; i < toc.length; i++) {
    final lv = levels[i];
    final raw = toc[i].title.trim();
    var title = tocDisplayTitle(raw, lv);
    if (lv == 1 && perVolume) counters.remove(2);
    if (lv == 2 && inBody(i)) {
      if (titleHasNumber(raw)) {
        // 有序号的条目把计数接上（"第五章"后面没有序号的是第六章）
        final n = matchTitle(raw)?.number;
        if (n != null) counters[lv] = n;
      } else if (needs) {
        final n = (counters[lv] ?? 0) + 1;
        counters[lv] = n;
        title = '第${_cn(n)}章 $raw';
      }
    }
    // 新的一卷：章的计数不清零（大多数书跨卷连续编号），每卷各自编号的除外
    out.add((title: title, level: lv, hidden: false));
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
