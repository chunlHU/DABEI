import 'dart:convert';
import 'dart:typed_data';

/// 测试用：拼出最小的 MOBI6 / KF8（AZW3）文件。
/// 正文不压缩（压缩方式 1），图片是 1×1 的 PNG。

/// 1×1 的 PNG
final tinyPng = Uint8List.fromList(
  base64.decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ),
);

List<int> _u32(int v) => [
  (v >> 24) & 255,
  (v >> 16) & 255,
  (v >> 8) & 255,
  v & 255,
];
List<int> _u16(int v) => [(v >> 8) & 255, v & 255];

/// 正着写的变长整数（最后一个字节最高位是 1）
List<int> vwi(int v) {
  final groups = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    groups.insert(0, v & 0x7F);
    v >>= 7;
  }
  groups[groups.length - 1] |= 0x80;
  return groups;
}

/// PalmDB：头 + 记录表 + 记录
Uint8List palmDb(List<List<int>> records, {String name = 'test'}) {
  final head = BytesBuilder()
    ..add(List.filled(32, 0)..setAll(0, ascii.encode(name).take(31)))
    ..add(List.filled(28, 0))
    ..add(ascii.encode('BOOKMOBI'))
    ..add(List.filled(8, 0))
    ..add(_u16(records.length));
  var offset = 78 + records.length * 8 + 2;
  for (var i = 0; i < records.length; i++) {
    head
      ..add(_u32(offset))
      ..add([0, 0, i >> 8, i & 255]);
    offset += records[i].length;
  }
  head.add([0, 0]);
  for (final r in records) {
    head.add(r);
  }
  return head.takeBytes();
}

/// 记录 0：PalmDOC 头 + MOBI 头 + EXTH + 书名
List<int> record0({
  required int textLength,
  required int textRecords,
  required int version,
  required String title,
  Map<int, List<List<int>>> exth = const {},
  int firstImage = 0xFFFFFFFF,
  int ncx = 0xFFFFFFFF,
  int fdst = 0xFFFFFFFF,
  int frag = 0xFFFFFFFF,
  int skel = 0xFFFFFFFF,
  int encryption = 0,
}) {
  const headerLength = 0x108;
  final mobi = Uint8List(16 + headerLength);
  void put32(int off, int v) => mobi.setAll(off, _u32(v));
  mobi.setAll(0, _u16(1)); // 不压缩
  put32(4, textLength);
  mobi.setAll(8, _u16(textRecords));
  mobi.setAll(10, _u16(4096));
  mobi.setAll(12, _u16(encryption));
  mobi.setAll(16, ascii.encode('MOBI'));
  put32(20, headerLength);
  put32(24, 2);
  put32(28, 65001);
  put32(36, version);
  for (var o = 0x28; o < 0x50; o += 4) {
    put32(o, 0xFFFFFFFF);
  }
  put32(0x50, firstImage);
  put32(0x6C, firstImage);
  put32(0x70, 0xFFFFFFFF);
  put32(0x74, 0);
  put32(0x80, 0x40); // 有 EXTH
  put32(0xC0, fdst);
  put32(0xC4, fdst == 0xFFFFFFFF ? 0 : 1);
  mobi.setAll(0xF2, _u16(0)); // 正文记录末尾没有附加数据
  put32(0xF4, ncx);
  put32(0xF8, frag);
  put32(0xFC, skel);
  put32(0x100, 0xFFFFFFFF);
  put32(0x104, 0xFFFFFFFF);
  final ex = BytesBuilder();
  var n = 0;
  for (final MapEntry(key: type, value: values) in exth.entries) {
    for (final v in values) {
      ex
        ..add(_u32(type))
        ..add(_u32(v.length + 8))
        ..add(v);
      n++;
    }
  }
  final exBody = ex.takeBytes();
  final exthRec = [
    ...ascii.encode('EXTH'),
    ..._u32(exBody.length + 12),
    ..._u32(n),
    ...exBody,
  ];
  final name = utf8.encode(title);
  final nameOff = mobi.length + exthRec.length;
  put32(0x54, nameOff);
  put32(0x58, name.length);
  return [...mobi, ...exthRec, ...name, 0, 0];
}

/// 正文按 4096 字节分成记录
List<List<int>> textRecords(List<int> text) => [
  for (var i = 0; i < text.length; i += 4096)
    text.sublist(i, i + 4096 > text.length ? text.length : i + 4096),
];

