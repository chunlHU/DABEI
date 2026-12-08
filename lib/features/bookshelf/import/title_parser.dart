/// 从 TXT 文件名解析书名和作者。
///
/// 支持：`《书名》作者：xx`、`书名 作者：xx`、`书名-xx`、`书名_xx`、`书名 by xx`，
/// 并去掉"(校对版全本)"、"[精校]"、网址等噪声。解析失败就用文件名作为书名。
library;

class ParsedTitle {
  const ParsedTitle(this.title, [this.author]);

  final String title;
  final String? author;

  @override
  String toString() => 'ParsedTitle($title, $author)';
}

final _ext = RegExp(
  r'\.(txt|epub|mobi|azw3?|prc|pdf|html?|xhtml|shtml)$',
  caseSensitive: false,
);

// 网址、域名
final _url = RegExp(
  r'(https?://)?(www\.|m\.)?[a-z0-9-]+\.(com|net|org|cc|cn|la|info|me|tw|io)(/\S*)?',
  caseSensitive: false,
);

// 括号里带这些词的整段删掉
const _noiseWords =
    '校对|校對|精校|全本|完本|完结|完結|全集|修订|修訂|下载|下載|txt|TXT|最新|整理|'
    '未删|無刪|无删|全文|典藏|珍藏|高清|精排|排版|无错|無錯|连载|連載|首发|首發';
final _bracketNoise = RegExp(
  '[\\(（\\[【〔〖{]'
  '[^\\(（\\[【〔〖{\\)）\\]】〕〗}]*(?:$_noiseWords)[^\\(（\\[【〔〖{\\)）\\]】〕〗}]*'
  '[\\)）\\]】〕〗}]',
);
// 去掉网址后剩下的空括号
final _emptyBrackets = RegExp(r'[\(（\[【〔〖{]\s*[\)）\]】〕〗}]');
// 不带括号的噪声词（只在书名末尾）
final _tailNoise = RegExp('[\\s_\\-—]*(?:$_noiseWords)+[\\s版]*\$');

final _authorLabel = RegExp(
  r'[\(（\[【]?\s*(?:作者|作\s*者|著者)\s*[:：]\s*([^\)）\]】]+)[\)）\]】]?',
);
final _bookMarks = RegExp(r'《([^》]+)》');
final _byAuthor = RegExp(r'^(.+?)\s+(?:by|BY|By)\s+(.+)$');
final _dashAuthor = RegExp(r'^(.+?)\s*[-_—－]+\s*(.+)$');

/// 不像作者名的"后半段"（例如"星海-第一部"里的"第一部"）。
final _notAuthor = RegExp(r'^(第|卷|上|中|下|前|后|後|番外|续|續|\d)|[部卷集篇章]$');

ParsedTitle parseTxtFileName(String fileName) {
  final base = fileName.replaceAll(_ext, '').trim();
  var s = base
      .replaceAll(_url, ' ')
      .replaceAll(_bracketNoise, ' ')
      .replaceAll(_emptyBrackets, ' ')
      .replaceAll('　', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String? author;

  // 1. 明确写了"作者："
  final a = _authorLabel.firstMatch(s);
  if (a != null) {
    author = _clean(a.group(1)!);
    s = (s.substring(0, a.start) + s.substring(a.end)).trim();
  }

  // 2. 《书名》
  final m = _bookMarks.firstMatch(s);
  String title;
  if (m != null) {
    title = m.group(1)!;
    final rest = _clean(s.substring(m.end));
    if (author == null && rest.isNotEmpty) {
      final byRest = RegExp(r'^(?:by|BY|By)\s+(.+)$').firstMatch(rest);
      final candidate = byRest?.group(1) ?? rest;
      if (_looksLikeAuthor(candidate)) author = candidate;
    }
  } else {
    title = s;
    if (author == null) {
      final by = _byAuthor.firstMatch(s);
      final dash = by == null ? _dashAuthor.firstMatch(s) : null;
      final hit = by ?? dash;
      if (hit != null && _looksLikeAuthor(_clean(hit.group(2)!))) {
        title = hit.group(1)!;
        author = _clean(hit.group(2)!);
      }
    }
  }

  title = _clean(title.replaceAll(_tailNoise, ''));
  if (title.isEmpty) title = base.isEmpty ? fileName : base;
  if (author != null && author.isEmpty) author = null;
  return ParsedTitle(title, author);
}

bool _looksLikeAuthor(String s) {
  if (s.isEmpty || _notAuthor.hasMatch(s)) return false;
  final latin = RegExp(r'^[A-Za-z .\-]+$').hasMatch(s);
  return latin ? s.length <= 40 : s.length <= 12;
}

String _clean(String s) => s
    .replaceAll(RegExp(r'[《》]'), '')
    .replaceAll(RegExp(r'^[\s\-_—－:：,，.。·]+|[\s\-_—－:：,，.。·]+$'), '')
    .trim();

/// 元数据里的书名 / 作者整理成一行：有些 EPUB（尤其是"套装"）把整段介绍连同换行写进了书名，
/// 只取第一个非空行，连续空白合成一个空格。整理后为空时返回 null。
String? cleanMetaText(String? s) {
  if (s == null) return null;
  final line = s
      .split(RegExp(r'[\r\n]+'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');
  return line.isEmpty ? null : line;
}
