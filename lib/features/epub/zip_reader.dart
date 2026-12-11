import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../app/zip_writer.dart';
import '../txt/codec/decoders.dart' show Gb18030Decoder;
import '../txt/codec/encoding_detector.dart' show isValidUtf8;

/// zip 中的一个文件条目。
class ZipEntry {
  const ZipEntry({
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.localHeaderOffset,
    this.crc,
    this.encrypted = false,
  });

  final String name;

  /// 加了密码的条目（读不出来）
  final bool encrypted;

  /// 目录里记的 CRC-32（解压到文件时用来检查有没有损坏）
  final int? crc;

  /// 0 = 不压缩，8 = deflate
  final int method;
  final int compressedSize;
  final int size;
  final int localHeaderOffset;
}

/// 只读 zip 中央目录的 EPUB 读取器。
///
/// 打开时只读文件末尾的目录（几 KB），不解压整本书；
/// 每次只按需读出一个条目，100 MB 以上的 EPUB 内存也可控。
class ZipReader {
  ZipReader._(this._raf, this.entries);

  /// 一个条目解压后最大多少：坏掉或恶意的文件
  /// "压缩 1 MB、解压出几个 GB"时直接判定为坏文件，不会把内存撑爆。章节、图片远小于这个数。
  static const maxEntryBytes = 64 << 20;

  /// 中央目录（文件清单）最大多少：16 MB 能放十几万个条目，正常的书远小于这个数
  static const maxDirectoryBytes = 16 << 20;

  final RandomAccessFile _raf;
  final Map<String, ZipEntry> entries;

  static Future<ZipReader> open(String path) async {
    final raf = await File(path).open();
    try {
      final entries = _readCentralDirectory(raf);
      return ZipReader._(raf, entries);
    } catch (_) {
      await raf.close();
      rethrow;
    }
  }

  /// 同步打开（在后台 isolate 里用，例如从备份恢复）
  static ZipReader openSync(String path) {
    final raf = File(path).openSync();
    try {
      return ZipReader._(raf, _readCentralDirectory(raf));
    } catch (_) {
      raf.closeSync();
      rethrow;
    }
  }

  /// 把一个条目边读边写到文件 [dest]（备份里的数据库、录音可能很大，不整个读进内存）。
  /// 解压后超过 [maxBytes] 或 CRC 对不上时报 [FormatException]（文件由调用方删除）。
  void extractTo(String name, String dest, {int maxBytes = 0xFFFFFFFF}) {
    final e = entries[name];
    if (e == null) throw FormatException('zip 里没有 $name');
    if (e.encrypted) throw const FormatException('zip 条目有密码');
    if (e.size > maxBytes) throw const FormatException('zip 条目过大');
    _raf.setPositionSync(e.localHeaderOffset);
    final h = ByteData.sublistView(_raf.readSync(30));
    if (h.lengthInBytes < 30 || h.getUint32(0, Endian.little) != 0x04034b50) {
      throw const FormatException('zip 本地文件头损坏');
    }
    _raf.setPositionSync(
      e.localHeaderOffset +
          30 +
          h.getUint16(26, Endian.little) +
          h.getUint16(28, Endian.little),
    );
    final out = _FileSink(File(dest).openSync(mode: FileMode.write), maxBytes);
    try {
      var left = e.compressedSize;
      final inflater = switch (e.method) {
        0 => null,
        8 => ZLibDecoder(raw: true).startChunkedConversion(out),
        _ => throw FormatException('不支持的 zip 压缩方式：${e.method}'),
      };
      while (left > 0) {
        final chunk = _raf.readSync(left < 65536 ? left : 65536);
        if (chunk.isEmpty) throw const FormatException('zip 条目不完整');
        left -= chunk.length;
        if (inflater == null) {
          out.add(chunk);
        } else {
          inflater.add(chunk);
        }
      }
      inflater?.close();
      if (out.size != e.size) throw const FormatException('zip 条目大小不对');
      if (e.crc != null && out.crc.value != e.crc) {
        throw const FormatException('zip 条目损坏（CRC 不对）');
      }
    } finally {
      out.close();
    }
  }

  void closeSync() => _raf.closeSync();

