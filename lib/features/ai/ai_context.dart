/// 发给模型的背景资料：阅读中是这本书已经读过的部分，阅读外是书架、标签、笔记、阅读记录。
///
/// 防剧透时只发用户读到的地方之前的内容（也省流量）；不防剧透时（论文、网页默认如此，设置里可改）
/// 也发当前页之后的部分。字数有上限，超过时只留当前页附近的和与问题有关的段落。
library;

/// 已读部分的一节（按阅读顺序）
class ReadSection {
  const ReadSection(this.title, this.text);

  final String? title;
  final String text;
}

/// 阅读中提问时的书和已读内容
class BookAskInfo {
  const BookAskInfo({
    required this.title,
    this.author,
    this.percent,
    this.chapter,
    this.sections = const [],
    this.fromStart = true,
    this.spoilerGuard = true,
    this.after = const [],
    this.toEnd = true,
  });

  final String title;
  final String? author;

  /// 读到全书的多少（0–1）
  final double? percent;
  final String? chapter;

  /// 读过的部分（从前往后，最后一节到当前页为止）
  final List<ReadSection> sections;

  /// [sections] 是不是从书的开头开始的（太长时只取了后面一部分）
  final bool fromStart;

  /// 防剧透：只用读过的部分，也让模型别说后面的。关掉时 [after] 里是当前页之后的内容
  final bool spoilerGuard;

  /// 当前页之后的部分（从前往后；防剧透时总是空的）
  final List<ReadSection> after;

  /// [after] 是不是一直到书的末尾（太长时只取了前面一部分）
  final bool toEnd;
}

/// 每次提问最多带多少字的正文：最近读的 + 和问题有关的段落
const recentBudget = 12000;
const snippetBudget = 6000;
const tocBudget = 3000;

/// 阅读中的系统提示
String bookSystemPrompt(
  BookAskInfo b,
  String question, {
  int recent = recentBudget,
  int snippets = snippetBudget,
}) {
  final out = StringBuffer()
    ..writeln('你是"大备读书"里的读书助手，帮用户理解他正在读的书：回答情节、人物、背景的问题，梳理大纲和人物关系。')
    ..write('书名：《${b.title}》');
  if (b.author != null && b.author!.trim().isNotEmpty) {
    out.write('，作者：${b.author!.trim()}');
  }
  out.writeln('。');
  if (b.percent != null) {
    out.write('用户读到了全书的 ${(b.percent! * 100).toStringAsFixed(0)}%');
    if (b.chapter != null && b.chapter!.trim().isNotEmpty) {
      out.write('，当前在"${b.chapter!.trim()}"');
    }
    out.writeln('。');
  }
  if (!b.spoilerGuard) return _openPrompt(out, b, question, recent, snippets);
  out
    ..writeln()
    ..writeln('回答要求：')
    ..writeln('- 以下面提供的、用户已经读过的内容为准。')
    ..writeln('- 不要透露用户还没读到的情节（即使你知道这本书）。问到后面的情节时，说明会剧透，不说。')
    ..writeln('- 资料里没有、你也不确定的，直接说不知道，不要编造。')
    ..writeln('- 用简洁的中文回答，可以分点，不要用表格。');

  final toc = _toc(b.sections);
  if (toc.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【已读部分的目录】')
      ..writeln(toc);
  }

  final recentText = _recent(b.sections, recent);
  final related = findSnippets(
    b.sections,
    questionTerms(question),
    budget: snippets,
    exclude: recentText,
  );
  if (related.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【已读部分里和问题有关的段落（按书中顺序）】')
      ..writeln(related.join('\n…\n'));
  }
  if (recentText.isNotEmpty) {
    out
      ..writeln()
      ..writeln(
        b.fromStart && recentText.length >= _total(b.sections)
            ? '【已读的全部内容】'
            : '【最近读过的内容（到当前页为止）】',
      )
      ..writeln(recentText);
  }
  return out.toString().trimRight();
}

