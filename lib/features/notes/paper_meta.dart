import 'dart:convert';

/// 一本书（主要是 PDF 论文）的文献信息：导出到 Obsidian 时写进笔记的属性（YAML），
/// 带上 citekey，能和 Zotero Integration、Citations 这些插件生成的文献笔记连起来。
///
/// 来源：PDF 自带的文档信息和第一页里的 DOI（离线读出来的，只当草稿）、
/// 用户粘贴的 BibTeX / RIS（Zotero、Google 学术、知网都能复制），或者自己填。
class PaperMeta {
  const PaperMeta({
    this.title,
    this.authors = const [],
    this.year,
    this.journal,
    this.volume,
    this.issue,
    this.pages,
    this.publisher,
    this.doi,
    this.url,
    this.citekey,
    this.type,
  });

  final String? title;
  final List<String> authors;
  final String? year;

  /// 期刊、会议或书名（BibTeX 的 journal / booktitle）
  final String? journal;
  final String? volume;
  final String? issue;
  final String? pages;
  final String? publisher;
  final String? doi;
  final String? url;

  /// 引用键（如 smith2024deep）；没填时导出用 [suggestedCitekey]
  final String? citekey;

  /// 文献类型（article、inproceedings、book……，BibTeX 的说法）
  final String? type;

  bool get isEmpty =>
      (title ?? '').isEmpty &&
      authors.isEmpty &&
      (year ?? '').isEmpty &&
      (journal ?? '').isEmpty &&
      (doi ?? '').isEmpty &&
      (url ?? '').isEmpty &&
      (citekey ?? '').isEmpty;

  /// 导出用的引用键：自己填的，或者"第一作者的姓 + 年份 + 标题第一个实词"（全小写、只留字母数字）
  String? get effectiveCitekey {
    final own = citekey?.trim();
    if (own != null && own.isNotEmpty) return own;
    return suggestedCitekey;
  }

  String? get suggestedCitekey {
    final first = authors.firstOrNull;
    if (first == null) return null;
    final family = familyName(first);
    final word = (title ?? '')
        .split(RegExp(r'\s+'))
        .map((w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
        .firstWhere(
          (w) => w.length > 3 && !_stop.contains(w),
          orElse: () => '',
        );
    final key = '${_ascii(family)}${year ?? ''}$word';
    // 中文作者名留着原样（Zotero 的 Better BibTeX 也是这样）
    return key.isEmpty ? null : key;
  }

  static const _stop = {'the', 'with', 'from', 'into', 'over', 'towards'};

  static String _ascii(String s) {
    final t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9一-鿿]'), '');
    return t;
  }

  /// "Smith, John" → Smith；"John Smith" → Smith；中文名整个
  static String familyName(String name) {
    final n = name.trim();
    if (n.contains(',')) return n.split(',').first.trim();
    if (RegExp(r'[一-鿿]').hasMatch(n)) return n;
    final parts = n.split(RegExp(r'\s+'));
    return parts.last;
  }

  PaperMeta copyWith({
    String? title,
    List<String>? authors,
    String? year,
    String? journal,
    String? volume,
    String? issue,
    String? pages,
    String? publisher,
    String? doi,
    String? url,
    String? citekey,
    String? type,
  }) => PaperMeta(
    title: title ?? this.title,
    authors: authors ?? this.authors,
    year: year ?? this.year,
    journal: journal ?? this.journal,
    volume: volume ?? this.volume,
    issue: issue ?? this.issue,
    pages: pages ?? this.pages,
    publisher: publisher ?? this.publisher,
    doi: doi ?? this.doi,
    url: url ?? this.url,
    citekey: citekey ?? this.citekey,
    type: type ?? this.type,
  );

  /// [other] 里有、自己没有的补上（自己填过的不动）
  PaperMeta fillFrom(PaperMeta other) => PaperMeta(
    title: _pick(title, other.title),
    authors: authors.isEmpty ? other.authors : authors,
    year: _pick(year, other.year),
    journal: _pick(journal, other.journal),
    volume: _pick(volume, other.volume),
    issue: _pick(issue, other.issue),
    pages: _pick(pages, other.pages),
    publisher: _pick(publisher, other.publisher),
    doi: _pick(doi, other.doi),
    url: _pick(url, other.url),
    citekey: _pick(citekey, other.citekey),
    type: _pick(type, other.type),
  );

  static String? _pick(String? a, String? b) =>
      (a ?? '').trim().isNotEmpty ? a : b;

  Map<String, Object?> toJson() => {
    'title': ?_n(title),
    if (authors.isNotEmpty) 'authors': authors,
    'year': ?_n(year),
    'journal': ?_n(journal),
    'volume': ?_n(volume),
    'issue': ?_n(issue),
    'pages': ?_n(pages),
    'publisher': ?_n(publisher),
    'doi': ?_n(doi),
    'url': ?_n(url),
    'citekey': ?_n(citekey),
    'type': ?_n(type),
  };

  static String? _n(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  factory PaperMeta.fromJson(Map<String, Object?> j) {
    String? s(String k) => j[k] is String ? j[k]! as String : null;
    return PaperMeta(
      title: s('title'),
      authors: [
        if (j['authors'] case final List<Object?> list)
          for (final a in list)
            if (a is String && a.trim().isNotEmpty) a.trim(),
      ],
      year: s('year'),
      journal: s('journal'),
      volume: s('volume'),
      issue: s('issue'),
      pages: s('pages'),
      publisher: s('publisher'),
      doi: s('doi'),
      url: s('url'),
      citekey: s('citekey'),
      type: s('type'),
    );
  }

  /// 数据库里存的 JSON（空的存 null）
  String? encode() => isEmpty ? null : jsonEncode(toJson());

  static PaperMeta? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      return j is Map ? PaperMeta.fromJson(j.cast<String, Object?>()) : null;
    } on FormatException {
      return null;
    }
  }