/// 一个索引表：头记录（带 TAGX）+ 一条数据记录 + CNCX
List<List<int>> indexRecords(
  List<(int tag, int per, int mask)> tagx,
  List<(String name, Map<int, List<int>> tags)> entries, {
  List<String> cncx = const [],
}) {
  final tagxBytes = [
    ...ascii.encode('TAGX'),
    ..._u32(12 + (tagx.length + 1) * 4),
    ..._u32(1),
    for (final (t, per, mask) in tagx) ...[t, per, mask, 0],
    0,
    0,
    0,
    1,
  ];
  const headLen = 56;
  final head = Uint8List(headLen)
    ..setAll(0, ascii.encode('INDX'))
    ..setAll(4, _u32(headLen))
    ..setAll(24, _u32(1))
    ..setAll(52, _u32(cncx.isEmpty ? 0 : 1));
  final body = BytesBuilder();
  final offsets = <int>[];
  for (final (name, tags) in entries) {
    offsets.add(headLen + body.length);
    final nb = latin1.encode(name);
    var control = 0;
    final values = <int>[];
    for (final (t, per, mask) in tagx) {
      final v = tags[t];
      if (v == null) continue;
      var shift = 0;
      while ((mask >> shift) & 1 == 0) {
        shift++;
      }
      control |= (v.length ~/ per) << shift;
      for (final x in v) {
        values.addAll(vwi(x));
      }
    }
    body
      ..addByte(nb.length)
      ..add(nb)
      ..addByte(control)
      ..add(values);
  }
  final bodyBytes = body.takeBytes();
  final idxt = headLen + bodyBytes.length;
  final data = BytesBuilder()
    ..add(
      Uint8List(headLen)
        ..setAll(0, ascii.encode('INDX'))
        ..setAll(4, _u32(headLen))
        ..setAll(20, _u32(idxt))
        ..setAll(24, _u32(entries.length)),
    )
    ..add(bodyBytes)
    ..add(ascii.encode('IDXT'));
  for (final o in offsets) {
    data.add(_u16(o));
  }
  final cncxRec = BytesBuilder();
  for (final s in cncx) {
    final b = utf8.encode(s);
    cncxRec
      ..add(vwi(b.length))
      ..add(b);
  }
  return [
    [...head, ...tagxBytes],
    data.takeBytes(),
    if (cncx.isNotEmpty) cncxRec.takeBytes(),
  ];
}

/// CNCX 里第 [i] 个字符串的偏移
int cncxOffset(List<String> cncx, int i) {
  var off = 0;
  for (var k = 0; k < i; k++) {
    final n = utf8.encode(cncx[k]).length;
    off += vwi(n).length + n;
  }
  return off;
}

/// 老格式 MOBI：一段 HTML，[images] 依次是第 1、2… 张图片
Uint8List buildMobi6({
  required String html,
  String title = '测试书',
  String? author,
  List<Uint8List> images = const [],
  int? coverIndex,
  int encryption = 0,
}) {
  final text = utf8.encode(html);
  final recs = textRecords(text);
  final firstImage = images.isEmpty ? 0xFFFFFFFF : 1 + recs.length;
  return palmDb([
    record0(
      textLength: text.length,
      textRecords: recs.length,
      version: 6,
      title: title,
      firstImage: firstImage,
      encryption: encryption,
      exth: {
        100: [if (author != null) utf8.encode(author)],
        if (coverIndex != null) 201: [_u32(coverIndex)],
        524: [ascii.encode('zh')],
      },
    ),
    ...recs,
    ...images,
  ]);
}

