import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 4×3 像素的 PNG（能真正解码）
final tinyPng = base64.decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAEklEQVR4nGM4UWH0HxkzEBQAAOkpHU1j0b3nAAAAAElFTkSuQmCC',
);

/// 只有文件头的 PNG：用来测尺寸（[imageSizeOf] 只读 IHDR）
Uint8List pngHeader(int w, int h) {
  final b = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add([0, 0, 0, 13])
    ..add(ascii.encode('IHDR'));
  final d = ByteData(8)
    ..setUint32(0, w)
    ..setUint32(4, h);
  b
    ..add(d.buffer.asUint8List())
    ..add([8, 6, 0, 0, 0, 0, 0, 0, 0]);
  return b.toBytes();
}

/// 拼一个最简单的 zip（不压缩），测试 EPUB 用。[badMethod] 里的条目标成不支持的压缩方式（模拟损坏）。
Uint8List buildZip(
  Map<String, List<int>> files, {
  Set<String> badMethod = const {},
  Set<String> deflated = const {},
}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var count = 0;
  for (final MapEntry(key: name, value: raw) in files.entries) {
    final nameBytes = utf8.encode(name);
    final deflate = deflated.contains(name);
    final data = deflate ? ZLibEncoder(raw: true).convert(raw) : raw;
    final method = badMethod.contains(name) ? 99 : (deflate ? 8 : 0);
    final offset = out.length;
    final local = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(8, method, Endian.little) // 0 不压缩，8 deflate
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, raw.length, Endian.little)
      ..setUint16(26, nameBytes.length, Endian.little);
    out
      ..add(local.buffer.asUint8List())
      ..add(nameBytes)
      ..add(data);
    final cd = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(10, method, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, raw.length, Endian.little)
      ..setUint16(28, nameBytes.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    central
      ..add(cd.buffer.asUint8List())
      ..add(nameBytes);
    count++;
  }
  final cdOffset = out.length;
  final cdBytes = central.toBytes();
  out.add(cdBytes);
  final eocd = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, count, Endian.little)
    ..setUint16(10, count, Endian.little)
    ..setUint32(12, cdBytes.length, Endian.little)
    ..setUint32(16, cdOffset, Endian.little);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

/// 拼一本 EPUB 3：[chapters] 是 `文件名 → body 内容`，按顺序进 spine；[toc] 是 `(标题, href)`。
Uint8List buildEpub({
  required Map<String, String> chapters,
  List<(String, String)> toc = const [],
  Map<String, List<int>> extra = const {},
  String css = '',
  String title = '测试书',
  Set<String> broken = const {},
}) {
  String xhtml(String body) =>
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title>'
      '<link rel="stylesheet" type="text/css" href="../style.css"/></head>'
      '<body>$body</body></html>';
  final names = chapters.keys.toList();
  final opf =
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>$title</dc:title></metadata>'
      '<manifest>'
      '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
      '${[for (var i = 0; i < names.length; i++) '<item id="c$i" href="text/${names[i]}" media-type="application/xhtml+xml"/>'].join()}'
      '</manifest><spine>'
      '${[for (var i = 0; i < names.length; i++) '<itemref idref="c$i"/>'].join()}'
      '</spine></package>';
  final nav =
      '<?xml version="1.0" encoding="utf-8"?>\n'
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>'
      '<nav epub:type="toc"><ol>'
      '${[for (final (t, h) in toc) '<li><a href="$h">$t</a></li>'].join()}'
      '</ol></nav></body></html>';
  return buildZip(
    {
      'mimetype': ascii.encode('application/epub+zip'),
      'META-INF/container.xml': utf8.encode(
        '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
      ),
      'OEBPS/content.opf': utf8.encode(opf),
      'OEBPS/nav.xhtml': utf8.encode(nav),
      'OEBPS/style.css': utf8.encode(css),
      for (final MapEntry(key: n, value: body) in chapters.entries)
        'OEBPS/text/$n': utf8.encode(xhtml(body)),
      for (final MapEntry(key: n, value: data) in extra.entries)
        'OEBPS/$n': data,
    },
    badMethod: {for (final n in broken) 'OEBPS/text/$n'},
  );
}

/// 把 EPUB 写进临时目录，返回路径。
String writeTempEpub(Uint8List bytes, {String name = 'book.epub'}) {
  final dir = Directory.systemTemp.createTempSync('dabei_epub_');
  final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
  return f.path;
}
