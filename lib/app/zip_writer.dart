import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 最简单的 zip 打包（只打包、不压缩）：导出笔记、备份用，不引入第三方库。
/// 文件名用 UTF-8（中文文件名在电脑上解压不会乱码）。
Uint8List zipFiles(Map<String, List<int>> files, {DateTime? time}) {
  final t = _DosTime(time ?? DateTime.now());
  final out = BytesBuilder();
  final central = BytesBuilder();
  var count = 0;
  for (final MapEntry(key: name, value: data) in files.entries) {
    final nameBytes = utf8.encode(name);
    final crc = crc32(data);
    final offset = out.length;
    out
      ..add(_localHeader(nameBytes, t, crc, data.length))
      ..add(data);
    central.add(_centralHeader(nameBytes, t, crc, data.length, offset));
    count++;
  }
  final centralStart = out.length;
  final centralBytes = central.toBytes();
  out
    ..add(centralBytes)
    ..add(_end(count, centralBytes.length, centralStart));
  return out.toBytes();
}

/// 边读边写到文件的 zip（只打包、不压缩）：备份里的数据库、录音可能很大，不整个读进内存。
/// 用同步读写，适合放在后台 isolate 里跑。超过 4 GB 或 65535 个文件时报错（不支持 ZIP64）。
class ZipFileWriter {
  ZipFileWriter(String path, {DateTime? time})
    : _out = File(path).openSync(mode: FileMode.write),
      _t = _DosTime(time ?? DateTime.now());

  final RandomAccessFile _out;
  final _DosTime _t;
  final _central = BytesBuilder();
  var _count = 0;

  /// 写入一段内容
  void addBytes(String name, List<int> data) {
    final nameBytes = utf8.encode(name);
    final offset = _checkedOffset();
    final crc = crc32(data);
    _out
      ..writeFromSync(_localHeader(nameBytes, _t, crc, data.length))
      ..writeFromSync(data);
    _central.add(_centralHeader(nameBytes, _t, crc, data.length, offset));
    _count++;
  }

  /// 把一个文件原样写入（一边读一边算 CRC，写完再回头补上文件头里的 CRC 和大小）
  void addFile(String name, String path) {
    final nameBytes = utf8.encode(name);
    final offset = _checkedOffset();
    _out.writeFromSync(_localHeader(nameBytes, _t, 0, 0));
    final crc = Crc32();
    var size = 0;
    final input = File(path).openSync();
    try {
      final buf = Uint8List(1 << 16);
      while (true) {
        final n = input.readIntoSync(buf);
        if (n <= 0) break;
        crc.add(buf, 0, n);
        size += n;
        _out.writeFromSync(buf, 0, n);
      }
    } finally {
      input.closeSync();
    }
    if (size > 0xFFFFFFFF) throw const FileSystemException('文件超过 4 GB');
    final end = _out.positionSync();
    _out
      ..setPositionSync(offset + 14)
      ..writeFromSync(_le([(crc.value, 4), (size, 4), (size, 4)]))
      ..setPositionSync(end);
    _central.add(_centralHeader(nameBytes, _t, crc.value, size, offset));
    _count++;
  }

  /// 写目录、关闭文件
  void close() {
    final centralStart = _checkedOffset();
    final centralBytes = _central.takeBytes();
    _out
      ..writeFromSync(centralBytes)
      ..writeFromSync(_end(_count, centralBytes.length, centralStart))
      ..closeSync();
  }

  /// 出错时关掉文件（文件由调用方删除）
  void abort() {
    try {
      _out.closeSync();
    } on FileSystemException {
      // 忽略
    }
  }

  int _checkedOffset() {
    final at = _out.positionSync();
    if (at > 0xFFFFFFFF || _count >= 0xFFFF) {
      throw const FileSystemException('备份太大（超过 4 GB 或 65535 个文件）');
    }
    return at;
  }
}

class _DosTime {
  _DosTime(DateTime t)
    : time = (t.hour << 11) | (t.minute << 5) | (t.second ~/ 2),
      date = ((t.year - 1980).clamp(0, 127) << 9) | (t.month << 5) | t.day;

  final int time;
  final int date;
}

/// 本地文件头（30 字节 + 文件名）；CRC 在第 14 字节起
Uint8List _localHeader(List<int> name, _DosTime t, int crc, int size) {
  final b = BytesBuilder()
    ..add(
      _le([
        (0x04034b50, 4),
        (20, 2), // 需要的版本
        (0x0800, 2), // 文件名是 UTF-8
        (0, 2), // 不压缩
        (t.time, 2),
        (t.date, 2),
        (crc, 4),
        (size, 4),
        (size, 4),
        (name.length, 2),
        (0, 2),
      ]),
    )
    ..add(name);
  return b.toBytes();
}

/// 中央目录里的一项
Uint8List _centralHeader(
  List<int> name,
  _DosTime t,
  int crc,
  int size,
  int offset,
) {
  final b = BytesBuilder()
    ..add(
      _le([
        (0x02014b50, 4),
        (20, 2),
        (20, 2),
        (0x0800, 2),
        (0, 2),
        (t.time, 2),
        (t.date, 2),
        (crc, 4),
        (size, 4),
        (size, 4),
        (name.length, 2),
        (0, 2),
        (0, 2),
        (0, 2),
        (0, 2),
        (0, 4),
        (offset, 4),
      ]),
    )
    ..add(name);
  return b.toBytes();
}

/// 目录结尾
Uint8List _end(int count, int centralSize, int centralStart) => _le([
  (0x06054b50, 4),
  (0, 2),
  (0, 2),
  (count, 2),
  (count, 2),
  (centralSize, 4),
  (centralStart, 4),
  (0, 2),
]);

/// 小端写入（值、字节数）
Uint8List _le(List<(int, int)> fields) {
  final b = BytesBuilder();
  for (final (v, n) in fields) {
    for (var i = 0; i < n; i++) {
      b.addByte((v >> (8 * i)) & 0xFF);
    }
  }
  return b.toBytes();
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// CRC-32（zip 用的那种），可以分段累加
class Crc32 {
  var _c = 0xFFFFFFFF;

  void add(List<int> data, [int start = 0, int? end]) {
    final stop = end ?? data.length;
    var c = _c;
    for (var i = start; i < stop; i++) {
      c = _crcTable[(c ^ data[i]) & 0xFF] ^ (c >> 8);
    }
    _c = c;
  }

  int get value => (_c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// CRC-32（zip 用的那种）
int crc32(List<int> data) => (Crc32()..add(data)).value;
