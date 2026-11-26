import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as hdom;
import 'package:html/parser.dart' as html;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'zip_reader.dart';

/// spine 里的一章：zip 中的路径和解压后的大小（用来估算全书进度，不用解压）。
class SpineItem {
  const SpineItem(this.path, this.size);

  final String path;
  final int size;
}

/// 目录项：指向第 [spine] 章，[fragment] 是章内锚点（#id），没有时指向章首。
class EpubTocEntry {
  const EpubTocEntry(this.title, this.level, this.spine, this.fragment);

  final String title;

  /// 1 = 第一层
  final int level;
  final int spine;
  final String? fragment;
}

/// 打开 EPUB 时读出的结构：只读 OPF 和目录文件，正文按需读取。
class EpubBook {
  const EpubBook({
    required this.title,
    required this.spine,
    required this.toc,
    required this.fixedLayout,
  });

  final String? title;
  final List<SpineItem> spine;
  final List<EpubTocEntry> toc;

  /// 固定版式（漫画、绘本），原生排版不支持
  final bool fixedLayout;

  /// 解析失败（不是有效的 EPUB）时抛出 [FormatException]。
  static EpubBook parse(ZipReader zip) {
    final container = zip.read('META-INF/container.xml');
    if (container == null) {
      throw const FormatException('缺少 META-INF/container.xml');
    }
    final opfPath = _xml(container)
        .findAllElements('rootfile', namespaceUri: '*')
        .map((e) => e.getAttribute('full-path'))
        .whereType<String>()
        .firstOrNull;
    if (opfPath == null) {
      throw const FormatException('container.xml 中没有 rootfile');
    }
    final opfBytes = zip.read(opfPath);
    if (opfBytes == null) throw FormatException('找不到 $opfPath');
    final opf = _xml(opfBytes);

    // manifest：id → (路径, 类型, properties)
    final manifest = <String, ({String path, String type, String props})>{};
    for (final e in opf.findAllElements('item', namespaceUri: '*')) {
      final id = e.getAttribute('id'), href = e.getAttribute('href');
      if (id == null || href == null) continue;
      manifest[id] = (
        path: resolveHref(opfPath, href),
        type: e.getAttribute('media-type') ?? '',
        props: e.getAttribute('properties') ?? '',
      );
    }

    final spineEl = opf.findAllElements('spine', namespaceUri: '*').firstOrNull;
    final spine = <SpineItem>[];
    for (final ref in opf.findAllElements('itemref', namespaceUri: '*')) {
      final item = manifest[ref.getAttribute('idref')];
      if (item == null || !_isDocument(item.type, item.path)) continue;
      final entry = zip.entries[item.path];
      if (entry == null) continue;
      spine.add(SpineItem(item.path, entry.size));
    }
    if (spine.isEmpty) throw const FormatException('EPUB 里没有正文');

    final fixed = opf
        .findAllElements('meta', namespaceUri: '*')
        .any(
          (m) =>
              m.getAttribute('property') == 'rendition:layout' &&
              m.innerText.trim() == 'pre-paginated',
        );

    // 目录：优先 EPUB 3 的 nav，没有（或为空）时用 EPUB 2 的 NCX
    final index = {for (var i = 0; i < spine.length; i++) spine[i].path: i};
    var toc = <EpubTocEntry>[];
    final nav = manifest.values
        .where((m) => m.props.split(' ').contains('nav'))
        .firstOrNull;
    if (nav != null) {
      final bytes = zip.read(nav.path);
      if (bytes != null) toc = _parseNav(bytes, nav.path, index);
    }
    if (toc.isEmpty) {
      final ncx =
          manifest[spineEl?.getAttribute('toc')] ??
          manifest.values
              .where((m) => m.type == 'application/x-dtbncx+xml')
              .firstOrNull;
      if (ncx != null) {
        final bytes = zip.read(ncx.path);
        if (bytes != null) toc = _parseNcx(bytes, ncx.path, index);
      }
    }

    final title = opf
        .findAllElements('title', namespaceUri: '*')
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .firstOrNull;
    return EpubBook(title: title, spine: spine, toc: toc, fixedLayout: fixed);
  }