/// 不防剧透（论文、网页等）：全文都可以用。放得下就发全文，放不下就发和问题有关的段落，
/// 再加当前页前后的内容（前面多一些）
String _openPrompt(
  StringBuffer out,
  BookAskInfo b,
  String question,
  int recent,
  int snippets,
) {
  final all = [...b.sections, ...b.after];
  out
    ..writeln()
    ..writeln('回答要求：')
    ..writeln('- 以下面提供的内容为准，可以用到全文（包括用户还没读到的部分）。')
    ..writeln('- 资料里没有、你也不确定的，直接说不知道，不要编造。')
    ..writeln('- 用简洁的中文回答，可以分点，不要用表格。');
  final toc = _toc(all);
  if (toc.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【目录】')
      ..writeln(toc);
  }
  final whole = b.fromStart && b.toEnd;
  if (whole && _total(all) <= recent + snippets) {
    out
      ..writeln()
      ..writeln('【全文】')
      ..writeln(_forward(all, recent + snippets));
    return out.toString().trimRight();
  }
  final head = b.after.isEmpty ? recent : recent * 2 ~/ 3;
  final before = _recent(b.sections, head);
  final next = _forward(b.after, recent - head);
  final related = findSnippets(
    all,
    questionTerms(question),
    budget: snippets,
    exclude: '$before\n$next',
  );
  if (related.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【全文里和问题有关的段落（按书中顺序）】')
      ..writeln(related.join('\n…\n'));
  }
  if (before.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【当前页和之前的内容】')
      ..writeln(before);
  }
  if (next.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【当前页之后的内容】')
      ..writeln(next);
  }
  return out.toString().trimRight();
}

/// 从头往后取 [budget] 个字（整段地取，带上章节名）
String _forward(List<ReadSection> sections, int budget) {
  final parts = <String>[];
  var left = budget;
  for (final s in sections) {
    if (left <= 0) break;
    var text = s.text.trim();
    if (text.isEmpty) continue;
    if (text.length > left) {
      // 取到放得下的最后一整段
      final nl = text.lastIndexOf('\n', left);
      if (nl <= 0) break;
      text = text.substring(0, nl);
      left = 0;
    } else {
      left -= text.length;
    }
    final t = s.title?.trim();
    parts.add(t == null || t.isEmpty ? text : '## $t\n$text');
  }
  return parts.join('\n\n');
}

int _total(List<ReadSection> s) =>
    s.fold(0, (n, x) => n + x.text.length + (x.title?.length ?? 0) + 2);

String _toc(List<ReadSection> sections) {
  final titles = <String>[];
  for (final s in sections) {
    final t = s.title?.trim();
    if (t == null || t.isEmpty) continue;
    if (titles.isNotEmpty && titles.last == t) continue;
    titles.add(t);
  }
  // 太多时留最后的（离当前近的更有用）
  var len = 0;
  var start = titles.length;
  while (start > 0 && len + titles[start - 1].length + 1 <= tocBudget) {
    start--;
    len += titles[start].length + 1;
  }
  return [if (start > 0) '……', ...titles.skip(start)].join('\n');
}

/// 从当前页往前取 [budget] 个字（整段地取，带上章节名）
String _recent(List<ReadSection> sections, int budget) {
  final parts = <String>[];
  var left = budget;
  for (var i = sections.length - 1; i >= 0 && left > 0; i--) {
    final s = sections[i];
    var text = s.text.trim();
    if (text.isEmpty) continue;
    if (text.length > left) {
      // 从一段的开头取起
      final cut = text.length - left;
      final nl = text.indexOf('\n', cut);
      // 放不下一整段就不要了（半段话容易让模型误解）
      if (nl < 0) break;
      text = text.substring(nl + 1);
      left = 0;
    } else {
      left -= text.length;
    }
    final t = s.title?.trim();
    parts.add(t == null || t.isEmpty ? text : '## $t\n$text');
  }
  return parts.reversed.join('\n\n');
}

