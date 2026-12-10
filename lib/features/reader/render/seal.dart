import 'dart:math';
import 'dart:ui';

/// 一方印章的底：圆角方块，边上随机抠掉一些小点（印泥不均，像盖出来的）。
/// 和书架上内置封面的"大备"印章同一个画法；[seed] 定了以后缺口的位置不变（翻页重画不会闪）。
void paintSealBase(Canvas canvas, Rect rect, Color color, int seed) {
  final s = rect.shortestSide;
  canvas.saveLayer(rect.inflate(1), Paint());
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, Radius.circular(s * 0.08)),
    Paint()..color = color,
  );
  if (s >= 10) {
    final rnd = Random(seed);
    final clear = Paint()..blendMode = BlendMode.dstOut;
    final edge = s / 14;
    final n = (40 + (rect.width + rect.height) / s * 18).round();
    for (var i = 0; i < n; i++) {
      final horizontal = rnd.nextBool();
      final along = rnd.nextDouble() * (horizontal ? rect.width : rect.height);
      final depth = rnd.nextDouble() * edge;
      final far = rnd.nextBool();
      final pos = horizontal
          ? Offset(
              rect.left + along,
              far ? rect.bottom - depth : rect.top + depth,
            )
          : Offset(
              far ? rect.right - depth : rect.left + depth,
              rect.top + along,
            );
      canvas.drawCircle(
        pos,
        s * (0.006 + rnd.nextDouble() * 0.012),
        clear..color = Color.fromRGBO(0, 0, 0, 0.6 + rnd.nextDouble() * 0.4),
      );
    }
  }
  canvas.restore();
}

/// 字符串的稳定散列（FNV-1a），给印章缺口当种子用
int sealSeed(String s) {
  var h = 0x811C9DC5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}