  static bool _isDocument(String type, String path) =>
      type == 'application/xhtml+xml' ||
      type == 'text/html' ||
      (type.isEmpty &&
          RegExp(r'\.x?html?$', caseSensitive: false).hasMatch(path));
}

/// 把 [from] 文件里的相对链接解析成 zip 内的路径（不含 #锚点）。
String resolveHref(String from, String href) {
  final clean = Uri.decodeFull(href.split('#').first);
  final dir = p.posix.dirname(from);
  return p.posix.normalize(dir == '.' ? clean : p.posix.join(dir, clean));
}

String? _fragment(String href) {
  final k = href.indexOf('#');
  return k < 0 || k == href.length - 1
      ? null
      : Uri.decodeComponent(href.substring(k + 1));
}

XmlDocument _xml(Uint8List bytes) {
  try {
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  } on XmlException catch (e) {
    throw FormatException('XML 解析失败：${e.message}');
  }
}

/// EPUB 3 的 nav 文件：`<nav epub:type="toc"><ol><li><a href>…</a><ol>…</ol></li></ol></nav>`。
/// 用宽松的 HTML 解析（nav 是 XHTML，不规范的也能读）。
List<EpubTocEntry> _parseNav(
  Uint8List bytes,
  String navPath,
  Map<String, int> index,
) {
  final doc = html.parse(utf8.decode(bytes, allowMalformed: true));
  final navs = doc.querySelectorAll('nav');
  final nav =
      navs
          .where(
            (n) => n.attributes.entries.any(
              (a) => '${a.key}'.endsWith('type') && a.value.contains('toc'),
            ),
          )
          .firstOrNull ??
      navs.firstOrNull;
  final out = <EpubTocEntry>[];
  void walk(hdom.Element ol, int level) {
    for (final li in ol.children.where((c) => c.localName == 'li')) {
      final link = li.children
          .where((c) => c.localName == 'a' || c.localName == 'span')
          .firstOrNull;
      final title = (link?.text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
      final href = link?.attributes['href'];
      if (title.isNotEmpty && href != null) {
        final spine = index[resolveHref(navPath, href)];
        if (spine != null) {
          out.add(EpubTocEntry(title, level, spine, _fragment(href)));
        }
      }
      for (final sub in li.children.where(
        (c) => c.localName == 'ol' || c.localName == 'ul',
      )) {
        walk(sub, level + 1);
      }
    }
  }

  final root = nav?.children
      .where((c) => c.localName == 'ol' || c.localName == 'ul')
      .firstOrNull;
  if (root != null) walk(root, 1);
  return out;
}

/// EPUB 2 的 NCX：`navMap > navPoint(navLabel/text, content@src, navPoint…)`。
List<EpubTocEntry> _parseNcx(
  Uint8List bytes,
  String ncxPath,
  Map<String, int> index,
) {
  final XmlDocument doc;
  try {
    doc = _xml(bytes);
  } on FormatException {
    return const [];
  }
  final out = <EpubTocEntry>[];
  void walk(XmlElement parent, int level) {
    for (final np in parent.childElements.where(
      (e) => e.localName == 'navPoint',
    )) {
      final title = np
          .findAllElements('text', namespaceUri: '*')
          .map((e) => e.innerText.replaceAll(RegExp(r'\s+'), ' ').trim())
          .firstOrNull;
      final src = np.childElements
          .where((e) => e.localName == 'content')
          .firstOrNull
          ?.getAttribute('src');
      if (title != null && title.isNotEmpty && src != null) {
        final spine = index[resolveHref(ncxPath, src)];
        if (spine != null) {
          out.add(EpubTocEntry(title, level, spine, _fragment(src)));
        }
      }
      walk(np, level + 1);
    }
  }

  final navMap = doc.findAllElements('navMap', namespaceUri: '*').firstOrNull;
  if (navMap != null) walk(navMap, 1);
  return out;
}
