import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../app/zip_writer.dart';
import 'mobi_reader.dart';

/// MOBI / AZW3 转成 EPUB：导入时转一次，之后和 EPUB 完全一样地排版、记笔记、听书。
///
/// - KF8（AZW3、新的 MOBI）：按骨架 / 片段索引拼回每个 XHTML 文件，`kindle:embed`、`kindle:flow`、
///   `kindle:pos` 换成 EPUB 里的图片、样式表和书内链接。
/// - 老 MOBI（MOBI6）：一整段 HTML，按 `<mbp:pagebreak/>` 分成章节，`filepos` 链接换成锚点，
///   `recindex` 图片换成图片文件。
/// - 目录来自 NCX 索引；没有时用每章的第一个标题。
class MobiBook {
  MobiBook({
    required this.title,
    required this.authors,
    required this.language,
    required this.subjects,
    required this.description,
    required this.parts,
    required this.toc,
    required this.resources,
    this.cover,
  });

  final String title;
  final List<String> authors;
  final String? language;
  final List<String> subjects;
  final String? description;

  /// 章节（完整的 XHTML 文本），文件名 text/part0000.xhtml……
  final List<String> parts;

  /// 目录：（标题、相对 OEBPS 的链接、层级 0 起）
  final List<(String, String, int)> toc;

  /// 图片、样式表等：相对 OEBPS 的路径 → 内容
  final Map<String, Uint8List> resources;

  /// 封面图片在 [resources] 里的路径
  final String? cover;
}

/// 读出一本 MOBI / AZW3。有 KF8 部分时读 KF8，否则读老格式。
MobiBook readMobiBook(Uint8List bytes) {
  final f = MobiFile.open(bytes);
  if (f.kf8 != null) {
    try {
      return _Kf8(f).read();
    } on MobiException {
      rethrow;
    } catch (_) {
      // KF8 部分读不出来时退回老格式（合订文件里两种都有）
      if (identical(f.kf8, f.mobi6)) rethrow;
    }
  }
  return _Mobi6(f).read();
}

/// 转成 EPUB 文件内容（只打包不压缩的 zip）
Uint8List mobiToEpub(Uint8List bytes) => buildEpub(readMobiBook(bytes));

/// 在后台 Isolate 里用：读 [src]，把 EPUB 写到 [dst]。返回书名（给调试用）。
String convertMobiFile(String src, String dst) {
  final book = readMobiBook(File(src).readAsBytesSync());
  File(dst).writeAsBytesSync(buildEpub(book), flush: true);
  return book.title;
}

// ---------------------------------------------------------------------------
// 共用

const _xhtmlHead =
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">\n';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// 图片类型（按文件开头判断）；不是图片返回 null
String? imageExt(Uint8List b) {
  if (b.length < 4) return null;
  if (b[0] == 0xFF && b[1] == 0xD8) return 'jpg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    return 'png';
  }
  if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return 'gif';
  if (b[0] == 0x42 && b[1] == 0x4D) return 'bmp';
  return null;
}

String _mediaType(String path) => switch (path.split('.').last) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'gif' => 'image/gif',
  'bmp' => 'image/bmp',
  'svg' => 'image/svg+xml',
  'css' => 'text/css',
  _ => 'application/octet-stream',
};

/// 在 [text] 的 [positions] 处插入锚点 `<a id="..."></a>`（落在标签中间时挪到这个标签前面）。
/// [text] 是按字节一一对应的字符串（latin1 解出来的），位置就是字节偏移。
String insertAnchors(String text, Map<int, String> positions) {
  if (positions.isEmpty) return text;
  final keys = positions.keys.toList()..sort();
  final out = StringBuffer();
  var from = 0;
  for (final raw in keys) {
    var at = raw.clamp(0, text.length);
    final lt = text.lastIndexOf('<', at == 0 ? 0 : at - 1);
    final gt = text.lastIndexOf('>', at == 0 ? 0 : at - 1);
    if (lt > gt && at > 0) at = lt;
    if (at < from) at = from;
    out
      ..write(text.substring(from, at))
      ..write('<a id="${positions[raw]}"></a>');
    from = at;
  }
  out.write(text.substring(from));
  return out.toString();
}