/// KF8（AZW3）：每个文件 = 骨架（[skeletons]，片段要插的位置写成 `{{n}}`）+ 片段。
/// 例：骨架 `<html><body>{{0}}</body></html>`，片段 0 是 `<p>正文</p>`。
/// [css] 是第 1 个文本流（`kindle:flow:0001?mime=text/css`）。
/// [toc]：（标题、片段编号、片段内偏移）
/// [rawNcx]：直接写目录索引的标签（标签 3 的标题偏移自动填）：1 绝对位置、4 层级、6 片段编号和偏移、
/// 21 上级、22 / 23 第一个 / 最后一个下级。给了它就不用 [toc]。
/// 绝对位置可以用 [kf8Position] 算。
Uint8List buildKf8({
  required List<String> skeletons,
  required List<String> fragments,
  String css = '',
  String title = 'KF8 测试书',
  String? author,
  List<Uint8List> images = const [],
  int? coverIndex,
  List<(String, int, int)> toc = const [],
  List<(String, Map<int, List<int>>)>? rawNcx,
}) {
  // 正文流：骨架 0、它的片段、骨架 1、它的片段……
  final flow0 = BytesBuilder();
  final skelEntries = <(String, Map<int, List<int>>)>[];
  final fragEntries = <(String, Map<int, List<int>>)>[];
  var fragNo = 0;
  for (var s = 0; s < skeletons.length; s++) {
    final marks = RegExp(r'\{\{(\d+)\}\}').allMatches(skeletons[s]).toList();
    final skelText = skeletons[s].replaceAll(RegExp(r'\{\{\d+\}\}'), '');
    final skelBytes = utf8.encode(skelText);
    final skelPos = flow0.length;
    flow0.add(skelBytes);
    skelEntries.add((
      'SKEL${s.toString().padLeft(10, '0')}',
      {
        1: [marks.length],
        6: [skelPos, skelBytes.length],
      },
    ));
    // 片段插入的位置（按拼好后的文件算：骨架里前面的字 + 前面已经插进去的片段）
    var shift = 0;
    for (final m in marks) {
      final before = utf8
          .encode(
            skeletons[s]
                .substring(0, m.start)
                .replaceAll(RegExp(r'\{\{\d+\}\}'), ''),
          )
          .length;
      final frag = utf8.encode(fragments[int.parse(m[1]!)]);
      final insertAt = skelPos + before + shift;
      fragEntries.add((
        '$insertAt',
        {
          2: [0],
          3: [s],
          4: [fragNo],
          6: [flow0.length - skelPos - skelBytes.length, frag.length],
        },
      ));
      flow0.add(frag);
      shift += frag.length;
      fragNo++;
    }
  }
  final flowText = flow0.takeBytes();
  final cssBytes = utf8.encode(css);
  final allText = [...flowText, ...cssBytes];
  final recs = textRecords(allText);
  // 记录排布：0 头、正文、骨架索引(2)、片段索引(2)、NCX(3)、FDST、图片
  var next = 1 + recs.length;
  final skelIdx = indexRecords([(1, 1, 0x01), (6, 2, 0x02)], skelEntries);
  final skelAt = next;
  next += skelIdx.length;
  final fragIdx = indexRecords([
    (2, 1, 0x01),
    (3, 1, 0x02),
    (4, 1, 0x04),
    (6, 2, 0x08),
  ], fragEntries);
  final fragAt = next;
  next += fragIdx.length;
  final labels = rawNcx != null
      ? [for (final r in rawNcx) r.$1]
      : [for (final t in toc) t.$1];
  final ncxIdx = rawNcx != null
      ? indexRecords(
          [
            (1, 1, 0x01),
            (3, 1, 0x02),
            (4, 1, 0x04),
            (6, 2, 0x08),
            (21, 1, 0x10),
            (22, 1, 0x20),
            (23, 1, 0x40),
          ],
          [
            for (final (i, (_, tags)) in rawNcx.indexed)
              (
                i.toString().padLeft(4, '0'),
                {
                  ...tags,
                  3: [cncxOffset(labels, i)],
                },
              ),
          ],
          cncx: labels,
        )
      : toc.isEmpty
      ? <List<int>>[]
      : indexRecords(
          [(3, 1, 0x01), (4, 1, 0x02), (6, 2, 0x04)],
          [
            for (final (i, (_, fid, off)) in toc.indexed)
              (
                i.toString().padLeft(4, '0'),
                {
                  3: [cncxOffset(labels, i)],
                  4: [0],
                  6: [fid, off],
                },
              ),
          ],
          cncx: labels,
        );
  final ncxAt = ncxIdx.isEmpty ? 0xFFFFFFFF : next;
  next += ncxIdx.length;
  final fdstAt = next;
  final fdst = [
    ...ascii.encode('FDST'),
    ..._u32(12),
    ..._u32(2),
    ..._u32(0),
    ..._u32(flowText.length),
    ..._u32(flowText.length),
    ..._u32(allText.length),
  ];
  next += 1;
  final firstImage = images.isEmpty ? 0xFFFFFFFF : next;
  return palmDb([
    record0(
      textLength: flowText.length,
      textRecords: recs.length,
      version: 8,
      title: title,
      firstImage: firstImage,
      ncx: ncxAt,
      fdst: fdstAt,
      frag: fragAt,
      skel: skelAt,
      exth: {
        100: [if (author != null) utf8.encode(author)],
        if (coverIndex != null) 201: [_u32(coverIndex)],
        524: [ascii.encode('zh')],
      },
    ),
    ...recs,
    ...skelIdx,
    ...fragIdx,
    ...ncxIdx,
    fdst,
    ...images,
  ]);
}

/// [buildKf8] 的书里，第 [skeleton] 个文件拼好后 [needle] 所在的绝对位置（目录项的标签 1）：
/// 每个文件在正文流里占一段（骨架 + 它的片段），拼好后还是这一段
int kf8Position(
  List<String> skeletons,
  List<String> fragments,
  int skeleton,
  String needle,
) {
  String assembled(int s) => skeletons[s].replaceAllMapped(
    RegExp(r'\{\{(\d+)\}\}'),
    (m) => fragments[int.parse(m[1]!)],
  );
  var start = 0;
  for (var s = 0; s < skeleton; s++) {
    start += utf8.encode(assembled(s)).length;
  }
  final text = assembled(skeleton);
  final at = text.indexOf(needle);
  if (at < 0) throw ArgumentError(needle);
  return start + utf8.encode(text.substring(0, at)).length;
}
