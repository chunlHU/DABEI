import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 按字节范围读取文件内容。
typedef RangeReader = Future<Uint8List> Function(int offset, int length);

const _chunk = 64 * 1024;

/// 快速指纹：sha1(文件大小 + 头部 64KB + 中间 64KB + 尾部 64KB)。
///
/// 只读 192 KB，几毫秒就能算完；用于去重和跨设备识别同一本书。
/// 算法一旦上线就不能改（否则老用户的书对不上）。改动时必须升级 `v1` 前缀并做兼容。
Future<String> quickFingerprint(int size, RangeReader read) async {
  final b = BytesBuilder(copy: false)
    ..add((ByteData(8)..setUint64(0, size)).buffer.asUint8List());
  if (size <= 3 * _chunk) {
    b.add(await read(0, size));
  } else {
    b
      ..add(await read(0, _chunk))
      ..add(await read(size ~/ 2 - _chunk ~/ 2, _chunk))
      ..add(await read(size - _chunk, _chunk));
  }
  return 'v1:${sha1.convert(b.takeBytes())}';
}

/// 本地文件的指纹（测试、以及以后 iOS 沙盒内的文件用）。
Future<String> fingerprintOfFile(String path) async {
  final raf = await File(path).open();
  try {
    final size = await raf.length();
    return await quickFingerprint(size, (offset, length) async {
      await raf.setPosition(offset);
      return raf.read(length);
    });
  } finally {
    await raf.close();
  }
}
