import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;

/// 阅读背景图（纸纹）：从 App 自带的图片解码，解码好的留在内存里。
///
/// 一张约 800×1300，解码后 4 MB 左右，只留最近用的两张（来回切换背景时不用重新解码，又不会越攒越多）。
abstract final class PaperTextures {
  static final _images = <String, ui.Image>{};
  static final _loading = <String, Future<ui.Image?>>{};
  static const _keep = 2;

  /// 已经解码好的；还没解码时返回 null
  static ui.Image? get(String asset) => _images[asset];

  /// 解码（同一张只解码一次）；图片坏了返回 null，阅读页用纯色
  static Future<ui.Image?> load(String asset) {
    final done = _images[asset];
    if (done != null) return Future.value(done);
    // 回调里不能写成 `=> _loading.remove(asset)`：remove 返回的就是这个 Future 本身，
    // whenComplete 会等它完成，自己等自己，永远完成不了
    return _loading[asset] ??= _decode(asset).whenComplete(() {
      _loading.remove(asset);
    });
  }

  static Future<ui.Image?> _decode(String asset) async {
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      // 不主动 dispose 换下来的图：翻页动画里的页面可能还在用它，交给垃圾回收
      if (_images.length >= _keep) _images.remove(_images.keys.first);
      _images[asset] = frame.image;
      return frame.image;
    } catch (_) {
      return null;
    }
  }
}

/// 把纸纹铺满 [rect]：按短边放大、居中裁掉多出来的部分（不拉伸变形）。
///
/// 每一页都画一整张，所以平移、覆盖翻页时纸跟着页面一起动；上下滚动时纸固定不动、字在上面滚
/// （见 PageTurnView），不会在页与页之间出现接缝。
void paintPaper(Canvas canvas, Rect rect, ui.Image image) {
  final iw = image.width.toDouble(), ih = image.height.toDouble();
  final scale = rect.width / iw > rect.height / ih
      ? rect.width / iw
      : rect.height / ih;
  final sw = rect.width / scale, sh = rect.height / scale;
  final src = Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh);
  canvas.drawImageRect(
    image,
    src,
    rect,
    Paint()..filterQuality = FilterQuality.medium,
  );
}

/// 只画背景（纯色或纸纹）：上下滚动时垫在滚动的页面下面
class PaperPainter extends CustomPainter {
  const PaperPainter({required this.color, this.texture});

  final Color color;
  final ui.Image? texture;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final t = texture;
    if (t != null) {
      paintPaper(canvas, rect, t);
    } else {
      canvas.drawRect(rect, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(PaperPainter old) =>
      old.color != color || !identical(old.texture, texture);
}
