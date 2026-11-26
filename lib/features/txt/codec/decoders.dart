import 'dart:convert';
import 'dart:typed_data';

import 'tables.g.dart';
import 'txt_encoding.dart';

/// 把 [bytes] 的 [start, end) 按 [encoding] 解码成字符串。
///
/// 非法字节一律替换成 U+FFFD，不抛异常（TXT 文件里常有零星的坏字节）。
/// 调用方负责把范围对齐到字符边界（见 txt_reader.dart 的行对齐）。
String decodeBytes(
  TxtEncoding encoding,
  Uint8List bytes, [
  int start = 0,
  int? end,
]) {
  final stop = end ?? bytes.length;
  switch (encoding) {
    case TxtEncoding.utf8:
      return _utf8.convert(bytes, start, stop);
    case TxtEncoding.utf16le:
      return _decodeUtf16(bytes, start, stop, littleEndian: true);
    case TxtEncoding.utf16be:
      return _decodeUtf16(bytes, start, stop, littleEndian: false);
    case TxtEncoding.gb18030:
      return Gb18030Decoder.instance.convert(bytes, start, stop);
    case TxtEncoding.big5:
      return Big5Decoder.instance.convert(bytes, start, stop);
  }
}

const _utf8 = Utf8Decoder(allowMalformed: true);

String _decodeUtf16(
  Uint8List bytes,
  int start,
  int end, {
  required bool littleEndian,
}) {
  final n = (end - start) >> 1;
  final units = Uint16List(n);
  var p = start;
  if (littleEndian) {
    for (var i = 0; i < n; i++, p += 2) {
      units[i] = bytes[p] | (bytes[p + 1] << 8);
    }
  } else {
    for (var i = 0; i < n; i++, p += 2) {
      units[i] = (bytes[p] << 8) | bytes[p + 1];
    }
  }
  return String.fromCharCodes(units);
}

Uint16List _u16(String b64) =>
    Uint8List.fromList(base64.decode(b64)).buffer.asUint16List();

Uint32List _u32(String b64) =>
    Uint8List.fromList(base64.decode(b64)).buffer.asUint32List();

const _replacement = 0xFFFD;

/// GB18030 解码器（兼容 GBK、GB2312）。
class Gb18030Decoder {
  Gb18030Decoder._()
    : _two = _u16(gb18030TwoByteB64),
      _ranges = _u32(gb18030FourByteRangesB64);

  static final instance = Gb18030Decoder._();

  final Uint16List _two;

  /// [线性序号, 起始码点] 交替排列。
  final Uint32List _ranges;

  String convert(Uint8List b, int start, int end) {
    final out = Uint16List(end - start);
    var o = 0;
    var i = start;
    while (i < end) {
      final c = b[i];
      if (c < 0x80) {
        out[o++] = c;
        i++;
        continue;
      }
      if (c == 0x80) {
        // CP936（Windows GBK）里 0x80 是欧元符号
        out[o++] = 0x20AC;
        i++;
        continue;
      }
      if (c == 0xFF || i + 1 >= end) {
        out[o++] = _replacement;
        i++;
        continue;
      }
      final c2 = b[i + 1];
      if (c2 >= 0x30 && c2 <= 0x39) {
        // 四字节
        if (i + 3 >= end) {
          out[o++] = _replacement;
          i++;
          continue;
        }
        final c3 = b[i + 2], c4 = b[i + 3];
        if (c3 < 0x81 || c3 > 0xFE || c4 < 0x30 || c4 > 0x39) {
          out[o++] = _replacement;
          i++;
          continue;
        }
        final linear =
            (((c - 0x81) * 10 + (c2 - 0x30)) * 126 + (c3 - 0x81)) * 10 +
            (c4 - 0x30);
        i += 4;
        if (linear < 39420) {
          out[o++] = _lookupFourByte(linear);
        } else if (linear >= 189000 && linear < 189000 + 0x100000) {
          final cp = linear - 189000; // 相对 U+10000
          out[o++] = 0xD800 | (cp >> 10);
          out[o++] = 0xDC00 | (cp & 0x3FF);
        } else {
          out[o++] = _replacement;
        }
        continue;
      }
      if (c2 >= 0x40 && c2 <= 0xFE && c2 != 0x7F) {
        final t = c2 < 0x7F ? c2 - 0x40 : c2 - 0x41;
        out[o++] = _two[(c - 0x81) * 190 + t];
        i += 2;
        continue;
      }
      out[o++] = _replacement;
      i++;
    }
    return String.fromCharCodes(out, 0, o);
  }

  int _lookupFourByte(int linear) {
    // 二分查找最后一个起始序号 <= linear 的段
    var lo = 0, hi = (_ranges.length >> 1) - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_ranges[mid * 2] <= linear) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return _ranges[lo * 2 + 1] + (linear - _ranges[lo * 2]);
  }
}

/// Big5 解码器（按 Windows CP950 码表）。
class Big5Decoder {
  Big5Decoder._() : _two = _u16(cp950TwoByteB64);

  static final instance = Big5Decoder._();

  final Uint16List _two;

  String convert(Uint8List b, int start, int end) {
    final out = Uint16List(end - start);
    var o = 0;
    var i = start;
    while (i < end) {
      final c = b[i];
      if (c < 0x80) {
        out[o++] = c;
        i++;
        continue;
      }
      if (c == 0x80 || c == 0xFF || i + 1 >= end) {
        out[o++] = _replacement;
        i++;
        continue;
      }
      final c2 = b[i + 1];
      int t;
      if (c2 >= 0x40 && c2 <= 0x7E) {
        t = c2 - 0x40;
      } else if (c2 >= 0xA1 && c2 <= 0xFE) {
        t = c2 - 0xA1 + 63;
      } else {
        out[o++] = _replacement;
        i++;
        continue;
      }
      out[o++] = _two[(c - 0x81) * 157 + t];
      i += 2;
    }
    return String.fromCharCodes(out, 0, o);
  }
}