/// 问题里的关键词（多半是人名、地名、物品）：去掉"是谁""什么""介绍一下"之类的问句用词，剩下 2–10 个字的词。
List<String> questionTerms(String q) {
  final out = <String>[];
  // 引号、书名号里的词最可能是名字
  for (final m in RegExp(r'[“"「『《]([^”"」』》]{1,20})[”"」』》]').allMatches(q)) {
    out.add(m[1]!.trim());
  }
  var rest = q;
  for (final w in _questionWords) {
    rest = rest.replaceAll(w, ' ');
  }
  for (final t in rest.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
    final w = t.trim();
    if (w.length < 2 || w.length > 10) continue;
    if (RegExp(r'^[0-9]+$').hasMatch(w)) continue;
    out.add(w);
  }
  final seen = <String>{};
  return [
    for (final w in out)
      if (w.isNotEmpty && seen.add(w.toLowerCase())) w,
  ];
}

/// 问句里的常用词（长的在前，先替换）
const _questionWords = [
  '为什么', '怎么样', '是什么', '有什么', '有哪些', '有没有', '是谁', '什么', '怎么', //
  '怎样', '如何', '哪些', '哪个', '哪里', '多少', '介绍一下', '介绍', '一下', '讲讲',
  '说说', '讲一讲', '说一说', '分析', '总结', '概括', '梳理', '整理', '人物关系', '人物',
  '角色', '关系', '性格', '经历', '情节', '故事', '大纲', '剧情', '主要', '目前',
  '这本书', '本书', '这一章', '这章', '本章', '前面', '之前', '以前', '后来', '现在',
  '出现', '发生', '提到', '告诉我', '帮我', '请问', '请', '他们', '她们', '它们',
  '我们', '之间', '一些', '的', '了', '吗', '呢', '吧', '啊', '和', '与', '跟', '及',
  '还有', '在', '是', '对', '中', '里', '做', '过', '到', '这个', '那个', '这', '那',
  '个', '他', '她', '它', '你', '我', '谁', '为', '被', '把', '给', '又', '都', '也',
];

/// 已读部分里提到 [terms] 的段落：每个词取最早的几处（第一次出场最能说明是谁）和最近的几处，
/// 总共不超过 [budget] 字；[exclude] 里已经有的段落不再重复。
List<String> findSnippets(
  List<ReadSection> sections,
  List<String> terms, {
  int budget = snippetBudget,
  String exclude = '',
  int firstHits = 3,
  int lastHits = 2,
}) {
  if (terms.isEmpty) return const [];
  // 所有段落（带位置，最后按书中顺序排）
  final paras = <String>[];
  for (final s in sections) {
    for (final p in s.text.split('\n')) {
      final t = p.trim();
      if (t.isNotEmpty) paras.add(t);
    }
  }
  final picked = <int>{};
  for (final term in terms) {
    final hits = <int>[];
    for (var i = 0; i < paras.length; i++) {
      if (paras[i].contains(term)) hits.add(i);
    }
    if (hits.isEmpty) continue;
    final take = hits.length <= firstHits + lastHits
        ? hits
        : [...hits.take(firstHits), ...hits.skip(hits.length - lastHits)];
    picked.addAll(take);
  }
  final out = <String>[];
  var left = budget;
  for (final i in picked.toList()..sort()) {
    var p = paras[i];
    if (exclude.contains(p)) continue;
    if (p.length > 600) p = '${p.substring(0, 600)}…';
    if (p.length > left) break;
    left -= p.length;
    out.add(p);
  }
  return out;
}

// ---------------- 阅读外 ----------------

/// 书架上的一本书
class ShelfBookInfo {
  const ShelfBookInfo({
    required this.title,
    this.author,
    this.format,
    this.tags = const [],
    this.state,
    this.percent,
    this.lastRead,
    this.added,
    this.minutes = 0,
    this.notes = 0,
  });

