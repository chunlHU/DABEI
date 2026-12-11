import 'dart:typed_data';

import 'package:dabeidushu/app/zip_writer.dart';

/// 测试用：手工拼一个 zip（不压缩），可以控制文件名的原始字节、标志位、ZIP64、Unicode 文件名扩展。
/// 用来模拟中文 Windows 打的包（GBK 文件名、不标 UTF-8）和超过 4 GB 的包的目录格式。
class RawZipEntry {
  RawZipEntry(this.name, this.data, {this.flags = 0, this.unicodeName});

  final List<int> name;
  final List<int> data;
  final int flags;

  /// 写进 Info-ZIP Unicode 文件名扩展（0x7075）的 UTF-8 文件名
  final List<int>? unicodeName;
}

Uint8List buildRawZip(List<RawZipEntry> entries, {bool zip64 = false}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  ByteData b(int n) => ByteData(n);
  void u16(BytesBuilder o, int v) =>
      o.add((b(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  void u32(BytesBuilder o, int v) =>
      o.add((b(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u64(BytesBuilder o, int v) =>
      o.add((b(8)..setUint64(0, v, Endian.little)).buffer.asUint8List());

  for (final e in entries) {
    final offset = out.length;
    final crc = (Crc32()..add(e.data)).value;
    final ext = BytesBuilder();
    if (e.unicodeName case final u?) {
      u16(ext, 0x7075);
      u16(ext, 5 + u.length);
      ext.addByte(1);
      u32(ext, (Crc32()..add(e.name)).value);
      ext.add(u);
    }
    final centralExt = BytesBuilder()..add(ext.toBytes());
    if (zip64) {
      u16(centralExt, 0x0001);
      u16(centralExt, 24);
      u64(centralExt, e.data.length);
      u64(centralExt, e.data.length);
      u64(centralExt, offset);
    }
    // 本地文件头
    u32(out, 0x04034b50);
    u16(out, zip64 ? 45 : 20);
    u16(out, e.flags);
    u16(out, 0);
    u32(out, 0);
    u32(out, crc);
    u32(out, zip64 ? 0xFFFFFFFF : e.data.length);
    u32(out, zip64 ? 0xFFFFFFFF : e.data.length);
    u16(out, e.name.length);
    final localExt = ext.toBytes();
    u16(out, localExt.length);
    out.add(e.name);
    out.add(localExt);
    out.add(e.data);
    // 中央目录
    final ce = centralExt.toBytes();
    u32(central, 0x02014b50);
    u16(central, 45);
    u16(central, zip64 ? 45 : 20);
    u16(central, e.flags);
    u16(central, 0);
    u32(central, 0);
    u32(central, crc);
    u32(central, zip64 ? 0xFFFFFFFF : e.data.length);
    u32(central, zip64 ? 0xFFFFFFFF : e.data.length);
    u16(central, e.name.length);
    u16(central, ce.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, zip64 ? 0xFFFFFFFF : offset);
    central.add(e.name);
    central.add(ce);
  }
  final cdOffset = out.length;
  final cd = central.toBytes();
  out.add(cd);
  if (zip64) {
    final at = out.length;
    u32(out, 0x06064b50);
    u64(out, 44);
    u16(out, 45);
    u16(out, 45);
    u32(out, 0);
    u32(out, 0);
    u64(out, entries.length);
    u64(out, entries.length);
    u64(out, cd.length);
    u64(out, cdOffset);
    u32(out, 0x07064b50);
    u32(out, 0);
    u64(out, at);
    u32(out, 1);
  }
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, zip64 ? 0xFFFF : entries.length);
  u16(out, zip64 ? 0xFFFF : entries.length);
  u32(out, zip64 ? 0xFFFFFFFF : cd.length);
  u32(out, zip64 ? 0xFFFFFFFF : cdOffset);
  u16(out, 0);
  return out.toBytes();
}