  /// 读取并解压一个条目；不存在时返回 null。
  ///
  /// 用同步读取：单个条目通常只有几 KB 到 1 MB，并且避免多个请求并发
  /// 操作同一个文件句柄。
  Uint8List? read(String name) {
    final e = entries[name];
    if (e == null) return null;
    if (e.encrypted) throw const FormatException('zip 条目有密码');
    _raf.setPositionSync(e.localHeaderOffset);
    final header = _raf.readSync(30);
    final h = ByteData.sublistView(header);
    if (h.getUint32(0, Endian.little) != 0x04034b50) {
      throw const FormatException('zip 本地文件头损坏');
    }
    final nameLen = h.getUint16(26, Endian.little);
    final extraLen = h.getUint16(28, Endian.little);
    _raf.setPositionSync(e.localHeaderOffset + 30 + nameLen + extraLen);
    if (e.size > maxEntryBytes || e.compressedSize > maxEntryBytes) {
      throw const FormatException('zip 条目过大');
    }
    final data = _raf.readSync(e.compressedSize);
    switch (e.method) {
      case 0:
        return data;
      case 8:
        // 分块解压并数着：文件里写的大小可能是假的，超过上限就停
        final out = _Collect(limit: maxEntryBytes);
        final inflater = ZLibDecoder(raw: true).startChunkedConversion(out);
        for (var i = 0; i < data.length; i += 65536) {
          inflater.add(
            Uint8List.sublistView(
              data,
              i,
              i + 65536 < data.length ? i + 65536 : data.length,
            ),
          );
        }
        inflater.close();
        return out.bytes();
      default:
        throw FormatException('不支持的 zip 压缩方式：${e.method}');
    }
  }

  /// 只读出条目开头至少 [maxBytes] 字节（解压后）；读取图片尺寸只需要文件头，不用把整张图读出来解压。
  /// 条目比 [maxBytes] 小时返回整个条目；不存在时返回 null。
  Uint8List? readPrefix(String name, int maxBytes) {
    final e = entries[name];
    if (e == null) return null;
    if (e.size <= maxBytes) return read(name);
    _raf.setPositionSync(e.localHeaderOffset);
    final h = ByteData.sublistView(_raf.readSync(30));
    if (h.getUint32(0, Endian.little) != 0x04034b50) {
      throw const FormatException('zip 本地文件头损坏');
    }
    _raf.setPositionSync(
      e.localHeaderOffset +
          30 +
          h.getUint16(26, Endian.little) +
          h.getUint16(28, Endian.little),
    );
    switch (e.method) {
      case 0:
        return _raf.readSync(maxBytes);
      case 8:
        // 分块解压，够了就停
        final out = _Collect();
        final inflater = ZLibDecoder(raw: true).startChunkedConversion(out);
        var left = e.compressedSize;
        while (left > 0 && out.length < maxBytes) {
          final chunk = _raf.readSync(left < 16384 ? left : 16384);
          if (chunk.isEmpty) break;
          left -= chunk.length;
          inflater.add(chunk);
        }
        try {
          inflater.close();
        } on FormatException {
          // 没解压完就停下，正常
        }
        return out.bytes();
      default:
        throw FormatException('不支持的 zip 压缩方式：${e.method}');
    }
  }

  Future<void> close() => _raf.close();