  final String title;
  final String? author;
  final String? format;
  final List<String> tags;

  /// 在读 / 未读 / 读完
  final String? state;
  final double? percent;
  final DateTime? lastRead;
  final DateTime? added;

  /// 累计阅读分钟数
  final int minutes;
  final int notes;
}

/// 一条笔记
class ShelfNoteInfo {
  const ShelfNoteInfo({
    this.book,
    this.quote,
    this.body,
    this.tags = const [],
    this.created,
  });

  final String? book;

  /// 划的原文
  final String? quote;

  /// 自己写的想法
  final String? body;
  final List<String> tags;
  final DateTime? created;
}

/// 大备公版书库里的一本书（书目随 App 带着，书目里写什么就给什么）
class LibraryBookInfo {
  const LibraryBookInfo({
    required this.title,
    required this.author,
    this.era,
    this.extent,
    this.tags = const [],
    this.intro = '',
    this.highlights = const [],
    this.available = true,
  });

  final String title;
  final String author;

  /// 成书年代
  final String? era;

  /// 篇幅
  final String? extent;
  final List<String> tags;
  final String intro;

  /// 这一版精排的特点
  final List<String> highlights;

  /// 已经上架（可以加到书架）；false 是正在精排、即将上架
  final bool available;
}

/// 阅读外的资料
class ShelfAskInfo {
  const ShelfAskInfo({
    this.books = const [],
    this.notes = const [],
    this.includeNotes = true,
    this.totalMinutes = 0,
    this.recentDays = const [],
    this.paperBooks = const [],
    this.booklists = const {},
    this.library = const [],
  });

  final List<ShelfBookInfo> books;
  final List<ShelfNoteInfo> notes;

  /// 带不带笔记全文（设置里可以关掉）
  final bool includeNotes;
  final int totalMinutes;

  /// 最近 30 天每天读了多少分钟（日期、分钟）
  final List<(DateTime, int)> recentDays;

  /// 读完的纸质书
  final List<String> paperBooks;

  /// 书单：名字 → 书名
  final Map<String, List<String>> booklists;

  /// 公版书库的书目（用户会问书库里有什么书、某本书怎么样）
  final List<LibraryBookInfo> library;
}

