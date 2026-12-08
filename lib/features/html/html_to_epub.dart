import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../epub/epub_session.dart' show decodeXhtml;
import '../mobi/mobi_to_epub.dart';
import '../txt/codec/decoders.dart';
import '../txt/codec/encoding_detector.dart';

/// 网页（HTML）转成 EPUB：导入时转一次，之后和 EPUB 一样排版、记笔记、听书。
///
/// 只用文件里本来就有的内容，不联网：外链图片、脚本、样式表都不要，只留写在文件里的图片（data: 地址）。
/// 有 `<article>` / `<main>` 时只取正文那一块，去掉导航、表单等；按 h1–h3 生成目录，正文很长时在大标题处分章。

/// 一章至少多少字才在下一个大标题处分开（短网页就是一章）
const _partChars = 4000;

/// 这些元素整个不要：脚本、样式、表单、嵌入的内容
const _drop = {
  'script', 'style', 'noscript', 'template', 'iframe', 'object', 'embed', //
  'form', 'input', 'button', 'select', 'textarea', 'canvas', 'video',
  'audio', 'svg', 'link', 'meta', 'nav', 'dialog',
};

/// 文章区域：公众号文章的正文、通用的 article / main（按这个顺序找）
const _contentSelectors = [
  '#js_content', '.rich_media_content', 'article', 'main', '[role=main]', //
];

int _len(dom.Element e) => e.text.replaceAll(RegExp(r'\s+'), '').length;

/// 有些排版工具（公众号常见）把整段正文放在 `<svg><foreignObject>` 里：把里面的 HTML 拿出来，不然会随 svg 一起丢掉
void _unwrapSvgText(dom.Element root) {
  for (final svg in root.querySelectorAll('svg').toList()) {
    if (svg.parent == null) continue;
    final inner = [
      for (final f in svg.querySelectorAll('*'))
        if (f.localName?.toLowerCase() == 'foreignobject') ...f.nodes,
    ];
    if (inner.isEmpty) continue;
    final box = dom.Element.tag('div');
    for (final n in inner) {
      box.append(n);
    }
    svg.replaceWith(box);
  }
}

/// 在后台 Isolate 里用：读 [src]（HTML），把 EPUB 写到 [dst]。[name] 是网页里找不到标题时用的名字。
/// 返回标题（给调试用）。
String convertHtmlFile(String src, String dst, String name) {
  final book = readHtmlBook(File(src).readAsBytesSync(), name: name);
  File(dst).writeAsBytesSync(buildEpub(book), flush: true);
  return book.title;
}

