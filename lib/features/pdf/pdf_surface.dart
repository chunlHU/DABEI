import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../notes/marks.dart' show MarkStyle;
import '../reader/render/page_painter.dart' show PagePainter;
import 'engine/pdf_engine.dart';
import 'pdf_ink.dart';

/// 整页（0–1 的比例坐标）
const _wholePage = Rect.fromLTRB(0, 0, 1, 1);

/// 渲染好的页面图片（整页，或放大后页上看得到的一块）：按（页、哪一块、宽度）缓存，总共不超过 [budget] 字节；
/// 同一张同时只渲染一次。
class PdfImages {
  PdfImages(this.engine, {this.budget = defaultBudget});

  final PdfEngine engine;

  /// 缓存最多占多少内存（每像素 4 字节）：手机上约是十来张整页图，加上放大时的几块清晰图
  final int budget;
  static const defaultBudget = 96 << 20;

  // Map 字面量按放进去的先后排序：最前面的是最久没用的
  final _cache = <_ImageKey, ui.Image>{};
  final _pending = <_ImageKey, Future<ui.Image?>>{};
  int _bytes = 0;
  bool _disposed = false;

  /// 缓存现在占了多少字节
  int get cachedBytes => _bytes;

  /// 一共渲染了几次（测试、测速用）
  int renders = 0;

  /// 拿到一张图片（调用方用完要 dispose 自己这一份）。[region]：页上的一块，默认整页
  Future<ui.Image?> get(int page, int width, {Rect region = _wholePage}) async {
    final key = _keyOf(page, region, width);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit.clone();
    }
    final img = await (_pending[key] ??= _render(key, page, region, width));
    if (img == null || _disposed) return null;
    return img.clone();
  }

  static int _sizeOf(ui.Image i) => i.width * i.height * 4;

  Future<ui.Image?> _render(
    _ImageKey key,
    int page,
    Rect region,
    int width,
  ) async {
    try {
      renders++;
      final img = region == _wholePage
          ? await engine.renderPage(page, width)
          : await engine.renderRegion(page, region, width);
      if (_disposed) {
        img.dispose();
        return null;
      }
      _cache[key] = img;
      _bytes += _sizeOf(img);
      // 超了就扔最久没用的（至少留下刚渲染的这一张）
      while (_bytes > budget && _cache.length > 1) {
        final old = _cache.remove(_cache.keys.first)!;
        _bytes -= _sizeOf(old);
        old.dispose();
      }
      return img;
    } catch (_) {
      return null;
    } finally {
      _pending.remove(key)?.ignore();
    }
  }

  void dispose() {
    _disposed = true;
    for (final i in _cache.values) {
      i.dispose();
    }
    _cache.clear();
    _bytes = 0;
  }
}

/// 缓存的键：页、那一块（万分之一取整）、宽度
typedef _ImageKey = (int, int, int, int, int, int);

_ImageKey _keyOf(int page, Rect r, int width) => (
  page,
  (r.left * 10000).round(),
  (r.top * 10000).round(),
  (r.right * 10000).round(),
  (r.bottom * 10000).round(),
  width,
);

/// 页面上框选摘录的位置（淡淡的框，点一下打开这条笔记）
class PdfBox {
  const PdfBox(this.noteId, this.rect, this.color);

  final String noteId;
  final Rect rect;
  final Color color;
}

/// 长按选字后划的线、波浪线、高亮：这一条的字按行合成的框（页面上 0–1）
class PdfTextMark {
  const PdfTextMark(this.id, this.rects, this.style, this.color);

  final String id;
  final List<Rect> rects;
  final MarkStyle style;
  final Color color;
}

/// 长按选字后记的笔记（写想法、说一句、摘录）：和 TXT / EPUB 一样，这些字每一行底下画一排小点，
/// 点这些字打开笔记
class PdfTextNote {
  const PdfTextNote(this.noteId, this.rects);

  final String noteId;
  final List<Rect> rects;
}

/// 画在页面上的东西：涂鸦、摘录框、正在框选的框、刚跳过来时闪一下的框、
/// 长按选中的字、划线和高亮。
/// 改了就通知页面重画（不重建页面、不重新渲染图片）
class PdfDecor extends ChangeNotifier {
  final ink = <int, List<InkStroke>>{};
  final boxes = <int, List<PdfBox>>{};

  /// 正在框选的框（套索时是圈出形状的外框，松手后才有）
  (int, Rect)? selection;

  /// 套索圈的形状：第几页、页面上 0–1 的点（画着的时候就有）
  (int, List<Offset>)? lasso;

  /// 跳到笔记时闪一下
  (int, Rect)? flash;

  /// 划线、高亮（按页）
  final marks = <int, List<PdfTextMark>>{};

  /// 长按选字记的笔记（按页）
  final textNotes = <int, List<PdfTextNote>>{};

  /// 长按选中的字：第几页、按行合成的框
  (int, List<Rect>)? textSelection;

  void changed() => notifyListeners();
}

/// 页面的白底换成背景色、黑字换成主题字色（每个颜色通道线性映射）
ColorFilter tintFilter(Color background, Color text) {
  double ch(double bg, double fg) => (bg - fg);
  final r = ch(background.r, text.r), g = ch(background.g, text.g);
  final b = ch(background.b, text.b);
  return ColorFilter.matrix([
    r, 0, 0, 0, text.r * 255, //
    0, g, 0, 0, text.g * 255,
    0, 0, b, 0, text.b * 255,
    0, 0, 0, 1, 0,
  ]);
}

/// 一页：按显示大小渲染一张整页的图；放大后再把屏幕上看得到的那一部分
/// 按放大后的清晰度单独渲染一张盖在上面。上面画摘录框、涂鸦。
///
/// 缩放、拖动的过程中不重新渲染（GPU 直接把现有的图放大，手势跟手）；停下来 [settleDelay] 后
/// 才渲染清晰的那一部分。以前每放大一点就整页重新渲染一张更大的图（最宽 4096 像素、一张七八十 MB），
/// 渲染时整个手势都卡。
class PdfPageLayer extends StatefulWidget {
  const PdfPageLayer({
    super.key,
    required this.page,
    required this.images,
    required this.decor,
    required this.scale,
    this.visible,
    this.tint,
  });

  final int page;
  final PdfImages images;
  final PdfDecor decor;

  /// 现在放大了几倍
  final double scale;

  /// 屏幕上看得到这一页的哪一部分（0–1）；null：整页都看得到
  final Rect? visible;
  final ColorFilter? tint;

  /// 停下来多久后渲染清晰的那一部分
  static const settleDelay = Duration(milliseconds: 140);

  /// 放大超过这个倍数才单独渲染看得到的部分
  static const patchFrom = 1.2;

  /// 清晰的那一部分最多多少像素（约 48 MB）
  static const maxPatchPixels = 12 << 20;

