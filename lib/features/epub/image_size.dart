import 'dart:typed_data';
import 'dart:ui' show Size;

/// 只读文件头得到图片的像素尺寸（排版只需要尺寸，不用解码）。
/// 支持 PNG、JPEG、GIF、WebP、BMP；认不出（例如 SVG）返回 null。
Size? imageSizeOf(Uint8List b) {
  final d = ByteData.sublistView(b);
  // PNG：IHDR 在第 16 字节
  if (b.length >= 24 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return _size(d.getUint32(16), d.getUint32(20));
  }
  // GIF
  if (b.length >= 10 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return _size(d.getUint16(6, Endian.little), d.getUint16(8, Endian.little));
  }
  // BMP
  if (b.length >= 26 && b[0] == 0x42 && b[1] == 0x4D) {
    return _size(
      d.getInt32(18, Endian.little),
      d.getInt32(22, Endian.little).abs(),
    );
  }
  // WebP
  if (b.length >= 30 &&
      String.fromCharCodes(b, 0, 4) == 'RIFF' &&
      String.fromCharCodes(b, 8, 12) == 'WEBP') {
    final kind = String.fromCharCodes(b, 12, 16);
    switch (kind) {
      case 'VP8 ':
        return _size(
          d.getUint16(26, Endian.little) & 0x3FFF,
          d.getUint16(28, Endian.little) & 0x3FFF,
        );
      case 'VP8L':
        final bits = d.getUint32(21, Endian.little);
        return _size((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
      case 'VP8X':
        final w = b[24] | (b[25] << 8) | (b[26] << 16);
        final h = b[27] | (b[28] << 8) | (b[29] << 16);
        return _size(w + 1, h + 1);
    }
    return null;
  }
  // JPEG：找 SOF 段
  if (b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++;
        continue;
      }
      // 没有长度的标记
      if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      final len = d.getUint16(i + 2);
      final isSof =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof) return _size(d.getUint16(i + 7), d.getUint16(i + 5));
      i += 2 + len;
    }
  }
  return null;
}

Size? _size(int w, int h) =>
    w > 0 && h > 0 ? Size(w.toDouble(), h.toDouble()) : null;