/// 把扁平的目录（层级）写成 nav 里的嵌套列表
String _navList(List<(String, String, int)> toc) {
  final out = StringBuffer('<ol>');
  var depth = 0;
  var open = false;
  for (final (label, href, d0) in toc) {
    final d = d0.clamp(0, depth + 1);
    if (d > depth) {
      out.write('<ol>');
      depth = d;
    } else {
      if (open) out.write('</li>');
      while (depth > d) {
        out.write('</ol></li>');
        depth--;
      }
    }
    out.write('<li><a href="${_esc(href)}">${_esc(label)}</a>');
    open = true;
  }
  if (open) out.write('</li>');
  while (depth > 0) {
    out.write('</ol></li>');
    depth--;
  }
  out.write('</ol>');
  return out.toString();
}

/// 拼出 EPUB（zip，只打包不压缩）
Uint8List buildEpub(MobiBook b) {
  final files = <String, List<int>>{};
  files['mimetype'] = ascii.encode('application/epub+zip');
  files['META-INF/container.xml'] = utf8.encode(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
    '<rootfiles><rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/></rootfiles></container>',
  );
  final manifest = StringBuffer(
    '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
  );
  final spine = StringBuffer();
  for (var i = 0; i < b.parts.length; i++) {
    final name = 'text/part${i.toString().padLeft(4, '0')}.xhtml';
    manifest.write(
      '<item id="p$i" href="$name" media-type="application/xhtml+xml"/>',
    );
    spine.write('<itemref idref="p$i"/>');
  }
  var r = 0;
  for (final path in b.resources.keys) {
    final cover = path == b.cover;
    manifest.write(
      '<item id="${cover ? 'cover-image' : 'r${r++}'}" href="${_esc(path)}" '
      'media-type="${_mediaType(path)}"${cover ? ' properties="cover-image"' : ''}/>',
    );
  }
  final meta = StringBuffer()
    ..write(
      '<dc:identifier id="uid">urn:dabeidushu:mobi:${b.title.hashCode.toUnsigned(32)}</dc:identifier>',
    )
    ..write('<dc:title>${_esc(b.title)}</dc:title>');
  for (final a in b.authors) {
    meta.write('<dc:creator>${_esc(a)}</dc:creator>');
  }
  meta.write('<dc:language>${_esc(b.language ?? 'und')}</dc:language>');
  for (final s in b.subjects) {
    meta.write('<dc:subject>${_esc(s)}</dc:subject>');
  }
  if (b.description case final d?) {
    meta.write('<dc:description>${_esc(d)}</dc:description>');
  }
  if (b.cover != null) meta.write('<meta name="cover" content="cover-image"/>');
  meta.write('<meta property="dcterms:modified">2020-01-01T00:00:00Z</meta>');
  files['OEBPS/content.opf'] = utf8.encode(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">'
    '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">$meta</metadata>'
    '<manifest>$manifest</manifest><spine>$spine</spine></package>',
  );
  files['OEBPS/nav.xhtml'] = utf8.encode(
    '$_xhtmlHead<head><meta charset="utf-8"/><title>${_esc(b.title)}</title></head>'
    '<body><nav epub:type="toc">${_navList(b.toc)}</nav></body></html>',
  );
  for (var i = 0; i < b.parts.length; i++) {
    files['OEBPS/text/part${i.toString().padLeft(4, '0')}.xhtml'] = utf8.encode(
      b.parts[i],
    );
  }
  for (final MapEntry(:key, :value) in b.resources.entries) {
    files['OEBPS/$key'] = value;
  }
  return zipFiles(files, time: DateTime(2020));
}

String _partName(int i) => 'part${i.toString().padLeft(4, '0')}.xhtml';

