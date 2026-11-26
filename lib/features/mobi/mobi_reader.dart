/// MOBI / AZW3（KF8）文件的读取：PalmDB 记录、MOBI 头、EXTH 元数据、
/// 正文解压（PalmDOC、HUFF/CDIC）、索引表（INDX）。只读没有 DRM 的文件。
///
/// 按公开的格式说明自己实现（MobileRead Wiki 的 MOBI / PDB / KF8 说明），没有使用第三方代码。
library;

import 'dart:convert';
import 'dart:typed_data';

/// 读不了的原因
enum MobiProblem {
  /// 不是 MOBI / AZW3 文件
  notMobi,

  /// 有版权保护（DRM）
  drm,

  /// 文件不完整或格式不认识
  corrupt,
}

class MobiException implements Exception {
  const MobiException(this.problem, [this.detail = '']);

  final MobiProblem problem;
  final String detail;

  @override
  String toString() =>
      'MobiException(${problem.name}${detail.isEmpty ? '' : ': $detail'})';
}

/// 大端整数读取（越界时返回 0xFFFFFFFF / 0xFFFF，按"没有这一项"处理）
int u32(Uint8List b, int o) => o < 0 || o + 4 > b.length
    ? 0xFFFFFFFF
    : (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

int u16(Uint8List b, int o) =>
    o < 0 || o + 2 > b.length ? 0xFFFF : (b[o] << 8) | b[o + 1];

String ascii4(Uint8List b, int o) =>
    o < 0 || o + 4 > b.length ? '' : String.fromCharCodes(b.sublist(o, o + 4));

const none = 0xFFFFFFFF;

/// PalmDB：78 字节的头 + 记录表（每条 8 字节：偏移、属性、编号）。
class PalmDb {
  PalmDb(this.bytes) {
    if (bytes.length < 78) throw const MobiException(MobiProblem.notMobi);
    type = String.fromCharCodes(bytes.sublist(60, 68));
    final n = u16(bytes, 76);
    if (78 + n * 8 > bytes.length || n == 0) {
      throw const MobiException(MobiProblem.corrupt, 'record table');
    }
    _offsets = [for (var i = 0; i < n; i++) u32(bytes, 78 + i * 8)];
  }

  final Uint8List bytes;

  /// 类型 + 创建者，MOBI 是 "BOOKMOBI"
  late final String type;
  late final List<int> _offsets;

  int get count => _offsets.length;

  /// 第 [i] 条记录（越界返回空）
  Uint8List record(int i) {
    if (i < 0 || i >= _offsets.length) return Uint8List(0);
    final start = _offsets[i];
    final end = i + 1 < _offsets.length ? _offsets[i + 1] : bytes.length;
    if (start > end || end > bytes.length) return Uint8List(0);
    return Uint8List.sublistView(bytes, start, end);
  }
}

/// 一组 EXTH 元数据
class Exth {
  Exth(this.records);

  final Map<int, List<Uint8List>> records;

  String? text(int type, {Encoding codec = utf8}) {
    final v = records[type];
    if (v == null || v.isEmpty) return null;
    final s = _decode(v.first, codec).trim();
    return s.isEmpty ? null : s;
  }

  List<String> texts(int type, {Encoding codec = utf8}) => [
    for (final v in records[type] ?? const <Uint8List>[])
      if (_decode(v, codec).trim() case final s when s.isNotEmpty) s,
  ];

  int? number(int type) {
    final v = records[type];
    if (v == null || v.isEmpty || v.first.length < 4) return null;
    return u32(v.first, 0);
  }

  static Exth parse(Uint8List rec, int at) {
    final out = <int, List<Uint8List>>{};
    if (ascii4(rec, at) != 'EXTH') return Exth(out);
    final count = u32(rec, at + 8);
    var pos = at + 12;
    for (var i = 0; i < count && pos + 8 <= rec.length; i++) {
      final type = u32(rec, pos);
      final len = u32(rec, pos + 4);
      if (len < 8 || pos + len > rec.length) break;
      (out[type] ??= []).add(Uint8List.sublistView(rec, pos + 8, pos + len));
      pos += len;
    }
    return Exth(out);
  }
}

String _decode(Uint8List b, Encoding codec) =>
    codec == utf8 ? utf8.decode(b, allowMalformed: true) : codec.decode(b);

/// 记录 0 里的 PalmDOC 头 + MOBI 头 + EXTH。KF8 部分的头也是这个结构（在合订文件里位于 [base] 记录）。
class MobiHeader {
  MobiHeader._(this.base, Uint8List r) {
    compression = u16(r, 0);
    textLength = u32(r, 4);
    textRecords = u16(r, 8);
    encryption = u16(r, 12);
    if (ascii4(r, 16) != 'MOBI') {
      // 只有 PalmDOC 头的老文件（没有 MOBI 头）
      headerLength = 0;
      return;
    }
    headerLength = u32(r, 20);
    int field(int off, {int width = 4}) {
      if (off + width > 16 + headerLength) return none;
      return width == 4 ? u32(r, off) : u16(r, off);
    }

    encoding = field(28);
    version = field(36);
    firstNonBook = field(0x50);
    final nameOff = field(0x54), nameLen = field(0x58);
    firstImage = field(0x6C);
    huffOffset = field(0x70);
    huffCount = field(0x74);
    final exthFlags = field(0x80);
    extraFlags = headerLength >= 0xE4 ? field(0xF2, width: 2) : 0;
    if (extraFlags == 0xFFFF) extraFlags = 0;
    ncxIndex = field(0xF4);
    fdstIndex = version >= 8 ? field(0xC0) : none;
    fragIndex = version >= 8 ? field(0xF8) : none;
    skelIndex = version >= 8 ? field(0xFC) : none;
    exth = (exthFlags != none && exthFlags & 0x40 != 0)
        ? Exth.parse(r, 16 + headerLength)
        : Exth({});
    final codec = this.codec;
    if (nameOff != none && nameLen != none && nameOff + nameLen <= r.length) {
      fullName = _decode(
        Uint8List.sublistView(r, nameOff, nameOff + nameLen),
        codec,
      ).trim();
    }
  }

  /// 这个头在第几条记录（独立的 AZW3 和老 MOBI 是 0，合订文件里 KF8 部分是 EXTH 121 指的位置）
  final int base;
  late final int compression;
  late final int textLength;
  late final int textRecords;
  late final int encryption;
  late final int headerLength;
  int encoding = 1252;
  int version = 0;
  int firstNonBook = none;
  int firstImage = none;
  int huffOffset = none;
  int huffCount = none;
  int extraFlags = 0;
  int ncxIndex = none;
  int fdstIndex = none;
  int fragIndex = none;
  int skelIndex = none;
  Exth exth = Exth({});
  String fullName = '';

  bool get isKf8 => version >= 8;

  Encoding get codec => encoding == 65001 ? utf8 : cp1252;

  /// 记录编号换成绝对编号（KF8 部分的编号从它自己的记录 0 算）
  int abs(int i) => i == none ? none : base + i;

  static MobiHeader read(PalmDb db, int base) =>
      MobiHeader._(base, db.record(base));
}

/// 一本 MOBI 文件：老格式（MOBI6）的头，以及有 KF8 时 KF8 部分的头。
class MobiFile {
  MobiFile._(this.db, this.mobi6, this.kf8);

  final PalmDb db;
  final MobiHeader mobi6;
  final MobiHeader? kf8;

  /// 正文解压后最多多少字节（正常的书远小于这个数）
  static const maxTextBytes = 512 << 20;

  /// 用来读正文的头：有 KF8 用 KF8（排版更完整），否则用 MOBI6
  MobiHeader get main => kf8 ?? mobi6;

  static MobiFile open(Uint8List bytes) {
    // KFX（亚马逊的新格式）和 Topaz 不是 PalmDB
    if (bytes.length >= 4 && ascii4(bytes, 0) == 'CONT') {
      throw const MobiException(MobiProblem.notMobi, 'kfx');
    }
    if (bytes.length >= 4 && ascii4(bytes, 0) == 'TPZ0') {
      throw const MobiException(MobiProblem.notMobi, 'topaz');
    }
    final db = PalmDb(bytes);
    if (db.type != 'BOOKMOBI' && db.type != 'TEXtREAd') {
      throw const MobiException(MobiProblem.notMobi);
    }
    final first = MobiHeader.read(db, 0);
    if (first.encryption != 0) throw const MobiException(MobiProblem.drm);
    MobiHeader? kf8;
    if (first.isKf8) {
      kf8 = first;
    } else {
      // 合订文件：EXTH 121 是 KF8 部分记录 0 的编号（前一条是 "BOUNDARY"）
      final b = first.exth.number(121);
      if (b != null && b != none && b > 0 && b < db.count) {
        final h = MobiHeader.read(db, b);
        if (h.isKf8 && h.encryption == 0) kf8 = h;
      }
    }
    return MobiFile._(db, first, kf8);
  }

  /// 正文记录解压后的全部字节。[cut]：截到头里写的正文长度（老格式用；KF8 的样式表等
  /// 排在正文长度后面，不能截）。
  Uint8List rawText(MobiHeader h, {bool cut = false}) {
    final out = BytesBuilder(copy: false);
    final huff = h.compression == 17480 ? _Huffcdic(db, h) : null;
    if (h.compression != 1 && h.compression != 2 && huff == null) {
      throw MobiException(MobiProblem.corrupt, 'compression ${h.compression}');
    }
    for (var i = 1; i <= h.textRecords; i++) {
      // 解压出来的正文太大（坏文件）：当成坏文件，不把内存撑爆
      if (out.length > maxTextBytes) {
        throw const MobiException(MobiProblem.corrupt, 'text too large');
      }
      final rec = db.record(h.base + i);
      final data = Uint8List.sublistView(
        rec,
        0,
        rec.length - trailingSize(rec, h.extraFlags),
      );
      out.add(switch (h.compression) {
        1 => data,
        2 => palmDocDecompress(data),
        _ => huff!.unpack(data),
      });
    }
    final all = out.takeBytes();
    return cut && h.textLength > 0 && h.textLength < all.length
        ? Uint8List.sublistView(all, 0, h.textLength)
        : all;
  }
}

/// 每条正文记录末尾可能带着附加数据（多字节字符的续接、索引信息），解压前要去掉。
/// 返回要去掉的字节数。[flags] 是 MOBI 头里的 extra data flags。
int trailingSize(Uint8List rec, int flags) {
  var end = rec.length;
  // 第 1–15 位每一位一段：末尾是"倒着写"的变长整数（这一段的总长度，含长度本身）
  for (var bit = 15; bit >= 1; bit--) {
    if (flags & (1 << bit) == 0) continue;
    var size = 0;
    final from = end - 4 < 0 ? 0 : end - 4;
    for (var i = from; i < end; i++) {
      final v = rec[i];
      if (v & 0x80 != 0) size = 0;
      size = (size << 7) | (v & 0x7F);
    }
    if (size <= 0 || size > end) break;
    end -= size;
  }
  // 第 0 位：多字节字符跨记录，最后一个字节的低 2 位 + 1
  if (flags & 1 != 0 && end > 0) {
    end -= (rec[end - 1] & 3) + 1;
  }
  return end < 0 ? rec.length : rec.length - end;
}

/// PalmDOC 压缩（LZ77 的变种）解压
Uint8List palmDocDecompress(Uint8List src) {
  // 每个输入字节最多变成 5 个（两字节的回指最多 10 个）
  final out = Uint8List(src.length * 6 + 16);
  var o = 0, i = 0;
  while (i < src.length) {
    final c = src[i++];
    if (c >= 1 && c <= 8) {
      // 接下来 c 个字节原样
      for (var k = 0; k < c && i < src.length; k++) {
        out[o++] = src[i++];
      }
    } else if (c < 0x80) {
      out[o++] = c;
    } else if (c >= 0xC0) {
      // 空格 + 一个字符
      out[o++] = 0x20;
      out[o++] = c ^ 0x80;
    } else {
      if (i >= src.length) break;
      final pair = ((c << 8) | src[i++]) & 0x3FFF;
      final dist = pair >> 3, len = (pair & 7) + 3;
      if (dist == 0 || dist > o) continue;
      for (var k = 0; k < len; k++) {
        out[o] = out[o - dist];
        o++;
      }
    }
  }
  return Uint8List.sublistView(out, 0, o);
}

/// HUFF/CDIC 压缩（亚马逊早期的高压缩率格式）解压：
/// HUFF 记录里是按码长查表的两张表，CDIC 记录里是"短语"字典（短语本身可能也是压缩的）。
class _Huffcdic {
  _Huffcdic(PalmDb db, MobiHeader h) {
    if (h.huffOffset == none || h.huffCount == none || h.huffCount < 2) {
      throw const MobiException(MobiProblem.corrupt, 'huff');
    }
    final huff = db.record(h.abs(h.huffOffset));
    if (ascii4(huff, 0) != 'HUFF') {
      throw const MobiException(MobiProblem.corrupt, 'huff header');
    }
    final t1 = u32(huff, 8), t2 = u32(huff, 12);
    for (var i = 0; i < 256; i++) {
      final v = u32(huff, t1 + i * 4);
      final len = v & 0x1F;
      _codeLen[i] = len;
      _term[i] = v & 0x80 != 0;
      _max1[i] = len == 0 ? 0 : (((v >>> 8) + 1) << (32 - len)) - 1;
    }
    for (var len = 1; len <= 32; len++) {
      final lo = u32(huff, t2 + (len - 1) * 8);
      final hi = u32(huff, t2 + (len - 1) * 8 + 4);
      _minCode[len] = lo << (32 - len);
      _maxCode[len] = ((hi + 1) << (32 - len)) - 1;
    }
    for (var k = 1; k < h.huffCount; k++) {
      final cdic = db.record(h.abs(h.huffOffset) + k);
      if (ascii4(cdic, 0) != 'CDIC') continue;
      final phrases = u32(cdic, 8), bits = u32(cdic, 12);
      final n = [
        1 << bits,
        phrases - _dict.length,
      ].reduce((a, b) => a < b ? a : b);
      for (var j = 0; j < n; j++) {
        final off = u16(cdic, 16 + j * 2);
        final blen = u16(cdic, 16 + off);
        final start = 18 + off, end = start + (blen & 0x7FFF);
        if (end > cdic.length) {
          _dict.add((Uint8List(0), true));
          continue;
        }
        _dict.add((
          Uint8List.sublistView(cdic, start, end),
          blen & 0x8000 != 0,
        ));
      }
    }
  }

  final _codeLen = List<int>.filled(256, 0);
  final _term = List<bool>.filled(256, false);
  final _max1 = List<int>.filled(256, 0);
  final _minCode = List<int>.filled(33, 0);
  final _maxCode = List<int>.filled(33, 0);

  /// (短语, 已经是解压好的)
  final _dict = <(Uint8List, bool)>[];
  int _depth = 0;

  Uint8List unpack(Uint8List data) {
    if (++_depth > 32) {
      _depth--;
      throw const MobiException(MobiProblem.corrupt, 'huff depth');
    }
    final out = BytesBuilder(copy: false);
    final padded = Uint8List(data.length + 8)..setAll(0, data);
    var bitsLeft = data.length * 8;
    var pos = 0;
    int read64(int p) {
      var v = 0;
      for (var k = 0; k < 8; k++) {
        v = (v << 8) | padded[p + k];
      }
      return v;
    }

    var x = read64(0);
    var n = 32;
    while (true) {
      if (n <= 0) {
        pos += 4;
        if (pos + 8 > padded.length) break;
        x = read64(pos);
        n += 32;
      }
      final code = (x >>> n) & 0xFFFFFFFF;
      final top = code >>> 24;
      var len = _codeLen[top];
      var max = _max1[top];
      if (len == 0) break;
      if (!_term[top]) {
        while (len < 32 && code < _minCode[len]) {
          len++;
        }
        max = _maxCode[len];
      }
      n -= len;
      bitsLeft -= len;
      if (bitsLeft < 0) break;
      final r = (max - code) >>> (32 - len);
      if (r < 0 || r >= _dict.length) break;
      var (phrase, done) = _dict[r];
      if (!done) {
        phrase = unpack(phrase);
        _dict[r] = (phrase, true);
      }
      out.add(phrase);
    }
    _depth--;
    return out.takeBytes();
  }
}

/// 索引表（INDX）里的一项：名字和各个标签的值
class IndexEntry {
  const IndexEntry(this.name, this.tags);

  final String name;
  final Map<int, List<int>> tags;

  int? tag(int t, [int i = 0]) {
    final v = tags[t];
    return v == null || v.length <= i ? null : v[i];
  }
}

/// 读一个索引表（[first] 是它的头记录的绝对编号）。CNCX 里的字符串放进 [cncx]（按偏移取）。
List<IndexEntry> readIndex(
  PalmDb db,
  int first, {
  Map<int, String>? cncx,
  Encoding codec = utf8,
}) {
  final head = db.record(first);
  if (ascii4(head, 0) != 'INDX') return const [];
  final headLen = u32(head, 4);
  final records = u32(head, 24);
  final cncxCount = u32(head, 52);
  // TAGX：每个标签一行（标签号、每项几个值、掩码、结束标记）
  final tagx = headLen;
  if (ascii4(head, tagx) != 'TAGX') return const [];
  final tagxLen = u32(head, tagx + 4);
  final controlBytes = u32(head, tagx + 8);
  final table = <(int, int, int, int)>[];
  for (
    var p = tagx + 12;
    p + 4 <= tagx + tagxLen && p + 4 <= head.length;
    p += 4
  ) {
    table.add((head[p], head[p + 1], head[p + 2], head[p + 3]));
  }
  if (cncx != null && cncxCount != none) {
    for (var k = 0; k < cncxCount; k++) {
      final rec = db.record(first + records + 1 + k);
      var p = 0;
      while (p < rec.length) {
        final (used, len) = readVwi(rec, p);
        if (used == 0 || p + used + len > rec.length) break;
        cncx[k * 0x10000 + p] = _decode(
          Uint8List.sublistView(rec, p + used, p + used + len),
          codec,
        );
        p += used + len;
      }
    }
  }
  final out = <IndexEntry>[];
  for (var r = 1; r <= records && r < 4096; r++) {
    final rec = db.record(first + r);
    if (ascii4(rec, 0) != 'INDX') continue;
    final idxt = u32(rec, 20);
    final count = u32(rec, 24);
    if (ascii4(rec, idxt) != 'IDXT') continue;
    final offsets = [
      for (var j = 0; j < count; j++) u16(rec, idxt + 4 + j * 2),
    ];
    for (var j = 0; j < offsets.length; j++) {
      final start = offsets[j];
      final end = j + 1 < offsets.length ? offsets[j + 1] : idxt;
      if (start >= end || end > rec.length) continue;
      final nameLen = rec[start];
      final name = latin1.decode(
        Uint8List.sublistView(rec, start + 1, start + 1 + nameLen),
      );
      final tags = _readTags(
        rec,
        start + 1 + nameLen,
        end,
        controlBytes,
        table,
      );
      out.add(IndexEntry(name, tags));
    }
  }
  return out;
}

Map<int, List<int>> _readTags(
  Uint8List rec,
  int start,
  int end,
  int controlCount,
  List<(int, int, int, int)> table,
) {
  if (start + controlCount > end) return const {};
  final control = rec.sublist(start, start + controlCount);
  var pos = start + controlCount;
  var ci = 0;
  // 先按控制字节算出每个标签有几组值（或者占多少字节）
  final plan = <(int tag, int per, int? count, int? bytes)>[];
  for (final (tag, per, mask, endFlag) in table) {
    if (endFlag == 1) {
      ci++;
      continue;
    }
    if (ci >= control.length) break;
    var value = control[ci] & mask;
    if (value == 0) continue;
    if (value == mask) {
      if (_bits(mask) > 1) {
        final (used, n) = readVwi(rec, pos);
        pos += used;
        plan.add((tag, per, null, n));
      } else {
        plan.add((tag, per, 1, null));
      }
    } else {
      var m = mask;
      while (m & 1 == 0) {
        m >>= 1;
        value >>= 1;
      }
      plan.add((tag, per, value, null));
    }
  }
  final out = <int, List<int>>{};
  for (final (tag, per, count, bytes) in plan) {
    final values = <int>[];
    if (count != null) {
      for (var k = 0; k < count * per && pos < end; k++) {
        final (used, v) = readVwi(rec, pos);
        pos += used;
        values.add(v);
      }
    } else {
      var used = 0;
      while (used < bytes! && pos < end) {
        final (u, v) = readVwi(rec, pos);
        pos += u;
        used += u;
        values.add(v);
      }
    }
    out[tag] = values;
  }
  return out;
}

int _bits(int v) {
  var n = 0;
  for (; v != 0; v >>= 1) {
    n += v & 1;
  }
  return n;
}

/// 正着写的变长整数（每字节 7 位，最后一个字节最高位是 1）。返回（用了几个字节，值）。
(int, int) readVwi(Uint8List b, int pos) {
  var value = 0, used = 0;
  while (pos + used < b.length) {
    final v = b[pos + used];
    used++;
    value = (value << 7) | (v & 0x7F);
    if (v & 0x80 != 0) return (used, value);
    if (used > 5) break;
  }
  return (used, value);
}

/// Windows-1252（老 MOBI 默认编码）：和 latin1 只差 0x80–0x9F 这一段（弯引号、破折号等）
const cp1252 = _Cp1252Codec();

class _Cp1252Codec extends Encoding {
  const _Cp1252Codec();

  static const _high = [
    0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD,
    0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178,
  ];

  @override
  String get name => 'windows-1252';

  @override
  Converter<List<int>, String> get decoder => const _Cp1252Decoder();

  @override
  Converter<String, List<int>> get encoder => latin1.encoder;

  static String decodeBytes(List<int> b) {
    final out = StringBuffer();
    for (final c in b) {
      out.writeCharCode(c >= 0x80 && c < 0xA0 ? _high[c - 0x80] : c);
    }
    return out.toString();
  }
}

class _Cp1252Decoder extends Converter<List<int>, String> {
  const _Cp1252Decoder();

  @override
  String convert(List<int> input) => _Cp1252Codec.decodeBytes(input);
}

/// "kindle:embed:XXXX" 等里面的 32 进制数（0–9、A–V）
int? base32(String s) {
  var v = 0;
  for (final c in s.toUpperCase().codeUnits) {
    final d = c >= 0x30 && c <= 0x39
        ? c - 0x30
        : c >= 0x41 && c <= 0x56
        ? c - 0x41 + 10
        : -1;
    if (d < 0) return null;
    v = v * 32 + d;
  }
  return v;
}
