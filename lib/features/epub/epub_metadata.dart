import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'zip_reader.dart';

/// EPUB 的书名、作者、封面。导入时解析一次，存进数据库，书架不依赖 WebView。
class EpubMetadata {
  const EpubMetadata({
    this.title,
    this.author,
    this.language,
    this.coverEntry,
    this.coverMediaType,
    this.subjects = const [],
  });

  final String? title;
  final String? author;
  final String? language;

  /// 封面图在 zip 中的路径
  final String? coverEntry;
  final String? coverMediaType;

  /// 书自带的分类（dc:subject），导入时问用户要不要当标签用
  final List<String> subjects;

  /// 封面图的扩展名（保存文件用）
  String get coverExtension => switch (coverMediaType) {
    'image/png' => 'png',
    'image/gif' => 'gif',
    'image/webp' => 'webp',
    'image/svg+xml' => 'svg',
    _ => 'jpg',
  };
}

/// 解析失败（不是有效的 EPUB）时抛出 [FormatException]。
EpubMetadata readEpubMetadata(ZipReader zip) {
  final container = zip.read('META-INF/container.xml');
  if (container == null) {
    throw const FormatException('缺少 META-INF/container.xml');
  }
  final rootfile = _parse(container)
      .findAllElements('rootfile', namespaceUri: '*')
      .map((e) => e.getAttribute('full-path'))
      .whereType<String>()
      .firstOrNull;
  if (rootfile == null) {
    throw const FormatException('container.xml 中没有 rootfile');
  }
  final opfBytes = zip.read(rootfile);
  if (opfBytes == null) throw FormatException('找不到 $rootfile');
  final opf = _parse(opfBytes);
  final base = p.posix.dirname(rootfile);

  String? text(String name) => opf
      .findAllElements(name, namespaceUri: '*')
      .map((e) => e.innerText.trim())
      .where((t) => t.isNotEmpty)
      .firstOrNull;

  final items = opf.findAllElements('item', namespaceUri: '*').toList();
  String resolve(String href) {
    final decoded = Uri.decodeFull(href);
    return base == '.'
        ? decoded
        : p.posix.normalize(p.posix.join(base, decoded));
  }

  XmlElement? cover;
  // EPUB 3：properties="cover-image"
  cover = items
      .where(
        (e) => (e.getAttribute('properties') ?? '')
            .split(' ')
            .contains('cover-image'),
      )
      .firstOrNull;
  // EPUB 2：<meta name="cover" content="封面 item 的 id">
  if (cover == null) {
    final id = opf
        .findAllElements('meta', namespaceUri: '*')
        .where((e) => e.getAttribute('name') == 'cover')
        .map((e) => e.getAttribute('content'))
        .whereType<String>()
        .firstOrNull;
    if (id != null) {
      cover =
          items.where((e) => e.getAttribute('id') == id).firstOrNull ??
          items.where((e) => e.getAttribute('href') == id).firstOrNull;
    }
  }
  // 兜底：id 或文件名里带 cover 的图片
  cover ??= items
      .where(
        (e) =>
            (e.getAttribute('media-type') ?? '').startsWith('image/') &&
            '${e.getAttribute('id')} ${e.getAttribute('href')}'
                .toLowerCase()
                .contains('cover'),
      )
      .firstOrNull;
  final coverHref = cover?.getAttribute('href');
  final coverEntry = coverHref == null ? null : resolve(coverHref);

  return EpubMetadata(
    title: text('title'),
    author: text('creator'),
    language: text('language'),
    coverEntry: coverEntry != null && zip.entries.containsKey(coverEntry)
        ? coverEntry
        : null,
    coverMediaType: cover?.getAttribute('media-type'),
    subjects: opf
        .findAllElements('subject', namespaceUri: '*')
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .toList(),
  );
}

XmlDocument _parse(Uint8List bytes) {
  try {
    return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
  } on XmlException catch (e) {
    throw FormatException('XML 解析失败：${e.message}');
  }
}