  /// 粘贴来的一段：BibTeX（`@article{...}`）或者 RIS（`TY  - JOUR`）。都不像时返回 null
  static PaperMeta? parse(String text) {
    final t = text.trim();
    if (t.startsWith('@')) return parseBibtex(t);
    if (RegExp(r'^TY\s{1,2}-', multiLine: true).hasMatch(t)) {
      return parseRis(t);
    }
    return null;
  }

  /// BibTeX：只取第一条；字段值可以用 {} 或 "" 包着，可以嵌套大括号
  static PaperMeta? parseBibtex(String text) {
    final head = RegExp(r'@(\w+)\s*\{\s*([^,\s]*)\s*,').firstMatch(text);
    if (head == null) return null;
    final fields = <String, String>{};
    var i = head.end;
    final field = RegExp(r'\s*([A-Za-z][\w-]*)\s*=\s*');
    while (i < text.length) {
      final m = field.matchAsPrefix(text, i);
      if (m == null) break;
      final name = m.group(1)!.toLowerCase();
      i = m.end;
      String value;
      if (i < text.length && (text[i] == '{' || text[i] == '"')) {
        final close = text[i] == '{' ? '}' : '"';
        var depth = 0, j = i;
        for (; j < text.length; j++) {
          final c = text[j];
          if (c == '{') depth++;
          if (c == '}') depth--;
          if (close == '"' && c == '"' && j > i && depth == 0) break;
          if (close == '}' && depth == 0) break;
        }
        value = text.substring(i + 1, j);
        i = j + 1;
      } else {
        final end = text.indexOf(RegExp(r'[,}\n]'), i);
        value = text.substring(i, end < 0 ? text.length : end);
        i = end < 0 ? text.length : end;
      }
      fields[name] = _cleanTex(value);
      final comma = RegExp(r'\s*,').matchAsPrefix(text, i);
      if (comma == null) break;
      i = comma.end;
    }
    final authors = (fields['author'] ?? '')
        .split(RegExp(r'\s+and\s+', caseSensitive: false))
        .map(_bibName)
        .where((a) => a.isNotEmpty)
        .toList();
    final doi = fields['doi']?.replaceFirst(
      RegExp(r'^https?://(dx\.)?doi\.org/', caseSensitive: false),
      '',
    );
    return PaperMeta(
      type: head.group(1)!.toLowerCase(),
      citekey: head.group(2)!.isEmpty ? null : head.group(2),
      title: fields['title'],
      authors: authors,
      year:
          fields['year'] ??
          RegExp(r'\d{4}').firstMatch(fields['date'] ?? '')?.group(0),
      journal:
          fields['journal'] ??
          fields['journaltitle'] ??
          fields['booktitle'] ??
          fields['school'],
      volume: fields['volume'],
      issue: fields['number'] ?? fields['issue'],
      pages: fields['pages']?.replaceAll('--', '–'),
      publisher: fields['publisher'],
      doi: doi,
      url: fields['url'],
    );
  }