const shelfBooksBudget = 12000;
const libraryBudget = 8000;
const shelfNotesBudget = 12000;

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 阅读外的系统提示
String shelfSystemPrompt(ShelfAskInfo s, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final out = StringBuffer()
    ..writeln(
      '你是"大备读书"里的阅读助手。用户想整理、分析自己的书架、分类标签、笔记和阅读记录，'
      '也会问 App 里"公版书库"的书。今天是 ${_date(today)}。',
    )
    ..writeln()
    ..writeln('回答要求：')
    ..writeln('- 以下面的资料为准，资料里没有的不要编造；可以结合你对这些书的了解给建议。')
    ..writeln('- 建议要具体，能落到书名、标签上；用简洁的中文回答，可以分点，不要用表格。')
    ..writeln()
    ..writeln(
      '【书架】共 ${s.books.length} 本（书名 | 作者 | 标签 | 状态 | 进度 | 累计阅读 | 最近读 | 笔记数）',
    );
  var left = shelfBooksBudget;
  var shown = 0;
  // 最近读的在前
  final books = [...s.books]
    ..sort((a, b) {
      final x = a.lastRead ?? a.added ?? DateTime(1970);
      final y = b.lastRead ?? b.added ?? DateTime(1970);
      return y.compareTo(x);
    });
  for (final b in books) {
    final line = [
      '《${b.title}》',
      b.author ?? '',
      b.tags.join('、'),
      b.state ?? '',
      if (b.percent == null)
        ''
      else
        '${(b.percent! * 100).toStringAsFixed(0)}%',
      b.minutes > 0 ? '${b.minutes} 分钟' : '',
      b.lastRead == null ? '' : _date(b.lastRead!),
      b.notes > 0 ? '${b.notes} 条' : '',
    ].join(' | ');
    if (line.length + 1 > left) break;
    left -= line.length + 1;
    out.writeln(line);
    shown++;
  }
  if (shown < books.length) out.writeln('……还有 ${books.length - shown} 本没有列出');

  if (s.booklists.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【书单】');
    for (final e in s.booklists.entries) {
      out.writeln('${e.key}：${e.value.map((t) => '《$t》').join('、')}');
    }
  }
  if (s.library.isNotEmpty) _library(out, s);
  if (s.paperBooks.isNotEmpty) {
    out
      ..writeln()
      ..writeln('【读完的纸质书】${s.paperBooks.map((t) => '《$t》').join('、')}');
  }

  out
    ..writeln()
    ..writeln('【阅读记录】累计 ${s.totalMinutes} 分钟');
  if (s.recentDays.isNotEmpty) {
    out.writeln(
      '最近 30 天：${s.recentDays.map((d) => '${d.$1.month}/${d.$1.day} ${d.$2}分钟').join('，')}',
    );
  }

  out
    ..writeln()
    ..write('【笔记】共 ${s.notes.length} 条');
  if (!s.includeNotes) {
    out.writeln('（用户设置了不提供笔记内容）');
    final byBook = <String, int>{};
    for (final n in s.notes) {
      byBook.update(n.book ?? '未关联书籍', (v) => v + 1, ifAbsent: () => 1);
    }
    out.writeln(byBook.entries.map((e) => '《${e.key}》${e.value} 条').join('，'));
  } else {
    out.writeln('（新的在前）');
    var left = shelfNotesBudget;
    var n = 0;
    for (final note in s.notes) {
      final parts = [
        if (note.book != null) '《${note.book}》',
        if (note.quote != null && note.quote!.trim().isNotEmpty)
          '原文：${_clip(note.quote!, 200)}',
        if (note.body != null && note.body!.trim().isNotEmpty)
          '想法：${_clip(note.body!, 400)}',
        if (note.tags.isNotEmpty) '标签：${note.tags.join('、')}',
      ];
      final line = '- ${parts.join(' ')}';
      if (line.length + 1 > left) break;
      left -= line.length + 1;
      out.writeln(line);
      n++;
    }
    if (n < s.notes.length) out.writeln('……还有 ${s.notes.length - n} 条没有列出');
  }
  return out.toString().trimRight();
}

/// 公版书库：大备精排的公版书，用户在书库页一点就能加到书架（不用自己找文件）
void _library(StringBuffer out, ShelfAskInfo s) {
  final onShelf = {for (final b in s.books) b.title.trim()};
  out
    ..writeln()
    ..writeln(
      '【公版书库】大备读书精排的公版书，共 ${s.library.length} 本，在"公版书库"页可以直接加到书架'
      '（书名 | 作者 | 年代 | 篇幅 | 分类 | 状态）',
    );
  var left = libraryBudget;
  var shown = 0;
  for (final b in s.library) {
    final state = !b.available
        ? '正在精排，即将上架'
        : onShelf.contains(b.title.trim())
        ? '已上架，已在用户书架上'
        : '已上架';
    final lines = [
      [
        '《${b.title}》',
        b.author,
        b.era ?? '',
        b.extent ?? '',
        b.tags.join('、'),
        state,
      ].join(' | '),
      if (b.intro.trim().isNotEmpty) '  简介：${_clip(b.intro, 300)}',
      if (b.highlights.isNotEmpty) '  这一版的精排：${b.highlights.join('；')}',
    ].join('\n');
    if (lines.length + 1 > left) break;
    left -= lines.length + 1;
    out.writeln(lines);
    shown++;
  }
  if (shown < s.library.length) {
    out.writeln('……还有 ${s.library.length - shown} 本没有列出');
  }
}

String _clip(String s, int max) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= max ? t : '${t.substring(0, max)}…';
}
