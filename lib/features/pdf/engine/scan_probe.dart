import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show Size;

/// 扫描件的情况
class ScanInfo {
  const ScanInfo({required this.scanned, this.dpi});

  /// 是扫描件（几乎每页都是一整张大图）
  final bool scanned;

  /// 扫描的清晰度（每英寸多少像素，按页面大小和图片像素估出来）；估不出来时为 null
  final double? dpi;

  /// 低于这个清晰度的扫描件放大到屏幕宽度一定是糊的
  static const minDpi = 200.0;

  /// 分辨率偏低：不走"放大到屏宽"的卡片，按原页看、双指缩放
  bool get lowRes => scanned && dpi != null && dpi! < minDpi;
}

/// 不解析整个 PDF，只在文件里找图片对象的字典（`/Subtype /Image … /Width … /Height …`）：
/// 图片是"流"对象，按规范不会放进压缩的对象流里，所以直接在原始字节里就能看到它的宽高。
/// 文件很大时只看前 [maxBytes]，按看过的比例估算。
ScanInfo probeScan(File file, List<Size> pages, {int maxBytes = 96 << 20}) {
  if (pages.isEmpty) return const ScanInfo(scanned: false);
  final total = file.lengthSync();
  final images = scanImageSizes(file, maxBytes: maxBytes);
  return judgeScan(images, pages, scannedFraction: min(1, maxBytes / total));
}

/// 文件里每个图片对象的像素宽高
List<(int, int)> scanImageSizes(File file, {int maxBytes = 96 << 20}) {
  const chunk = 4 << 20, overlap = 4096;
  final raf = file.openSync();
  final out = <(int, int)>[];
  final seen = <int>{};
  try {
    final len = min(raf.lengthSync(), maxBytes);
    var pos = 0;
    while (pos < len) {
      raf.setPositionSync(pos);
      final bytes = raf.readSync(min(chunk + overlap, len - pos));
      final text = latin1.decode(bytes);
      for (final m in _image.allMatches(text)) {
        final at = pos + m.start;
        if (!seen.add(at)) continue; // 重叠的那一截里已经找到过
        // 往前找这个字典的开头（最多往前 1500 个字），从那里往后找宽高
        final open = text.lastIndexOf('<<', m.start);
        final from = max(max(0, m.start - 1500), open);
        final to = min(text.length, m.end + 1500);
        final dict = text.substring(from, to);
        final w = _width.firstMatch(dict), h = _height.firstMatch(dict);
        if (w == null || h == null) continue;
        out.add((int.parse(w.group(1)!), int.parse(h.group(1)!)));
      }
      pos += chunk;
    }
  } finally {
    raf.closeSync();
  }
  return out;
}

final _image = RegExp(r'/Subtype\s*/Image');
final _width = RegExp(r'/Width\s+(\d+)(?!\s+\d+\s+R)');
final _height = RegExp(r'/Height\s+(\d+)(?!\s+\d+\s+R)');

/// 根据找到的图片判断：大图（30 万像素以上）的数量接近页数就是扫描件；
/// 清晰度 = 图片像素宽 ÷ 页面宽（英寸），取中位数（横放的图按高算）。
ScanInfo judgeScan(
  List<(int, int)> images,
  List<Size> pages, {
  double scannedFraction = 1,
}) {
  final big = [
    for (final (w, h) in images)
      if (w * h >= 300000) (w, h),
  ];
  final expected = max(1.0, pages.length * scannedFraction);
  if (big.length < expected * 0.6) return const ScanInfo(scanned: false);
  final sizes = [for (final p in pages) p]
    ..sort((a, b) => a.width.compareTo(b.width));
  final page = sizes[sizes.length ~/ 2];
  if (page.width <= 0 || page.height <= 0) {
    return const ScanInfo(scanned: true);
  }
  final pageLandscape = page.width > page.height;
  final dpis = [
    for (final (w, h) in big)
      // 图片的长边对页面的长边
      ((w > h) == pageLandscape ? w : h) / (page.width / 72),
  ]..sort();
  return ScanInfo(scanned: true, dpi: dpis[dpis.length ~/ 2]);
}