  @override
  State<PdfPageLayer> createState() => _PdfPageLayerState();
}

class _PdfPageLayerState extends State<PdfPageLayer> {
  ui.Image? _base;
  int _baseWidth = 0;
  int _wantedBase = 0;

  /// 放大后看得到的那一部分：图片、在页上的位置（0–1）、按几倍渲染的
  ui.Image? _patch;
  Rect? _patchRect;
  double _patchScale = 0;

  /// 每次要新的清晰图加一，旧的请求回来时比一下，过时了就扔掉
  int _patchGen = 0;
  Timer? _settle;
  Size _box = Size.zero;
  double _dpr = 1;

  @override
  void didUpdateWidget(PdfPageLayer old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page) {
      _dropPatch();
      _base?.dispose();
      _base = null;
      _baseWidth = 0;
      _wantedBase = 0;
    }
    if (old.scale != widget.scale || old.visible != widget.visible) {
      _scheduleSettle();
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    _base?.dispose();
    _patch?.dispose();
    super.dispose();
  }

  void _dropPatch() {
    _patchGen++;
    _patch?.dispose();
    _patch = null;
    _patchRect = null;
    _patchScale = 0;
  }

  /// 整页的图：按显示宽度，128 像素取整（缓存更容易命中），最宽 4096
  void _wantBase(int px) {
    final w = ((px + 127) ~/ 128 * 128).clamp(128, 4096);
    if (w <= _baseWidth || w == _wantedBase) return;
    _wantedBase = w;
    unawaited(
      widget.images.get(widget.page, w).then((img) {
        if (img == null) return;
        if (!mounted || w < _baseWidth) {
          img.dispose();
          return;
        }
        setState(() {
          _base?.dispose();
          _base = img;
          _baseWidth = w;
        });
      }),
    );
  }

  void _scheduleSettle() {
    _settle?.cancel();
    if (widget.scale <= PdfPageLayer.patchFrom) {
      // 只在 didUpdateWidget、build 里调：接着就会重画，不用 setState
      _dropPatch();
      return;
    }
    _settle = Timer(PdfPageLayer.settleDelay, _wantPatch);
  }