/// 去掉标签，只留文字（目录标题用）
String _plain(String html) => html
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// NCX 目录项按书里的先后排好、算出层级：返回（索引表里的第几项，层级 0 起）。
///
/// 索引表里的目录项不一定按书里的顺序放：有层级的目录常常先放完所有第一层（第一季、第二季……），
/// 再放第二层（第一卷、第二卷……），谁挂在谁下面记在 21（上级）、22 / 23（第一个 / 最后一个下级）里。
/// 有这些标签时按它们从第一层往下一支一支排；没有时照索引表的顺序，层级用 4（hlvl）。
List<(int, int)> ncxOrder(List<IndexEntry> ncx) {
  final hasTree = ncx.any(
    (e) => e.tag(21) != null || e.tag(22) != null || e.tag(23) != null,
  );
  if (!hasTree) {
    return [for (var i = 0; i < ncx.length; i++) (i, ncx[i].tag(4) ?? 0)];
  }
  final out = <(int, int)>[];
  final seen = <int>{};
  void walk(int i, int depth) {
    if (i < 0 || i >= ncx.length || !seen.add(i)) return; // 防坏文件里的环
    out.add((i, depth));
    final first = ncx[i].tag(22), last = ncx[i].tag(23);
    if (first == null || last == null || last < first) return;
    for (var c = first; c <= last && c < ncx.length; c++) {
      walk(c, depth + 1);
    }
  }

  for (var i = 0; i < ncx.length; i++) {
    final parent = ncx[i].tag(21);
    if (parent == null || parent < 0 || parent >= ncx.length) walk(i, 0);
  }
  // 标签不全、没被走到的项接在最后，不丢
  for (var i = 0; i < ncx.length; i++) {
    if (!seen.contains(i)) out.add((i, ncx[i].tag(4) ?? 0));
  }
  return out;
}

