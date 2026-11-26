import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../app/zip_writer.dart';

/// zip 中的一个文件条目。
class ZipEntry {
  const ZipEntry({
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.size,
    required this.localHeaderOffset,
    this.crc,
  });

  final String name;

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
    final count = td.getUint16(eocd + 10, Endian.little);
    final cdSize = td.getUint32(eocd + 12, Endian.little);
    final cdOffset = td.getUint32(eocd + 16, Endian.little);
    if (count == 0xFFFF || cdOffset == 0xFFFFFFFF) {
      throw const FormatException('暂不支持超过 4 GB 的 EPUB（ZIP64）');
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
      final method = d.getUint16(p + 10, Endian.little);
      final crc = d.getUint32(p + 16, Endian.little);
      final compSize = d.getUint32(p + 20, Endian.little);
      final size = d.getUint32(p + 24, Endian.little);
      final nameLen = d.getUint16(p + 28, Endian.little);
      final extraLen = d.getUint16(p + 30, Endian.little);
      final commentLen = d.getUint16(p + 32, Endian.little);
      final localOffset = d.getUint32(p + 42, Endian.little);
      final name = utf8.decode(
        Uint8List.sublistView(cd, p + 46, p + 46 + nameLen),
        allowMalformed: true,
      );
      if (!name.endsWith('/')) {
        entries[name] = ZipEntry(
          name: name,
          method: method,
          compressedSize: compSize,
          size: size,
          localHeaderOffset: localOffset,
          crc: crc,
        );
      }
      p += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
  }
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