  static Map<String, ZipEntry> _readCentralDirectory(RandomAccessFile raf) {
    final length = raf.lengthSync();
    // EOCD 在文件末尾，最多带 65535 字节注释
    final tailLen = length < 65557 ? length : 65557;
    raf.setPositionSync(length - tailLen);
    final tail = raf.readSync(tailLen);
    final td = ByteData.sublistView(tail);
    var eocd = -1;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (td.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const FormatException('不是有效的 zip / EPUB 文件');
    int count = td.getUint16(eocd + 10, Endian.little);
    int cdSize = td.getUint32(eocd + 12, Endian.little);
    int cdOffset = td.getUint32(eocd + 16, Endian.little);
    if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
      // ZIP64（条目超过 65535 个或文件超过 4 GB，几本大 PDF 打成一个包就可能）：
      // EOCD 前面 20 字节是 ZIP64 定位记录，指向真正的目录信息
      final z = _zip64Directory(raf, length - tailLen + eocd);
      if (z == null) throw const FormatException('不是有效的 zip 文件');
      (count, cdSize, cdOffset) = z;
    }

    if (cdSize > maxDirectoryBytes || cdOffset + cdSize > length) {
      throw const FormatException('不是有效的 zip / EPUB 文件');
    }
    raf.setPositionSync(cdOffset);
    final cd = raf.readSync(cdSize);
    final d = ByteData.sublistView(cd);
    final entries = <String, ZipEntry>{};
    var p = 0;
    for (var k = 0; k < count && p + 46 <= cd.length; k++) {
      if (d.getUint32(p, Endian.little) != 0x02014b50) break;
      final flags = d.getUint16(p + 8, Endian.little);
      final method = d.getUint16(p + 10, Endian.little);
      final crc = d.getUint32(p + 16, Endian.little);
      int compSize = d.getUint32(p + 20, Endian.little);
      int size = d.getUint32(p + 24, Endian.little);
      final nameLen = d.getUint16(p + 28, Endian.little);
      final extraLen = d.getUint16(p + 30, Endian.little);
      final commentLen = d.getUint16(p + 32, Endian.little);
      int localOffset = d.getUint32(p + 42, Endian.little);
      if (p + 46 + nameLen + extraLen > cd.length) break;
      final raw = Uint8List.sublistView(cd, p + 46, p + 46 + nameLen);
      final extra = Uint8List.sublistView(
        cd,
        p + 46 + nameLen,
        p + 46 + nameLen + extraLen,
      );
      String? unicodeName;
      for (final (id, body) in _extraFields(extra)) {
        final b = ByteData.sublistView(body);
        if (id == 0x0001) {
          // ZIP64 扩展信息：只放 32 位字段写成 0xFFFFFFFF 的那几个，按固定的先后
          var at = 0;
          int next() {
            final v = at + 8 <= body.length
                ? b.getUint64(at, Endian.little)
                : -1;
            at += 8;
            return v;
          }

          if (size == 0xFFFFFFFF) size = next();
          if (compSize == 0xFFFFFFFF) compSize = next();
          if (localOffset == 0xFFFFFFFF) localOffset = next();
        } else if (id == 0x7075 && body.length > 5 && body[0] == 1) {
          // Info-ZIP 的 Unicode 文件名（版本 1、原文件名的 CRC、UTF-8 文件名）
          final c = Crc32()..add(raw);
          if (b.getUint32(1, Endian.little) == c.value) {
            unicodeName = utf8.decode(
              Uint8List.sublistView(body, 5),
              allowMalformed: true,
            );
          }
        }
      }
      if (size < 0 || compSize < 0 || localOffset < 0) {
        throw const FormatException('zip 目录损坏');
      }
      final name =
          unicodeName ?? decodeZipName(raw, utf8Flag: flags & 0x800 != 0);
      if (!name.endsWith('/')) {
        entries[name] = ZipEntry(
          name: name,
          method: method,
          compressedSize: compSize,
          size: size,
          localHeaderOffset: localOffset,
          crc: crc,
          encrypted: flags & 1 != 0,
        );
      }
      p += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
  }

  /// ZIP64 的（条目数、目录大小、目录位置）；[eocdAt] 是普通 EOCD 在文件里的位置
  static (int, int, int)? _zip64Directory(RandomAccessFile raf, int eocdAt) {
    if (eocdAt < 20) return null;
    raf.setPositionSync(eocdAt - 20);
    final loc = ByteData.sublistView(raf.readSync(20));
    if (loc.lengthInBytes < 20 ||
        loc.getUint32(0, Endian.little) != 0x07064b50) {
      return null;
    }
    final at = loc.getUint64(8, Endian.little);
    if (at < 0 || at + 56 > eocdAt) return null;
    raf.setPositionSync(at);
    final r = ByteData.sublistView(raf.readSync(56));
    if (r.lengthInBytes < 56 || r.getUint32(0, Endian.little) != 0x06064b50) {
      return null;
    }
    final count = r.getUint64(32, Endian.little);
    final size = r.getUint64(40, Endian.little);
    final offset = r.getUint64(48, Endian.little);
    if (count < 0 || size < 0 || offset < 0) return null;
    return (count, size, offset);
  }

  /// 扩展字段：（编号、内容）
  static Iterable<(int, Uint8List)> _extraFields(Uint8List extra) sync* {
    final b = ByteData.sublistView(extra);
    var i = 0;
    while (i + 4 <= extra.length) {
      final id = b.getUint16(i, Endian.little);
      final len = b.getUint16(i + 2, Endian.little);
      if (i + 4 + len > extra.length) return;
      yield (id, Uint8List.sublistView(extra, i + 4, i + 4 + len));
      i += 4 + len;
    }
  }
}

/// zip 里的文件名：标了 UTF-8 的按 UTF-8；没标的，本身是合法 UTF-8 就按 UTF-8
/// （很多压缩软件用 UTF-8 却不标），否则按 GBK / GB18030——中文 Windows 自带的压缩、
/// 早期的 WinRAR / 好压默认都用系统代码页写文件名，不转的话解出来全是乱码。
String decodeZipName(Uint8List raw, {required bool utf8Flag}) {
  if (utf8Flag || isValidUtf8(raw)) {
    return utf8.decode(raw, allowMalformed: true);
  }
  return Gb18030Decoder.instance.convert(raw, 0, raw.length);
}

class _Collect implements Sink<List<int>> {
  _Collect({this.limit});

  /// 解压出来超过这么多就报错（null 不限）
  final int? limit;
  final _b = BytesBuilder(copy: false);

  int get length => _b.length;

  Uint8List bytes() => _b.toBytes();

  @override
  void add(List<int> data) {
    if (limit != null && _b.length + data.length > limit!) {
      throw const FormatException('zip 条目解压后过大');
    }
    _b.add(data);
  }

  @override
  void close() {}
}

/// 解压到文件：数着大小、算着 CRC
class _FileSink implements Sink<List<int>> {
  _FileSink(this._raf, this.limit);

  final RandomAccessFile _raf;
  final int limit;
  final crc = Crc32();
  var size = 0;
  var _closed = false;

  @override
  void add(List<int> data) {
    size += data.length;
    if (size > limit) throw const FormatException('zip 条目解压后过大');
    crc.add(data);
    _raf.writeFromSync(data);
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _raf.closeSync();
  }
}