/// 比较目录标题和正文用：去掉空白和标点
String _normLabel(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');

/// [html]（拼好的文件，latin1 字符串）从 [at] 开始的一小段正文是不是以目录标题 [label] 开头
bool _startsWithLabel(String html, int at, String label) {
  final want = _normLabel(label);
  if (want.isEmpty || at < 0 || at > html.length) return false;
  final end = (at + 4096).clamp(0, html.length);
  var head = html.substring(at, end);
  // 落在标签中间（"size="4">第一章"）：从这个标签结束处算起
  final gt = head.indexOf('>'), lt = head.indexOf('<');
  if (gt >= 0 && (lt < 0 || gt < lt)) head = head.substring(gt + 1);
  final text = _normLabel(
    _plain(utf8.decode(latin1.encode(head), allowMalformed: true)),
  );
  return text.startsWith(want);
}

/// 元数据（标题、作者等）
({
  String title,
  List<String> authors,
  String? language,
  List<String> subjects,
  String? description,
})
_meta(MobiHeader h, MobiHeader fallback) {
  String? pick(int type) =>
      h.exth.text(type, codec: h.codec) ??
      fallback.exth.text(type, codec: fallback.codec);
  final authors = h.exth.texts(100, codec: h.codec);
  return (
    title:
        pick(503) ?? (h.fullName.isNotEmpty ? h.fullName : fallback.fullName),
    authors: authors.isNotEmpty
        ? authors
        : fallback.exth.texts(100, codec: fallback.codec),
    language: pick(524),
    subjects: {
      ...h.exth.texts(105, codec: h.codec),
      ...fallback.exth.texts(105, codec: fallback.codec),
    }.toList(),
    description: switch (pick(103)) {
      final d? => _plain(d),
      null => null,
    },
  );
}

// ---------------------------------------------------------------------------
// 老格式 MOBI6

class _Mobi6 {
  _Mobi6(this.f) : h = f.mobi6;

  final MobiFile f;
  final MobiHeader h;

  MobiBook read() {
    final raw = latin1.decode(f.rawText(h, cut: true));
    // 1. 要放锚点的位置：书里的 filepos 链接、NCX 目录项
    final targets = <int, String>{};
    final filepos = RegExp(
      r'''filepos\s*=\s*["']?0*(\d+)["']?''',
      caseSensitive: false,
    );
    for (final m in filepos.allMatches(raw)) {
      final at = int.parse(m[1]!);
      targets[at] = 'fp$at';
    }
    final cncx = <int, String>{};
    final ncx = h.ncxIndex == none
        ? const <IndexEntry>[]
        : readIndex(f.db, h.ncxIndex, cncx: cncx, codec: h.codec);
    for (final e in ncx) {
      final at = e.tag(1);
      if (at != null) targets[at] = 'fp$at';
    }
    var text = insertAnchors(raw, targets);
    // 2. 去掉外层的 html / head / body，留正文
    text = text
        .replaceAll(
          RegExp(
            r'<head[\s>].*?</head\s*>',
            caseSensitive: false,
            dotAll: true,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'<guide[\s>].*?</guide\s*>',
            caseSensitive: false,
            dotAll: true,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'</?(html|body)(\s[^>]*)?>', caseSensitive: false),
          '',
        );
    // 3. 按分页符分章；太长的再按段落切开
    final chunks = <String>[];
    var carry = '';
    for (final piece in text.split(
      RegExp(r'<mbp:pagebreak[^>]*>', caseSensitive: false),
    )) {
      final s = carry + piece;
      if (_plain(s).isEmpty && !s.contains('<img')) {
        carry = s; // 只有锚点：并到下一章
        continue;
      }
      carry = '';
      chunks.addAll(_splitLong(s));
    }
    if (carry.isNotEmpty) {
      if (chunks.isEmpty) {
        chunks.add(carry);
      } else {
        chunks[chunks.length - 1] += carry;
      }
    }
    // 4. 锚点在哪一章
    final where = <String, int>{};
    final idRe = RegExp(r'<a id="(fp\d+)"></a>');
    for (var i = 0; i < chunks.length; i++) {
      for (final m in idRe.allMatches(chunks[i])) {
        where[m[1]!] = i;
      }
    }
    // 5. 链接、图片
    final resources = <String, Uint8List>{};
    String image(int recindex) {
      final rec = f.db.record(h.firstImage + recindex - 1);
      final ext = imageExt(rec);
      if (ext == null || h.firstImage == none) return '';
      final path = 'images/r$recindex.$ext';
      resources[path] = rec;
      return '../$path';
    }

    final parts = <String>[];
    for (final c in chunks) {
      var s = c.replaceAllMapped(filepos, (m) {
        final id = 'fp${int.parse(m[1]!)}';
        final at = where[id];
        return at == null ? '' : 'href="${_partName(at)}#$id"';
      });
      s = s.replaceAllMapped(
        RegExp(r'''recindex\s*=\s*["']?0*(\d+)["']?''', caseSensitive: false),
        (m) => 'src="${image(int.parse(m[1]!))}"',
      );
      s = s.replaceAll(RegExp(r'</?mbp:[^>]*>', caseSensitive: false), '');
      final body = h.codec == utf8
          ? utf8.decode(latin1.encode(s), allowMalformed: true)
          : cp1252.decode(latin1.encode(s));
      parts.add(
        '$_xhtmlHead<head><meta charset="utf-8"/><title></title></head>'
        '<body>$body</body></html>',
      );
    }
    // 6. 目录
    final toc = <(String, String, int)>[];
    for (final (i, depth) in ncxOrder(ncx)) {
      final e = ncx[i];
      final at = e.tag(1);
      final label = cncx[e.tag(3)];
      if (at == null || label == null) continue;
      final part = where['fp$at'];
      if (part == null) continue;
      toc.add((_decodeLabel(label), 'text/${_partName(part)}#fp$at', depth));
    }
    if (toc.isEmpty) toc.addAll(_headingToc(parts));
    final meta = _meta(h, h);
    final cover = _cover(h.exth.number(201), image);
    return MobiBook(
      title: meta.title,
      authors: meta.authors,
      language: meta.language,
      subjects: meta.subjects,
      description: meta.description,
      parts: parts,
      toc: toc,
      resources: resources,
      cover: cover,
    );
  }

  /// CNCX 里的字符串已经按头里的编码解过了
  String _decodeLabel(String s) => s.trim();
}

/// 封面：EXTH 201 是封面在图片里的序号（从 0 起）
String? _cover(int? offset, String Function(int recindex) image) {
  if (offset == null || offset == none) return null;
  final p = image(offset + 1);
  return p.isEmpty ? null : p.substring(3);
}

/// 太长的一章（老 MOBI 没有分页符时整本是一章）按段落切成约 150 KB 一段
List<String> _splitLong(String s) {
  const limit = 150 * 1024;
  if (s.length <= limit * 1.3) return [s];
  final out = <String>[];
  var from = 0;
  final cut = RegExp(r'<(p|h[1-6]|div)[\s>]', caseSensitive: false);
  while (s.length - from > limit * 1.3) {
    final m = cut.allMatches(s, from + limit).firstOrNull;
    if (m == null) break;
    out.add(s.substring(from, m.start));
    from = m.start;
  }
  out.add(s.substring(from));
  return out;
}

/// 没有 NCX 时：每章第一个 h1–h3 当目录
List<(String, String, int)> _headingToc(List<String> parts) {
  final out = <(String, String, int)>[];
  final re = RegExp(
    r'<h([1-3])[^>]*>(.*?)</h\1\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  for (var i = 0; i < parts.length; i++) {
    final m = re.firstMatch(parts[i]);
    final label = m == null ? '' : _plain(m[2]!);
    if (label.isEmpty || label.length > 80) continue;
    out.add((label, 'text/${_partName(i)}', 0));
  }
  return out;
}

// ---------------------------------------------------------------------------
// KF8（AZW3）

class _Kf8 {
  _Kf8(this.f) : h = f.kf8!;

  final MobiFile f;
  final MobiHeader h;

  late final int _resBase = _resourceBase();

  /// 图片等资源从哪条记录开始：独立的 AZW3 是 KF8 头里写的；合订文件（新旧两种都有的 MOBI）
  /// 的图片放在旧格式那一段，用旧格式头里的编号。几种都试，取第一个看着是资源的。
  int _resourceBase() {
    if (h.firstImage == none) return none;
    bool looks(int i) {
      final r = f.db.record(i);
      if (imageExt(r) != null) return true;
      final tag = ascii4(r, 0);
      return const {'RESC', 'FONT', 'CRES', 'kind'}.contains(tag);
    }

    final candidates = [
      if (h.base > 0) f.mobi6.firstImage,
      h.abs(h.firstImage),
      h.firstImage,
    ];
    for (final c in candidates) {
      if (c != none && looks(c)) return c;
    }
    return h.abs(h.firstImage);
  }

  MobiBook read() {
    if (h.skelIndex == none || h.fragIndex == none) {
      throw const MobiException(MobiProblem.corrupt, 'kf8 index');
    }
    final raw = latin1.decode(f.rawText(h));
    // 文本流：第 0 个是正文，其余是样式表、SVG 等
    final flows = <String>[];
    if (h.fdstIndex != none) {
      final fdst = f.db.record(h.abs(h.fdstIndex));
      if (ascii4(fdst, 0) == 'FDST') {
        final table = u32(fdst, 4), n = u32(fdst, 8);
        for (var i = 0; i < n; i++) {
          final s = u32(fdst, table + i * 8), e = u32(fdst, table + i * 8 + 4);
          if (s > e || e > raw.length) break;
          flows.add(raw.substring(s, e));
        }
      }
    }
    if (flows.isEmpty) flows.add(raw);
    final text = flows.first;

    // 骨架和片段：每个 XHTML 文件 = 骨架 + 按位置插进去的若干片段
    final skels = readIndex(f.db, h.abs(h.skelIndex));
    final frags = readIndex(f.db, h.abs(h.fragIndex));
    if (skels.isEmpty) {
      throw const MobiException(MobiProblem.corrupt, 'no skeleton');
    }
    final parts = <String>[];
    final fragAt = <(int, int)>[]; // 每个片段：在第几个文件、从哪里开始
    // 每个文件在"拼好的坐标"里的起点和长度：骨架在正文流里从哪开始，后面紧跟着它的片段，
    // 拼好以后还是这一段，只是片段挪进了骨架里。目录项的绝对位置（标签 1）就是这个坐标。
    final partRange = <(int, int)>[];
    var fp = 0;
    for (final sk in skels) {
      final count = sk.tag(1) ?? 0;
      final pos = sk.tag(6) ?? 0, len = sk.tag(6, 1) ?? 0;
      if (pos + len > text.length) break;
      var part = text.substring(pos, pos + len);
      var base = pos + len;
      for (var i = 0; i < count && fp < frags.length; i++, fp++) {
        final fr = frags[fp];
        final insert = (int.tryParse(fr.name) ?? 0) - pos;
        final flen = fr.tag(6, 1) ?? 0;
        if (base + flen > text.length) break;
        final at = insert.clamp(0, part.length);
        part =
            part.substring(0, at) +
            text.substring(base, base + flen) +
            part.substring(at);
        fragAt.add((parts.length, at));
        base += flen;
      }
      partRange.add((pos, part.length));
      parts.add(part);
    }

    // 书内位置（kindle:pos:fid:XXXX:off:YYYYYYYYYY）和目录项：插上锚点
    final targets = <int, Map<int, String>>{};
    String? anchor(int fid, int off) {
      if (fid < 0 || fid >= fragAt.length) return null;
      final (part, start) = fragAt[fid];
      final id = 'kp${fid}_$off';
      (targets[part] ??= {})[start + off] = id;
      return '${_partName(part)}#$id';
    }

    final posRe = RegExp(r'kindle:pos:fid:([0-9A-V]{4}):off:([0-9A-V]{10})');
    final links = <String, String>{};
    for (final p in parts) {
      for (final m in posRe.allMatches(p)) {
        final fid = base32(m[1]!), off = base32(m[2]!);
        if (fid == null || off == null) continue;
        links[m[0]!] = anchor(fid, off) ?? '';
      }
    }
    final cncx = <int, String>{};
    final ncx = h.ncxIndex == none
        ? const <IndexEntry>[]
        : readIndex(f.db, h.abs(h.ncxIndex), cncx: cncx);
    // 目录项的位置有两种记法：片段编号 + 偏移（标签 6），和绝对位置（标签 1）。
    // KindleGen 做的书两种一致；有的转换工具把片段编号写成了目录的流水号（每章不止一个片段时
    // 就错开了，点目录跳到前一两章），这时看哪个位置后面紧跟着目录标题，用哪个。
    (int, int)? byPos(int? pos) {
      if (pos == null) return null;
      for (var k = 0; k < partRange.length; k++) {
        final (st, len) = partRange[k];
        if (pos >= st && pos < st + len) return (k, pos - st);
      }
      return null;
    }

    (int, int)? byFid(int? fid, int? off) {
      if (fid == null || off == null || fid < 0 || fid >= fragAt.length) {
        return null;
      }
      final (part, start) = fragAt[fid];
      return (part, start + off);
    }

    final toc = <(String, String, int)>[];
    for (final (i, depth) in ncxOrder(ncx)) {
      final e = ncx[i];
      final label = cncx[e.tag(3)];
      if (label == null) continue;
      final f = byFid(e.tag(6), e.tag(6, 1));
      final p = byPos(e.tag(1));
      String? href;
      if (f != null &&
          (p == null ||
              p == f ||
              _startsWithLabel(parts[f.$1], f.$2, label) ||
              !_startsWithLabel(parts[p.$1], p.$2, label))) {
        href = anchor(e.tag(6)!, e.tag(6, 1)!);
      } else if (p != null) {
        final id = 'np${e.tag(1)}';
        (targets[p.$1] ??= {})[p.$2] = id;
        href = '${_partName(p.$1)}#$id';
      }
      if (href == null) continue;
      toc.add((label.trim(), 'text/$href', depth));
    }
    for (var i = 0; i < parts.length; i++) {
      if (targets[i] case final t?) parts[i] = insertAnchors(parts[i], t);
    }

    // 资源：图片、样式表
    final resources = <String, Uint8List>{};
    String embed(int n) {
      if (_resBase == none || n < 1) return '';
      final rec = f.db.record(_resBase + n - 1);
      final ext = imageExt(rec);
      if (ext == null) return '';
      final path = 'images/r$n.$ext';
      resources[path] = rec;
      return '../$path';
    }

    final embedRe = RegExp(r'kindle:embed:([0-9A-V]{4})(\?mime=[^"\x27)\s]*)?');
    final flowRe = RegExp(r'kindle:flow:([0-9A-V]{4})(\?mime=([^"\x27)\s]*))?');
    String fixResources(String s) =>
        s.replaceAllMapped(embedRe, (m) => embed(base32(m[1]!) ?? 0));
    final written = <int>{};
    String flow(int k, String? mime) {
      if (k <= 0 || k >= flows.length) return '';
      final svg = mime != null && mime.contains('svg');
      final path = svg ? 'images/flow$k.svg' : 'styles/flow$k.css';
      if (written.add(k)) {
        final body = fixResources(
          utf8.decode(latin1.encode(flows[k]), allowMalformed: true),
        );
        resources[path] = utf8.encode(body);
      }
      return '../$path';
    }

    for (var i = 0; i < parts.length; i++) {
      var s = parts[i].replaceAllMapped(posRe, (m) => links[m[0]!] ?? '');
      s = s.replaceAllMapped(flowRe, (m) => flow(base32(m[1]!) ?? 0, m[3]));
      s = utf8.decode(latin1.encode(s), allowMalformed: true);
      parts[i] = fixResources(s);
    }
    if (toc.isEmpty) toc.addAll(_headingToc(parts));

    final meta = _meta(h, f.mobi6);
    final coverIdx = h.exth.number(201) ?? f.mobi6.exth.number(201);
    final cover = _cover(coverIdx, embed);
    return MobiBook(
      title: meta.title,
      authors: meta.authors,
      language: meta.language,
      subjects: meta.subjects,
      description: meta.description,
      parts: parts,
      toc: toc,
      resources: resources,
      cover: cover,
    );
  }
}