  /// 停下来了：看得到的那一部分（四周多留一些，稍微拖一下不用马上重新渲染）按现在的倍数渲染
  void _wantPatch() {
    if (!mounted || _box.isEmpty) return;
    final scale = widget.scale;
    if (scale <= PdfPageLayer.patchFrom) return;
    final seen = (widget.visible ?? _wholePage).intersect(_wholePage);
    if (seen.width <= 0 || seen.height <= 0) return;
    // 已经有的清晰图盖住了看得到的地方、清晰度也够：不用再渲染
    final have = _patchRect;
    if (have != null &&
        _patchScale >= scale * 0.95 &&
        _patchScale <= scale * 1.6 &&
        have.contains(seen.topLeft) &&
        have.contains(seen.bottomRight)) {
      return;
    }
    var r = Rect.fromLTRB(
      seen.left - seen.width * 0.25,
      seen.top - seen.height * 0.25,
      seen.right + seen.width * 0.25,
      seen.bottom + seen.height * 0.25,
    ).intersect(_wholePage);
    var k = scale;
    double px(Rect r, double k) =>
        r.width * _box.width * _dpr * k * r.height * _box.height * _dpr * k;
    // 太大：先少留边，再降一点清晰度
    if (px(r, k) > PdfPageLayer.maxPatchPixels) r = seen;
    if (px(r, k) > PdfPageLayer.maxPatchPixels) {
      k *= sqrt(PdfPageLayer.maxPatchPixels / px(r, k));
    }
    final width = (r.width * _box.width * _dpr * k).round().clamp(1, 8192);
    final gen = ++_patchGen;
    unawaited(
      widget.images.get(widget.page, width, region: r).then((img) {
        if (img == null) return;
        if (!mounted || gen != _patchGen) {
          img.dispose();
          return;
        }
        setState(() {
          _patch?.dispose();
          _patch = img;
          _patchRect = r;
          _patchScale = k;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final size = box.biggest;
      final first = _box.isEmpty;
      if (size != _box || dpr != _dpr) {
        _box = size;
        _dpr = dpr;
        if (!first) _scheduleSettle();
      }
      _wantBase((size.width * dpr).round());
      if (first && widget.scale > PdfPageLayer.patchFrom) _scheduleSettle();
      Widget page = _base == null
          ? const ColoredBox(color: Colors.white)
          : CustomPaint(
              painter: _ImagePainter(_base!, _patch, _patchRect),
              size: size,
            );
      if (widget.tint case final f?) {
        page = ColorFiltered(colorFilter: f, child: page);
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          page,
          RepaintBoundary(
            child: CustomPaint(
              painter: _DecorPainter(widget.decor, widget.page),
            ),
          ),
        ],
      );
    },
  );
}

/// 整页的图铺满，清晰的那一部分盖在它的位置上
class _ImagePainter extends CustomPainter {
  _ImagePainter(this.base, this.patch, this.patchRect);

  final ui.Image base;
  final ui.Image? patch;
  final Rect? patchRect;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.medium;
    Rect src(ui.Image i) =>
        Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble());
    canvas.drawImageRect(base, src(base), Offset.zero & size, paint);
    final p = patch, r = patchRect;
    if (p != null && r != null) {
      canvas.drawImageRect(
        p,
        src(p),
        Rect.fromLTRB(
          r.left * size.width,
          r.top * size.height,
          r.right * size.width,
          r.bottom * size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ImagePainter old) =>
      old.base != base || old.patch != patch || old.patchRect != patchRect;
}

class _DecorPainter extends CustomPainter {
  _DecorPainter(this.decor, this.page) : super(repaint: decor);

  final PdfDecor decor;
  final int page;

  @override
  void paint(Canvas canvas, Size size) {
    Rect scaled(Rect r) => Rect.fromLTRB(
      r.left * size.width,
      r.top * size.height,
      r.right * size.width,
      r.bottom * size.height,
    );
    _paintMarks(canvas, size, scaled);
    for (final b in decor.boxes[page] ?? const <PdfBox>[]) {
      final r = scaled(b.rect);
      canvas
        ..drawRect(r, Paint()..color = b.color.withValues(alpha: 0.07))
        ..drawRect(
          r,
          Paint()
            ..color = b.color.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
    }
    paintInk(canvas, size, decor.ink[page] ?? const []);
    if (decor.flash case (final p, final rect) when p == page) {
      final r = scaled(rect).inflate(3);
      canvas.drawRect(
        r,
        Paint()
          ..color = const Color(0xFFE2B33A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
    final lasso = decor.lasso;
    if (lasso != null && lasso.$1 == page) {
      final path = lassoPath(lasso.$2, const Rect.fromLTWH(0, 0, 1, 1), size);
      final line = Paint()
        ..color = const Color(0xFF2E9C8F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round;
      if (decor.selection?.$1 == page) {
        // 圈好了：形状外蒙一层
        canvas
          ..save()
          ..clipRect(Offset.zero & size)
          ..drawPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(Offset.zero & size)
              ..addPath(path, Offset.zero),
            Paint()..color = const Color(0x55000000),
          )
          ..restore()
          ..drawPath(path, line);
      } else {
        // 还在圈：画出走过的线（不封口）
        final open = Path();
        for (final (i, o) in lasso.$2.indexed) {
          final x = o.dx * size.width, y = o.dy * size.height;
          i == 0 ? open.moveTo(x, y) : open.lineTo(x, y);
        }
        canvas.drawPath(open, line);
      }
    } else if (decor.selection case (final p, final rect) when p == page) {
      final r = scaled(rect);
      // 框外蒙一层，框里亮着（像截图）
      canvas
        ..save()
        ..clipRect(Offset.zero & size)
        ..drawPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(Offset.zero & size)
            ..addRect(r),
          Paint()..color = const Color(0x55000000),
        )
        ..restore()
        ..drawRect(
          r,
          Paint()
            ..color = const Color(0xFF2E9C8F)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
    }
  }

  /// 划线、高亮、笔记的小圆点、选中的字。线的粗细跟着字高走，放大时一起变粗
  void _paintMarks(Canvas canvas, Size size, Rect Function(Rect) scaled) {
    for (final m in decor.marks[page] ?? const <PdfTextMark>[]) {
      for (final line in m.rects) {
        final r = scaled(line);
        final h = r.height;
        switch (m.style) {
          case MarkStyle.highlight:
            canvas.drawRect(
              Rect.fromLTRB(
                r.left,
                r.top - h * 0.06,
                r.right,
                r.bottom + h * 0.04,
              ),
              Paint()..color = m.color.withValues(alpha: 0.38),
            );
          case MarkStyle.line:
            final y = r.bottom + h * 0.08;
            canvas.drawLine(
              Offset(r.left, y),
              Offset(r.right, y),
              Paint()
                ..color = m.color
                ..strokeWidth = max(1, h * 0.07),
            );
          case MarkStyle.wave:
            canvas.drawPath(
              _wave(r.left, r.right, r.bottom + h * 0.1, h),
              Paint()
                ..color = m.color
                ..style = PaintingStyle.stroke
                ..strokeWidth = max(1, h * 0.06),
            );
        }
      }
    }
    // 记了笔记的字：底下一排稀疏的浅色小点，大小、间距和 TXT / EPUB 一样（页面按屏幕宽排时），放大时跟着放大
    final dots = Paint()..color = PagePainter.markColor.withValues(alpha: 0.8);
    for (final n in decor.textNotes[page] ?? const <PdfTextNote>[]) {
      for (final line in n.rects) {
        final r = scaled(line);
        final h = r.height;
        final radius = (h * 0.055).clamp(0.9, 1.5);
        final step = (h * 0.32).clamp(4.5, 8.0);
        // 和直线一样在字的下面
        final y = r.bottom + h * 0.1;
        for (var x = r.left + step / 2; x < r.right; x += step) {
          canvas.drawCircle(Offset(x, y), radius, dots);
        }
      }
    }
    if (decor.textSelection case (final p, final rects) when p == page) {
      final paint = Paint()..color = const Color(0x552E9C8F);
      for (final line in rects) {
        final r = scaled(line);
        canvas.drawRect(r.inflate(r.height * 0.04), paint);
      }
    }
  }

  /// 波浪线：从 [left] 到 [right]，中线在 [y]，[h] 是字高
  static Path _wave(double left, double right, double y, double h) {
    final amp = h * 0.07, step = max(2.0, h * 0.22);
    final path = Path()..moveTo(left, y);
    var x = left;
    var up = true;
    while (x < right) {
      final next = min(right, x + step);
      path.quadraticBezierTo(
        (x + next) / 2,
        y + (up ? -amp : amp) * 2,
        next,
        y,
      );
      x = next;
      up = !up;
    }
    return path;
  }

  @override
  bool shouldRepaint(_DecorPainter old) =>
      old.decor != decor || old.page != page;
}

/// 两种翻页方式共用的接口：阅读页通过它翻页、跳页、把屏幕上的点换算成页面上的位置、
/// 在用编辑工具时用两根手指缩放拖动。
abstract class PdfSurface {
  /// 现在是第几页（上下连续时是屏幕中间那一页）
  int get current;

  bool get zoomed;

  /// 这一层的大小（屏幕上 PDF 占的地方）
  Size get viewSize;

  /// 放大、拖动、滚动了：框选的把手跟着走
  Listenable get moved;

  void jumpTo(int page, {Rect? focus});

  /// 往后（1）或往前（-1）翻一页 / 滚一屏；到头了返回 false
  bool turn(int dir);

  /// 屏幕上的点（这一层自己的坐标）落在哪一页的什么位置（0–1）
  (int, Offset)? locate(Offset point);

  /// 一页在屏幕上的位置（这一层自己的坐标；不在屏幕上时可能在外面）
  Rect? pageRect(int page);

  /// 用编辑工具时两根手指缩放拖动：[scale] 这一下放大了几倍、以 [focal] 为中心，再平移 [pan]
  void transformBy(double scale, Offset focal, Offset pan);

  /// 双击：放大到 2.5 倍 / 还原（固定了宽度时还原到固定的宽度）
  void toggleZoom(Offset at);

  /// 自动阅读：往后滚 [dy]（只有连续滚动时有用）；到底了返回 false
  bool scrollBy(double dy);
}

/// 固定的左右范围（页宽的比例，0–1）：缩到最小时这一段正好铺满屏幕宽，左右的空白不再露出来。
/// 每本书记一个（同一本书的页边距一般一样），翻页方式两种都用它。
class PdfCrop {
  const PdfCrop(this.left, this.right);

  final double left;
  final double right;

  double get width => right - left;

  @override
  bool operator ==(Object other) =>
      other is PdfCrop && other.left == left && other.right == right;

  @override
  int get hashCode => Object.hash(left, right);

  Map<String, Object?> toJson() => {
    'l': (left * 10000).round(),
    'r': (right * 10000).round(),
  };

  static PdfCrop? fromJson(Object? j) {
    if (j is! Map) return null;
    final l = j['l'], r = j['r'];
    if (l is! num || r is! num) return null;
    final left = (l / 10000).clamp(0.0, 1.0),
        right = (r / 10000).clamp(0.0, 1.0);
    // 太窄的不算（误操作）
    if (right - left < 0.2) return null;
    return PdfCrop(left.toDouble(), right.toDouble());
  }

  /// 现在屏幕上看得到的左右范围（[page] 是这一页在屏幕上的位置）；整页都看得到时返回 null
  static PdfCrop? visible(Rect page, Size view) {
    if (page.width <= 0) return null;
    final left = ((0 - page.left) / page.width).clamp(0.0, 1.0);
    final right = ((view.width - page.left) / page.width).clamp(0.0, 1.0);
    if (right - left > 0.98 || right - left < 0.2) return null;
    return PdfCrop(left, right);
  }
}

/// 放大倍数限制在 [minScale]–[maxScale]，平移限制在 [region]（内容里的一块）盖满屏幕的范围里；
/// [region] 比屏幕小时居中
Matrix4 clampTransform(
  Matrix4 m,
  Size view,
  Rect region, {
  double minScale = 1,
  double maxScale = 4,
}) {
  final s = m
      .getMaxScaleOnAxis()
      .clamp(minScale, max(minScale, maxScale))
      .toDouble();
  var tx = m.getTranslation().x, ty = m.getTranslation().y;
  final l = region.left * s, r = region.right * s;
  final t = region.top * s, b = region.bottom * s;
  tx = r - l <= view.width
      ? (view.width - (r - l)) / 2 - l
      : tx.clamp(view.width - r, -l).toDouble();
  ty = b - t <= view.height
      ? (view.height - (b - t)) / 2 - t
      : ty.clamp(view.height - b, -t).toDouble();
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(s, s, 1, 1);
}

Matrix4 _scaled(
  Matrix4 m,
  double scale,
  Offset focal,
  Offset pan, {
  double minScale = 1,
  double maxScale = 4,
}) {
  final s0 = m.getMaxScaleOnAxis();
  final s1 = (s0 * scale).clamp(minScale, max(minScale, maxScale)).toDouble();
  final k = s1 / s0;
  final t = m.getTranslation();
  // 以 focal 为中心放大：focal 这一点在屏幕上不动
  final tx = focal.dx - (focal.dx - t.x) * k + pan.dx;
  final ty = focal.dy - (focal.dy - t.y) * k + pan.dy;
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(s1, s1, 1, 1);
}

/// 固定了宽度时最大还能再放大到最小倍数的几倍
const _zoomRange = 3.0;

/// 一页放进 [box] 里（整页放下，上下或左右留边）
Size fitPage(ui.Size page, Size box) {
  final aspect = page.width <= 0 || page.height <= 0
      ? 0.7
      : page.width / page.height;
  var w = box.width, h = w / aspect;
  if (h > box.height) {
    h = box.height;
    w = h * aspect;
  }
  return Size(w, h);
}

// ---------------- 左右翻页 ----------------

/// 拖动松手后的减速（和 InteractiveViewer 一样）
const _kDrag = 0.0000135;

/// 左右一页一页翻：每页自己能放大，放大了拖到边上再划才翻页。
///
/// 翻页、拖动、双指缩放都由同一个手势识别器处理：以前 PageView 的左右拖动和每页
/// InteractiveViewer 的缩放是两个识别器抢手势，双指放大时手指稍微横着动一点就被当成翻页，
/// 经常缩放不了。
class PdfPagedSurface extends StatefulWidget {
  const PdfPagedSurface({
    super.key,
    required this.engine,
    required this.images,
    required this.decor,
    required this.initialPage,
    required this.interactive,
    required this.onPage,
    this.tint,
    this.crop,
    this.onZoomed,
    this.rtl = false,
  });

  final PdfEngine engine;
  final PdfImages images;
  final PdfDecor decor;
  final int initialPage;

  /// 从右往左读：下一页在左边，往右划翻到下一页
  final bool rtl;

  /// 固定的左右范围（null：缩到最小是整页）
  final PdfCrop? crop;

  /// 用户放大、缩小了（双指、双击）：阅读页在右上角给出"固定宽度"
  final VoidCallback? onZoomed;

  /// false：在用编辑工具，单指交给工具（不翻页、不拖动），双指由工具层调 [PdfSurface.transformBy]
  final bool interactive;
  final ValueChanged<int> onPage;
  final ColorFilter? tint;

  @override
  State<PdfPagedSurface> createState() => PdfPagedSurfaceState();
}

/// 一次手势在做什么：翻页（左右拖）、拖动这一页、双指缩放
enum _Gesture { page, pan, zoom }

class PdfPagedSurfaceState extends State<PdfPagedSurface>
    with SingleTickerProviderStateMixin
    implements PdfSurface {
  late final _pages = PageController(
    initialPage: _clampPage(widget.initialPage),
  );
  late int _current = _clampPage(widget.initialPage);
  final _zooms = <int, TransformationController>{};
  final _moved = _Ping();
  Size _view = Size.zero;

  int get _count => widget.engine.pageCount;

  int _clampPage(int page) => page.clamp(0, max(0, _count - 1));

  PdfCrop? get _crop => widget.crop;

  TransformationController _zoomOf(int page) => _zooms.putIfAbsent(page, () {
    final c = TransformationController(_base(page));
    c.addListener(_moved.ping);
    return c;
  });

  @override
  void didUpdateWidget(PdfPagedSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.crop != widget.crop) {
      // 固定 / 恢复了宽度：每页回到新的最小倍数
      for (final e in _zooms.entries) {
        e.value.value = _base(e.key);
      }
    }
  }

  @override
  void dispose() {
    _fling?.dispose();
    _pages.dispose();
    for (final c in _zooms.values) {
      c.dispose();
    }
    _moved.dispose();
    super.dispose();
  }

  @override
  int get current => _current;

  @override
  Size get viewSize => _view;

  @override
  Listenable get moved => _moved;

  @override
  bool get zoomed => _zoomedAt(_current);

  bool _zoomedAt(int i) =>
      _zoomOf(i).value.getMaxScaleOnAxis() > _minScale(i) * 1.01;

  /// 这一页不放大时在屏幕上的大小、位置：整页放进屏幕居中
  Rect _fit(int i) {
    final s = fitPage(widget.engine.pageSizes[i], _view);
    return Rect.fromLTWH(
      (_view.width - s.width) / 2,
      (_view.height - s.height) / 2,
      s.width,
      s.height,
    );
  }

  double _minScale(int i) {
    final crop = _crop;
    if (crop == null || _view.isEmpty) return 1;
    return max(1, _view.width / (_fit(i).width * crop.width));
  }

  double _maxScale(int i) => max(4, _minScale(i) * _zoomRange);

  /// 拖动的范围：没固定宽度时是屏幕，固定了是这一页上固定的那一段
  Rect _region(int i) {
    if (_view.isEmpty) return Offset.zero & _view;
    final f = _fit(i);
    final crop = _crop;
    if (crop == null) return Offset.zero & _view;
    return Rect.fromLTRB(
      f.left + crop.left * f.width,
      f.top,
      f.left + crop.right * f.width,
      f.bottom,
    );
  }

  Matrix4 _clamp(int i, Matrix4 m) => clampTransform(
    m,
    _view,
    _region(i),
    minScale: _minScale(i),
    maxScale: _maxScale(i),
  );

  /// 翻到一页时的样子：没固定宽度是整页；固定了是固定的那一段铺满宽、从页顶开始（从后面翻回来时停在页底）
  Matrix4 _base(int i, {bool bottom = false}) {
    if (_view.isEmpty) return Matrix4.identity();
    final k = _minScale(i);
    final r = _region(i);
    return _clamp(
      i,
      Matrix4.identity()
        ..translateByDouble(
          -r.left * k,
          bottom ? _view.height - r.bottom * k : -r.top * k,
          0,
          1,
        )
        ..scaleByDouble(k, k, 1, 1),
    );
  }

  /// 从后面翻回来时停在这一页的底部（接着往上看）
  bool _arriveAtBottom = false;

  void _onPage(int i) {
    if (i == _current) return;
    final back = _arriveAtBottom;
    _arriveAtBottom = false;
    // 翻走的那一页回到不放大
    final was = _current;
    _zooms[was]?.value = _base(was);
    _zooms[i]?.value = _base(i, bottom: back);
    setState(() => _current = i);
    widget.onPage(i);
  }

  @override
  void jumpTo(int page, {Rect? focus}) {
    if (!_pages.hasClients) return;
    final i = _clampPage(page);
    _pages.jumpToPage(i);
    _onPage(i);
  }

  /// 这一页在屏幕上能不能往 [dir] 方向（1 往下、-1 往上）再挪一屏
  bool _canScroll(int dir) {
    final c = _zoomOf(_current);
    final before = c.value.getTranslation().y;
    final moved = _clamp(
      _current,
      c.value.clone()..leftTranslateByDouble(0, -dir * 1.0, 0, 1),
    );
    return (moved.getTranslation().y - before).abs() > 0.5;
  }

  @override
  bool turn(int dir) {
    // 这一页比屏幕高（固定了宽度）：先在这一页里往下 / 往上挪一屏，到头了再翻
    if (!_view.isEmpty && _canScroll(dir)) {
      final c = _zoomOf(_current);
      final to = _clamp(
        _current,
        c.value.clone()
          ..leftTranslateByDouble(0, -dir * _view.height * 0.9, 0, 1),
      );
      _animateTo(c, to);
      return true;
    }
    final next = _current + dir;
    if (next < 0 || next >= _count) return false;
    _arriveAtBottom = dir < 0;
    unawaited(
      _pages.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
    return true;
  }

  /// 动画挪到 [to]（翻页时页里往下挪一屏）
  void _animateTo(TransformationController c, Matrix4 to) {
    _stopFling();
    final from = c.value.clone();
    final a = _fling ??= AnimationController(vsync: this);
    a
      ..stop()
      ..duration = const Duration(milliseconds: 220)
      ..value = 0;
    void tick() {
      final t = Curves.easeOutCubic.transform(a.value);
      final m = Matrix4.identity();
      final f = from.getTranslation(), e = to.getTranslation();
      final s = from.getMaxScaleOnAxis();
      m
        ..translateByDouble(f.x + (e.x - f.x) * t, f.y + (e.y - f.y) * t, 0, 1)
        ..scaleByDouble(s, s, 1, 1);
      c.value = m;
    }

    _flingTick = tick;
    a.addListener(tick);
    unawaited(a.forward().whenComplete(() => a.removeListener(tick)));
  }

  @override
  Rect? pageRect(int page) {
    if (_current != page || _view.isEmpty) return null;
    return MatrixUtils.transformRect(_zoomOf(_current).value, _fit(_current));
  }

  @override
  (int, Offset)? locate(Offset point) {
    final r = pageRect(current);
    if (r == null || r.isEmpty) return null;
    return (
      current,
      Offset((point.dx - r.left) / r.width, (point.dy - r.top) / r.height),
    );
  }

  @override
  void transformBy(double scale, Offset focal, Offset pan) {
    final c = _zoomOf(_current);
    final before = c.value.getMaxScaleOnAxis();
    c.value = _clamp(
      _current,
      _scaled(
        c.value,
        scale,
        focal,
        pan,
        minScale: _minScale(_current),
        maxScale: _maxScale(_current),
      ),
    );
    if ((c.value.getMaxScaleOnAxis() - before).abs() > 0.001) {
      widget.onZoomed?.call();
    }
    setState(() {});
  }

  @override
  void toggleZoom(Offset at) {
    final c = _zoomOf(_current);
    if (zoomed) {
      c.value = _base(_current);
    } else {
      c.value = _clamp(
        _current,
        _scaled(
          c.value,
          2.5,
          at,
          Offset.zero,
          minScale: _minScale(_current),
          maxScale: _maxScale(_current),
        ),
      );
    }
    widget.onZoomed?.call();
    setState(() {});
  }

  @override
  bool scrollBy(double dy) => false;

  // ---------------- 手势 ----------------

  _Gesture? _gesture;
  double _lastScale = 1;
  double _startScale = 1;
  double _startX = 0;
  Offset _startFocal = Offset.zero;
  AnimationController? _fling;
  VoidCallback? _flingTick;

  void _stopFling() {
    final a = _fling;
    if (a == null) return;
    a.stop();
    if (_flingTick case final t?) a.removeListener(t);
    _flingTick = null;
  }

  void _onStart(ScaleStartDetails d) {
    _stopFling();
    _gesture = d.pointerCount >= 2 ? _Gesture.zoom : null;
    _lastScale = 1;
    final c = _zoomOf(_current);
    _startScale = c.value.getMaxScaleOnAxis();
    _startX = c.value.getTranslation().x;
    _startFocal = d.localFocalPoint;
  }

  void _onUpdate(ScaleUpdateDetails d) {
    final c = _zoomOf(_current);
    if (d.pointerCount >= 2) {
      if (_gesture == _Gesture.page) _settlePage(0);
      _gesture = _Gesture.zoom;
      final k = d.scale / _lastScale;
      _lastScale = d.scale;
      c.value = _clamp(
        _current,
        _scaled(
          c.value,
          k,
          d.localFocalPoint,
          d.focalPointDelta,
          minScale: _minScale(_current),
          maxScale: _maxScale(_current),
        ),
      );
      return;
    }
    if (_gesture == null) {
      // 一根手指：没放大时横着拖是翻页，竖着拖是在这一页里上下看（固定了宽度时）；放大了就是拖动
      final moved = d.localFocalPoint - _startFocal;
      _gesture = !_zoomedAt(_current) && moved.dx.abs() > moved.dy.abs()
          ? _Gesture.page
          : _Gesture.pan;
    }
    final delta = d.focalPointDelta;
    if (_gesture == _Gesture.page) {
      final pos = _pages.position;
      // 从右往左时 PageView 倒过来排：往右拖是往后翻
      final dx = widget.rtl ? -delta.dx : delta.dx;
      pos.jumpTo(
        (pos.pixels - dx).clamp(pos.minScrollExtent, pos.maxScrollExtent),
      );
    } else if (_gesture == _Gesture.pan) {
      c.value = _clamp(
        _current,
        c.value.clone()..leftTranslateByDouble(delta.dx, delta.dy, 0, 1),
      );
    }
  }

  void _onEnd(ScaleEndDetails d) {
    final g = _gesture;
    _gesture = null;
    // 还有手指在屏幕上（两根松开一根、又按下一根）：这一段手势结束，不甩、不翻页
    final lifted = d.pointerCount == 0;
    final v = lifted ? d.velocity.pixelsPerSecond : Offset.zero;
    final c = _zoomOf(_current);
    switch (g) {
      case _Gesture.page:
        _settlePage(widget.rtl ? -v.dx : v.dx);
      case _Gesture.pan:
        final stuck = (c.value.getTranslation().x - _startX).abs() < 2;
        if (zoomed && stuck && v.dx.abs() > 350 && v.dx.abs() > v.dy.abs()) {
          // 放大了、左右已经拖到头了还在划：翻页
          _turnPage((v.dx < 0) != widget.rtl ? 1 : -1);
        } else if (v.distance > 50) {
          _flingPan(c, v);
        }
      case _Gesture.zoom:
        if ((c.value.getMaxScaleOnAxis() - _startScale).abs() > 0.01) {
          widget.onZoomed?.call();
        }
      case null:
        break;
    }
    setState(() {});
  }

  /// 翻到上一页 / 下一页（不先在页里挪）
  void _turnPage(int dir) {
    final next = _current + dir;
    if (next < 0 || next >= _count) return;
    unawaited(
      _pages.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// 翻页拖到一半松手：快速划过去就翻，否则看拖过了一半没有。
  /// [velocity] 按从左往右算（从右往左时调用方先取反）
  void _settlePage(double velocity) {
    final pos = _pages.position;
    final extent = pos.viewportDimension;
    if (extent <= 0) return;
    final at = pos.pixels / extent;
    var target = at.round();
    if (velocity < -300) target = at.floor() + 1;
    if (velocity > 300) target = at.ceil() - 1;
    target = target.clamp(0, max(0, _count - 1));
    unawaited(
      _pages.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// 拖动松手后接着滑一段、慢慢停下
  void _flingPan(TransformationController c, Offset v) {
    _stopFling();
    final t0 = c.value.getTranslation();
    final sx = FrictionSimulation(_kDrag, t0.x, v.dx);
    final sy = FrictionSimulation(_kDrag, t0.y, v.dy);
    final a = _fling ??= AnimationController(vsync: this);
    final seconds = max(_flingSeconds(v.dx), _flingSeconds(v.dy));
    if (seconds <= 0) return;
    a
      ..duration = Duration(milliseconds: (seconds * 1000).round())
      ..value = 0;
    void tick() {
      final t = a.value * seconds;
      final s = c.value.getMaxScaleOnAxis();
      c.value = _clamp(
        _current,
        Matrix4.identity()
          ..translateByDouble(sx.x(t), sy.x(t), 0, 1)
          ..scaleByDouble(s, s, 1, 1),
      );
    }

    _flingTick = tick;
    a.addListener(tick);
    unawaited(a.forward().whenComplete(() => a.removeListener(tick)));
  }

  /// 按 [v] 的速度甩出去多久停下（速度降到每秒 30 像素以下就算停）
  static double _flingSeconds(double v) {
    if (v.abs() < 30) return 0;
    // FrictionSimulation：v(t) = v0 * drag^t
    return log(30 / v.abs()) / log(_kDrag);
  }

  /// 屏幕上看得到这一页的哪一部分（0–1）
  Rect? _visible(int i, TransformationController c) {
    final f = _fit(i);
    if (f.isEmpty) return null;
    final inv = Matrix4.tryInvert(c.value);
    if (inv == null) return null;
    final seen = MatrixUtils.transformRect(inv, Offset.zero & _view);
    return Rect.fromLTRB(
      (seen.left - f.left) / f.width,
      (seen.top - f.top) / f.height,
      (seen.right - f.left) / f.width,
      (seen.bottom - f.top) / f.height,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.biggest != _view) {
        _view = box.biggest;
        // 第一次知道屏幕大小、转屏：重新摆好
        for (final e in _zooms.entries) {
          e.value.value = _base(e.key);
        }
      }
      final view = PageView.builder(
        controller: _pages,
        reverse: widget.rtl,
        // 翻页由下面的手势识别器拖动 PageController，PageView 自己不认手势
        physics: const NeverScrollableScrollPhysics(),
        onPageChanged: _onPage,
        itemCount: _count,
        itemBuilder: (context, i) {
          final c = _zoomOf(i);
          return ClipRect(
            child: ListenableBuilder(
              listenable: c,
              builder: (context, _) {
                final f = _fit(i);
                return Transform(
                  transform: c.value,
                  child: Stack(
                    children: [
                      Positioned.fromRect(
                        rect: f,
                        child: PdfPageLayer(
                          page: i,
                          images: widget.images,
                          decor: widget.decor,
                          scale: c.value.getMaxScaleOnAxis(),
                          visible: _visible(i, c),
                          tint: widget.tint,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      );
      if (!widget.interactive) return view;
      return RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          ScaleGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
                ScaleGestureRecognizer.new,
                (r) => r
                  ..onStart = _onStart
                  ..onUpdate = _onUpdate
                  ..onEnd = _onEnd,
              ),
        },
        child: view,
      );
    },
  );
}

// ---------------- 上下连续 ----------------

/// 上下连续滚动：整本书竖着排成一长条，一起放大（只画屏幕上看得见的几页）
class PdfScrollSurface extends StatefulWidget {
  const PdfScrollSurface({
    super.key,
    required this.engine,
    required this.images,
    required this.decor,
    required this.initialPage,
    required this.interactive,
    required this.onPage,
    this.tint,
    this.crop,
    this.onZoomed,
    this.horizontal = false,
    this.rtl = false,
  });

  final PdfEngine engine;
  final PdfImages images;
  final PdfDecor decor;
  final int initialPage;
  final bool interactive;
  final ValueChanged<int> onPage;
  final ColorFilter? tint;

  /// 固定的左右范围（null：缩到最小是整页宽）。左右连续时不用（每页整页放进屏幕）
  final PdfCrop? crop;

  /// 用户放大、缩小了（双指、双击）
  final VoidCallback? onZoomed;

  /// 左右连续：一页接一页横着排，每页整页放进屏幕（上下居中），左右滑动着看
  final bool horizontal;

  /// 左右连续时从右往左排：第一页在最右边，往右划往后看（上下连续时不用）
  final bool rtl;

  @override
  State<PdfScrollSurface> createState() => PdfScrollSurfaceState();
}

class PdfScrollSurfaceState extends State<PdfScrollSurface>
    implements PdfSurface {
  final _zoom = TransformationController();

  /// 屏幕中间是第几页
  late int _current = widget.initialPage.clamp(
    0,
    max(0, widget.engine.pageCount - 1),
  );
  Size _view = Size.zero;

  /// 每页在长条上的上边、高（宽都是屏幕宽）。
  /// 左右连续时是每页离开头多远、宽（[_cross] 是每页的上边、高）：从左往右时就是左边，
  /// 从右往左时开头在最右边（见 [_pageBox]、[_fromStart]）
  List<double> _tops = const [];
  List<double> _heights = const [];
  List<(double, double)> _cross = const [];
  double _total = 0;
  double _layoutWidth = -1;
  double _layoutHeight = -1;

  bool get _h => widget.horizontal;

  /// 左右连续、从右往左
  bool get _rtl => _h && widget.rtl;

  /// 长条上横着的位置 [x] 离开头多远（从右往左时从最右边算起）
  double _fromStart(double x) => _rtl ? _total - x : x;

  /// 左右连续时不用固定宽度
  PdfCrop? get _crop => _h ? null : widget.crop;
  bool _positioned = false;

  /// 第一次摆好之前要跳去的地方（从笔记"跳到原文"打开时）：摆好时用它代替 [PdfScrollSurface.initialPage]，
  /// 不然摆好时会跳回上次读到的页，盖掉这次跳转
  VoidCallback? _pendingJump;
  bool _ready = false;

  /// 正在把位置拉回固定宽度的范围里（自己改位置时不再触发）
  bool _fixing = false;

  static const gap = 8.0;

  @override
  void initState() {
    super.initState();
    _zoom
      ..addListener(_keepInCrop)
      ..addListener(_onMoved);
  }

  /// 固定了宽度时，任何移动（包括松手后的惯性滑动）都不能露出切掉的左右空白
  void _keepInCrop() {
    if (_crop == null || _fixing || _tops.isEmpty || _view.isEmpty) {
      return;
    }
    final m = _clamp(_zoom.value);
    if (m == _zoom.value) return;
    _fixing = true;
    _zoom.value = m;
    _fixing = false;
  }

  @override
  void didUpdateWidget(PdfScrollSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.horizontal != widget.horizontal ||
        (_h && oldWidget.rtl != widget.rtl)) {
      // 上下、左右连续换了，或者换了阅读方向：重新排，停在现在这一页
      final keep = current;
      _layoutWidth = -1;
      _zoom.value = Matrix4.identity();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jumpTo(keep);
      });
      return;
    }
    if (oldWidget.crop != widget.crop && !_h) _rebase();
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  double _startScale = 1;

  double get _minScale {
    final crop = _crop;
    if (crop == null || _layoutWidth <= 0 || _view.isEmpty) return 1;
    return max(1, _view.width / (_layoutWidth * crop.width));
  }

  double get _maxScale => max(4, _minScale * _zoomRange);

  /// 拖动的范围：没固定宽度时是整条，固定了是每页上固定的那一段
  Rect get _region {
    final crop = _crop;
    if (crop == null) return Offset.zero & _content;
    return Rect.fromLTRB(
      crop.left * _layoutWidth,
      0,
      crop.right * _layoutWidth,
      _total,
    );
  }

  Matrix4 _clamp(Matrix4 m) => clampTransform(
    m,
    _view,
    _region,
    minScale: _minScale,
    maxScale: _maxScale,
  );

  /// 回到最小倍数（固定的那一段铺满宽），停在现在这一页
  void _rebase() {
    if (_tops.isEmpty || _view.isEmpty) return;
    final k = _minScale;
    final y = _zoom.toScene(Offset(0, _view.height / 2)).dy;
    _zoom.value = _clamp(
      Matrix4.identity()
        ..translateByDouble(-_region.left * k, _view.height / 2 - y * k, 0, 1)
        ..scaleByDouble(k, k, 1, 1),
    );
    setState(() {});
  }

  void _layout(Size view) {
    final width = view.width;
    if (width == _layoutWidth && (!_h || view.height == _layoutHeight)) return;
    final old = _layoutWidth;
    // 宽度变了（转屏、平板开关笔记栏）：保持在同一页
    final keep = _current;
    _layoutWidth = width;
    _layoutHeight = view.height;
    final sizes = widget.engine.pageSizes;
    final tops = <double>[], heights = <double>[];
    final cross = <(double, double)>[];
    var y = 0.0;
    for (final s in sizes) {
      final aspect = s.width <= 0 ? 1.4 : s.height / s.width;
      if (_h) {
        // 整页放进屏幕：宽、高都不超出，上下居中
        final w = min(width, view.height / aspect);
        final ph = w * aspect;
        tops.add(y);
        heights.add(w);
        cross.add(((view.height - ph) / 2, ph));
        y += w + gap;
      } else {
        final h = width * aspect;
        tops.add(y);
        heights.add(h);
        y += h + gap;
      }
    }
    _tops = tops;
    _heights = heights;
    _cross = cross;
    _total = max(0, y - gap);
    if (old >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jumpTo(keep);
      });
    }
  }

  Size get _content =>
      _h ? Size(_total, _layoutHeight) : Size(_layoutWidth, _total);

  /// 第几页在长条上的位置（缩放前）
  Rect _pageBox(int i) => _h
      ? Rect.fromLTWH(
          _rtl ? _total - _tops[i] - _heights[i] : _tops[i],
          _cross[i].$1,
          _heights[i],
          _cross[i].$2,
        )
      : Rect.fromLTWH(0, _tops[i], _layoutWidth, _heights[i]);

  /// 屏幕在长条方向上有多长
  double get _viewMain => _h ? _view.width : _view.height;

  double get _scale => _zoom.value.getMaxScaleOnAxis();

  /// 离开头 y 处是第几页（左右连续时先用 [_fromStart] 换算）
  int _pageAt(double y) {
    var lo = 0, hi = _tops.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (_tops[mid] <= y) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  void _onMoved() {
    if (_tops.isEmpty || _view.isEmpty) return;
    final t = _zoom.value.getTranslation();
    final center = _h
        ? _fromStart((_view.width / 2 - t.x) / _scale)
        : (_view.height / 2 - t.y) / _scale;
    final i = _pageAt(center);
    if (i != _current) {
      _current = i;
      widget.onPage(i);
    }
  }

  @override
  int get current => _current;

  @override
  Listenable get moved => _zoom;

  @override
  bool get zoomed => _scale > _minScale * 1.01;

  @override
  Size get viewSize => _view;

  @override
  void jumpTo(int page, {Rect? focus}) {
    if (!_ready || _tops.isEmpty || _view.isEmpty) {
      _pendingJump = () => jumpTo(page, focus: focus);
      return;
    }
    _jump(page.clamp(0, _tops.length - 1), focus);
  }

  void _jump(int page, Rect? focus) {
    final s = _scale;
    final t = _zoom.value.getTranslation();
    if (_h) {
      // 这一页在屏幕上左右居中（放大了时从这一页开头那一边看起）
      final box = _pageBox(page);
      var x = box.left;
      if (s * box.width < _view.width) {
        x -= (_view.width / s - box.width) / 2;
      } else if (focus != null) {
        x += focus.left * box.width - _view.width / 3 / s;
      } else if (_rtl) {
        // 从右往左：放大了从这一页的右边看起
        x = box.right - _view.width / s;
      }
      _zoom.value = _clamp(
        Matrix4.identity()
          ..translateByDouble(-x * s, t.y, 0, 1)
          ..scaleByDouble(s, s, 1, 1),
      );
    } else {
      var y = _tops[page];
      if (focus != null) {
        // 让框住的地方出现在屏幕上三分之一处
        y += focus.top * _heights[page] - _view.height / 3 / s;
      }
      _zoom.value = _clamp(
        Matrix4.identity()
          ..translateByDouble(t.x, -y * s, 0, 1)
          ..scaleByDouble(s, s, 1, 1),
      );
    }
    if (page != _current) {
      _current = page;
      widget.onPage(page);
    }
    _onMoved();
    setState(() {});
  }

  @override
  bool turn(int dir) {
    if (!_h || zoomed) return scrollBy(dir * _viewMain * 0.9);
    // 左右连续、没放大：翻到上一页 / 下一页（整页居中）
    final next = _current + dir;
    if (next < 0 || next >= _tops.length) return false;
    jumpTo(next);
    return true;
  }

  @override
  bool scrollBy(double dy) {
    final before = _zoom.value.getTranslation();
    _zoom.value = _clamp(
      _zoom.value.clone()
        ..leftTranslateByDouble(_h ? (_rtl ? dy : -dy) : 0, _h ? 0 : -dy, 0, 1),
    );
    setState(() {});
    final after = _zoom.value.getTranslation();
    return ((_h ? after.x - before.x : after.y - before.y)).abs() > 0.1;
  }

  @override
  Rect? pageRect(int page) {
    if (_tops.isEmpty || page < 0 || page >= _tops.length) return null;
    return MatrixUtils.transformRect(_zoom.value, _pageBox(page));
  }

  @override
  (int, Offset)? locate(Offset point) {
    if (_tops.isEmpty) return null;
    final scene = _zoom.toScene(point);
    final i = _pageAt(_h ? _fromStart(scene.dx) : scene.dy);
    final box = _pageBox(i);
    return (
      i,
      Offset(
        (scene.dx - box.left) / box.width,
        (scene.dy - box.top) / box.height,
      ),
    );
  }

  @override
  void transformBy(double scale, Offset focal, Offset pan) {
    final before = _scale;
    _zoom.value = _clamp(
      _scaled(
        _zoom.value,
        scale,
        focal,
        pan,
        minScale: _minScale,
        maxScale: _maxScale,
      ),
    );
    if ((_scale - before).abs() > 0.001) widget.onZoomed?.call();
    setState(() {});
  }

  @override
  void toggleZoom(Offset at) {
    if (zoomed) {
      // 回到最小倍数，点的那一行留在原处
      final k = _minScale;
      final scene = _zoom.toScene(at);
      _zoom.value = _clamp(
        _h
            ? (Matrix4.identity()
                ..translateByDouble(at.dx - scene.dx * k, 0, 0, 1)
                ..scaleByDouble(k, k, 1, 1))
            : (Matrix4.identity()
                ..translateByDouble(
                  -_region.left * k,
                  at.dy - scene.dy * k,
                  0,
                  1,
                )
                ..scaleByDouble(k, k, 1, 1)),
      );
      widget.onZoomed?.call();
    } else {
      transformBy(2.5, at, Offset.zero);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _view = box.biggest;
      _layout(box.biggest);
      if (!_positioned) {
        _positioned = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _ready = true;
          if (_crop != null) _rebase();
          final pending = _pendingJump;
          _pendingJump = null;
          (pending ?? () => jumpTo(widget.initialPage))();
        });
      }
      return InteractiveViewer.builder(
        transformationController: _zoom,
        minScale: _minScale,
        maxScale: _maxScale,
        panEnabled: widget.interactive,
        scaleEnabled: widget.interactive,
        // 固定了宽度、没再放大时左右已经铺满：只能上下拖，不会左右晃
        panAxis: _h
            ? (zoomed ? PanAxis.free : PanAxis.horizontal)
            : (_crop != null && !zoomed ? PanAxis.vertical : PanAxis.free),
        boundaryMargin: EdgeInsets.zero,
        onInteractionStart: (_) => _startScale = _scale,
        onInteractionUpdate: (_) {
          if (_crop != null) _zoom.value = _clamp(_zoom.value);
        },
        onInteractionEnd: (_) {
          if ((_scale - _startScale).abs() > 0.01) widget.onZoomed?.call();
          setState(() {});
        },
        builder: (context, viewport) {
          final xs = [
            viewport.point0.x,
            viewport.point1.x,
            viewport.point2.x,
            viewport.point3.x,
          ];
          final ys = [
            viewport.point0.y,
            viewport.point1.y,
            viewport.point2.y,
            viewport.point3.y,
          ];
          final rect = Rect.fromLTRB(
            xs.reduce(min),
            ys.reduce(min),
            xs.reduce(max),
            ys.reduce(max),
          );
          final a = _pageAt(_h ? _fromStart(rect.left) : rect.top);
          final b = _pageAt(_h ? _fromStart(rect.right) : rect.bottom);
          final first = min(a, b), last = max(a, b);
          final content = _content;
          return SizedBox(
            width: content.width,
            height: content.height,
            child: Stack(
              children: [
                for (var i = first; i <= last; i++)
                  Positioned.fromRect(
                    key: ValueKey(i),
                    rect: _pageBox(i),
                    child: PdfPageLayer(
                      page: i,
                      images: widget.images,
                      decor: widget.decor,
                      scale: _scale,
                      visible: _seenIn(_pageBox(i), rect),
                      tint: widget.tint,
                    ),
                  ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// 屏幕上看得到的范围（[seen]，长条上的坐标）落在 [box] 的哪一部分（0–1）
Rect _seenIn(Rect box, Rect seen) => Rect.fromLTRB(
  (seen.left - box.left) / box.width,
  (seen.top - box.top) / box.height,
  (seen.right - box.left) / box.width,
  (seen.bottom - box.top) / box.height,
);

/// 页面缩放 / 拖动了：通知外面（框选的把手、摘录框要跟着动）
class _Ping extends ChangeNotifier {
  void ping() => notifyListeners();
}