/// 读出网页的标题、作者和正文，拼成和 MOBI 转换一样的结构（再用同一个 [buildEpub] 打包）
MobiBook readHtmlBook(Uint8List bytes, {String name = ''}) {
  final doc = html.parse(decodeHtml(bytes));
  String? meta(String attr, String name) {
    for (final m in doc.querySelectorAll('meta')) {
      if (m.attributes[attr]?.toLowerCase() == name) {
        final v = m.attributes['content']?.trim();
        if (v != null && v.isNotEmpty) return v;
      }
    }
    return null;
  }

  final h1s = doc.querySelectorAll('h1');
  final title =
      meta('property', 'og:title') ??
      (h1s.length == 1 ? _text(h1s.single) : null) ??
      _text(doc.querySelector('title'));
  final author =
      meta('name', 'author') ??
      meta('property', 'article:author') ??
      meta('property', 'og:site_name');
  final description =
      meta('name', 'description') ?? meta('property', 'og:description');
  final lang = doc.documentElement?.attributes['lang'];

  final page = doc.body ?? doc.documentElement!;
  _unwrapSvgText(page);
  for (final e in page.querySelectorAll('*').toList()) {
    if (_drop.contains(e.localName) ||
        e.attributes['role'] == 'navigation' ||
        e.attributes['hidden'] != null) {
      e.remove();
    }
  }
  // 正文：认得出文章区域就只要那一块（网站的页头页脚、侧栏不要）。
  // 但这一块的字太少（比如 article 只是一段摘要）时不信它，用整页
  final all = _len(page);
  var root = page;
  for (final sel in _contentSelectors) {
    final c = page.querySelector(sel);
    if (c != null && _len(c) > 0 && _len(c) >= all * 0.3) {
      root = c;
      break;
    }
  }
  // 只有一层套一层的 div 时往里走，分章时能看到标题
  while (root.children.length == 1 &&
      root.nodes.whereType<dom.Text>().every((t) => t.text.trim().isEmpty) &&
      !_isHeading(root.children.single)) {
    root = root.children.single;
  }

  final resources = <String, Uint8List>{};
  var images = 0;
  for (final img in root.querySelectorAll('img').toList()) {
    final data = _dataUri(img.attributes['src'] ?? '');
    final ext = data == null ? null : imageExt(data);
    if (data == null || ext == null) {
      // 外链、相对路径的图片拿不到（不联网，也没有旁边的文件夹）：去掉，留下说明文字
      final alt = img.attributes['alt']?.trim() ?? '';
      if (alt.isEmpty) {
        img.remove();
      } else {
        img.replaceWith(dom.Text('[$alt]'));
      }
      continue;
    }
    final path = 'images/w${images++}.$ext';
    resources[path] = data;
    img.attributes
      ..clear()
      ..['src'] = '../$path'
      ..['alt'] = '';
  }
  // 站外链接不能点（阅读页里不打开网页），只留文字；书内的 #锚点 照留
  for (final a in root.querySelectorAll('a[href]')) {
    if (!(a.attributes['href'] ?? '').startsWith('#')) {
      a.attributes.remove('href');
    }
  }
  for (final e in root.querySelectorAll('*')) {
    e.attributes.removeWhere(
      (k, _) => k is String && (k.startsWith('on') || k == 'style'),
    );
  }

  // 分章：在顶层的 h1 / h2 处，前面已经够长时开新的一章
  final chunks = <List<dom.Node>>[[]];
  var chars = 0;
  for (final n in root.nodes.toList()) {
    if (n is dom.Element &&
        (n.localName == 'h1' || n.localName == 'h2') &&
        chars >= _partChars) {
      chunks.add([]);
      chars = 0;
    }
    chunks.last.add(n);
    chars += n.text?.length ?? 0;
  }

  final docTitle = title ?? name;
  final parts = <String>[];
  final toc = <(String, String, int)>[];
  var anchor = 0;
  for (final (i, chunk) in chunks.indexed) {
    final name = 'part${i.toString().padLeft(4, '0')}.xhtml';
    final body = StringBuffer();
    for (final n in chunk) {
      if (n is dom.Element) {
        for (final h in [
          if (_isHeading(n)) n,
          ...n.querySelectorAll('h1,h2,h3'),
        ]) {
          final label = _text(h);
          if (label == null) continue;
          final id = h.id.isNotEmpty ? h.id : 'w${anchor++}';
          h.id = id;
          toc.add((label, 'text/$name#$id', int.parse(h.localName![1]) - 1));
        }
        body.write(n.outerHtml);
      } else if (n is dom.Text) {
        body.write(const HtmlEscape(HtmlEscapeMode.element).convert(n.text));
      }
    }
    parts.add(
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<html xmlns="http://www.w3.org/1999/xhtml"><head><meta charset="utf-8"/>'
      '<title>${const HtmlEscape().convert(docTitle)}</title></head>'
      '<body>$body</body></html>',
    );
  }
  // 目录层级从 0 起（没有 h1 时 h2 就是第一层）
  if (toc.isNotEmpty) {
    final top = toc.map((e) => e.$3).reduce((a, b) => a < b ? a : b);
    for (var i = 0; i < toc.length; i++) {
      toc[i] = (toc[i].$1, toc[i].$2, toc[i].$3 - top);
    }
  } else {
    toc.add((docTitle, 'text/part0000.xhtml', 0));
  }
  return MobiBook(
    title: docTitle,
    authors: [?author],
    language: lang,
    subjects: const [],
    description: description,
    parts: parts,
    toc: toc,
    resources: resources,
  );
}

/// 按 BOM、`<meta charset>` 解码；都没有时按内容猜（国内的老网页常是 GBK）
String decodeHtml(Uint8List bytes) {
  final head = String.fromCharCodes(bytes.take(2048));
  final declared = RegExp(
    r'''charset\s*=\s*["']?\s*([\w-]+)''',
    caseSensitive: false,
  ).firstMatch(head);
  final bom =
      bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF));
  if (declared != null || bom) return decodeXhtml(bytes);
  final enc = detectEncoding(bytes, complete: true);
  return decodeBytes(enc.encoding, bytes, enc.bomLength);
}

bool _isHeading(dom.Element e) =>
    const {'h1', 'h2', 'h3'}.contains(e.localName);

String? _text(dom.Element? e) {
  final t = e?.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t == null || t.isEmpty ? null : t;
}

/// `data:image/png;base64,...` 里的图片；不是这种地址返回 null
Uint8List? _dataUri(String src) {
  if (!src.startsWith('data:')) return null;
  try {
    return UriData.parse(src).contentAsBytes();
  } on FormatException {
    return null;
  }
}
