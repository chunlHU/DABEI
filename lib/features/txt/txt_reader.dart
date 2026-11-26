import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'codec/decoders.dart';
import 'codec/encoding_detector.dart';
import 'codec/txt_encoding.dart';

/// 一本 TXT 的基本信息。位置一律用"原文件字节偏移量"表示。
class TxtSource {
  const TxtSource({
    required this.path,
    required this.length,
    required this.encoding,
    required this.bomLength,
  });

  final String path;
  final int length;
  final TxtEncoding encoding;
  final int bomLength;

  /// 只读文件开头 64 KB 识别编码，几毫秒就能完成。
  static Future<TxtSource> open(String path, {TxtEncoding? encoding}) async {
    final file = File(path);
    final length = await file.length();
    final raf = await file.open();
    try {
      final sample = await raf.read(min(length, 64 * 1024));
      final detected = detectEncoding(sample, complete: length <= 64 * 1024);
      final enc = encoding ?? detected.encoding;
      // 手动指定的编码与 BOM 不一致时，以 BOM 为准跳过开头
      return TxtSource(
        path: path,
        length: length,
        encoding: enc,
        bomLength: enc == detected.encoding ? detected.bomLength : 0,
      );
    } finally {
      await raf.close();
    }
  }
}

/// 一行原文：offset 是这一行在原文件中的起始字节位置。
class TxtLine {
  const TxtLine(this.offset, this.text);

  final int offset;
  final String text;
}

/// 读出来的一段原文（已经对齐到行边界）。
class TxtWindow {
  const TxtWindow(this.start, this.end, this.lines);

  final int start;
  final int end;
  final List<TxtLine> lines;
}

/// 读取 [start, end)。调用方保证 start 是行首、end 是行尾或文件末尾。
Future<TxtWindow> readTxtRange(TxtSource src, int start, int end) async {
  final raf = await File(src.path).open();
  try {
    await raf.setPosition(start);
    final bytes = await raf.read(end - start);
    return TxtWindow(start, end, splitLines(bytes, start, src.encoding));
  } finally {
    await raf.close();
  }
}

/// 从 [offset] 附近读取约 [size] 字节：向前对齐到行首，向后对齐到行尾。
/// 首次打开（还没有目录）时用这个方法先把正文显示出来。
Future<TxtWindow> readTxtAround(
  TxtSource src,
  int offset, {
  int size = 256 * 1024,
}) async {
  const lookBack = 8 * 1024;
  // UTF-16 的偏移量必须落在码元边界上
  final aligned = src.encoding.unitSize == 2
      ? offset - ((offset - src.bomLength) & 1)
      : offset;
  final from = max(src.bomLength, aligned - lookBack);
  final to = min(src.length, aligned + size);
  final raf = await File(src.path).open();
  try {
    await raf.setPosition(from);
    final bytes = await raf.read(to - from);
    final start = from == src.bomLength
        ? 0
        : lineStartAtOrBefore(bytes, aligned - from, src.encoding);
    final end = to == src.length
        ? bytes.length
        : lastLineEnd(bytes, src.encoding);
    final view = Uint8List.sublistView(bytes, start, max(start, end));
    return TxtWindow(
      from + start,
      from + max(start, end),
      splitLines(view, from + start, src.encoding),
    );
  } finally {
    await raf.close();
  }
}

bool _isNewlineAt(Uint8List b, int i, TxtEncoding enc) {
  switch (enc) {
    case TxtEncoding.utf16le:
      return b[i] == 0x0A && b[i + 1] == 0;
    case TxtEncoding.utf16be:
      return b[i] == 0 && b[i + 1] == 0x0A;
    default:
      return b[i] == 0x0A;
  }
}

/// [pos] 所在行的行首（相对 b 的下标）。UTF-16 时 b 的开头必须在码元边界上。
int lineStartAtOrBefore(Uint8List b, int pos, TxtEncoding enc) {
  final unit = enc.unitSize;
  var i = min(pos, b.length) - unit;
  if (unit == 2) i -= i & 1;
  for (; i >= 0; i -= unit) {
    if (_isNewlineAt(b, i, enc)) return i + unit;
  }
  return 0;
}

/// 最后一个换行符之后的位置（相对 b 的下标）；没有换行符时返回 b.length。
int lastLineEnd(Uint8List b, TxtEncoding enc) {
  final unit = enc.unitSize;
  for (var i = b.length - unit - (b.length & (unit - 1)); i >= 0; i -= unit) {
    if (_isNewlineAt(b, i, enc)) return i + unit;
  }
  return b.length;
}

/// 按换行符拆行（兼容 \r\n），每行记录在原文件中的字节偏移量。
List<TxtLine> splitLines(Uint8List b, int baseOffset, TxtEncoding enc) {
  final lines = <TxtLine>[];
  final unit = enc.unitSize;
  var lineStart = 0;
  final n = b.length - (b.length & (unit - 1));
  void emit(int end) {
    var e = end;
    // 去掉行尾的 \r
    if (e - unit >= lineStart) {
      final crLE =
          enc == TxtEncoding.utf16le && b[e - 2] == 0x0D && b[e - 1] == 0;
      final crBE =
          enc == TxtEncoding.utf16be && b[e - 2] == 0 && b[e - 1] == 0x0D;
      final cr8 = unit == 1 && b[e - 1] == 0x0D;
      if (crLE || crBE || cr8) e -= unit;
    }
    lines.add(
      TxtLine(baseOffset + lineStart, decodeBytes(enc, b, lineStart, e)),
    );
  }

  for (var i = 0; i < n; i += unit) {
    if (_isNewlineAt(b, i, enc)) {
      emit(i);
      lineStart = i + unit;
    }
  }
  if (lineStart < n) emit(n);
  return lines;
}