  /// 去掉 TeX 的大括号、转义、多余的空白
  static String _cleanTex(String s) => s
      .replaceAll(RegExp(r'\\[&%$#_{}]'), '')
      .replaceAll(RegExp(r'[{}]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// "Smith, John" → "John Smith"（导出时写全名）；中文名原样
  static String _bibName(String s) {
    final n = s.trim();
    if (!n.contains(',')) return n;
    final parts = n.split(',');
    final family = parts.first.trim(),
        given = parts.sublist(1).join(' ').trim();
    if (RegExp(r'[一-鿿]').hasMatch(n)) return '$family$given';
    return given.isEmpty ? family : '$given $family';
  }

  /// RIS：一行一个字段（`AU  - Smith, John`）
  static PaperMeta? parseRis(String text) {
    String? type;
    final f = <String, List<String>>{};
    for (final line in const LineSplitter().convert(text)) {
      final m = RegExp(r'^([A-Z][A-Z0-9])\s{1,2}-\s?(.*)$').firstMatch(line);
      if (m == null) continue;
      final k = m.group(1)!, v = m.group(2)!.trim();
      if (k == 'TY') type = v;
      if (k == 'ER') break;
      if (v.isNotEmpty) (f[k] ??= []).add(v);
    }
    if (type == null) return null;
    String? one(List<String> keys) {
      for (final k in keys) {
        final v = f[k]?.firstOrNull;
        if (v != null) return v;
      }
      return null;
    }

    final sp = one(['SP']), ep = one(['EP']);
    return PaperMeta(
      type: switch (type) {
        'JOUR' || 'JFULL' => 'article',
        'CONF' || 'CPAPER' => 'inproceedings',
        'BOOK' => 'book',
        'CHAP' => 'incollection',
        'THES' => 'phdthesis',
        _ => 'misc',
      },
      title: one(['TI', 'T1']),
      authors: [
        for (final a in [...?f['AU'], ...?f['A1']]) _bibName(a),
      ],
      year: RegExp(r'\d{4}')
          .firstMatch(one(['PY', 'Y1', 'DA']) ?? '')
          ?.group(0),
      journal: one(['T2', 'JO', 'JF', 'JA', 'BT']),
      volume: one(['VL']),
      issue: one(['IS']),
      pages: sp == null ? null : (ep == null ? sp : '$sp–$ep'),
      publisher: one(['PB']),
      doi: one(['DO']),
      url: one(['UR']),
    );
  }

  /// Obsidian 笔记开头的属性（YAML）。只写有的字段
  Map<String, Object> frontmatter() => {
    'title': ?_n(title),
    if (authors.isNotEmpty) 'authors': authors,
    'year': ?_n(year),
    'journal': ?_n(journal),
    'volume': ?_n(volume),
    'issue': ?_n(issue),
    'pages': ?_n(pages),
    'publisher': ?_n(publisher),
    'doi': ?_n(doi),
    'url':
        ?(_n(url) ??
        (_n(doi) == null ? null : 'https://doi.org/${doi!.trim()}')),
    'citekey': ?effectiveCitekey,
    'type': ?_n(type),
  };

  /// 这条文献的一行引用（作者. 年份. 标题. 期刊），写在导出的书的笔记开头
  String citation() {
    final who = switch (authors.length) {
      0 => null,
      1 => authors.first,
      2 => '${authors[0]}, ${authors[1]}',
      _ => '${authors.first} et al.',
    };
    return [
      ?who,
      ?_n(year),
      ?_n(title),
      if (_n(journal) case final j?)
        [
          j,
          ?_n(volume),
          if (_n(issue) case final i?) '($i)',
        ].join(' ').replaceAll(' (', '('),
      if (_n(doi) case final d?) 'doi:$d',
    ].join('. ');
  }
}
