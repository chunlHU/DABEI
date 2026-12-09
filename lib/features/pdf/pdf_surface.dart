import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'engine/pdf_engine.dart';
import 'pdf_ink.dart';

/// 渲染好的页面图片：按（页、宽度）缓存最近几张；同一张同时只渲染一次。
class PdfImages {
  PdfImages(this.engine);

  final PdfEngine engine;

  // Map 字面量按放进去的先后排序：最前面的是最久没用的
  final _cache = <(int, int), ui.Image>{};
  final _pending = <(int, int), Future<ui.Image?>>{};
  bool _disposed = false;

  static const _keep = 10;

  /// 拿到一张图片（调用方用完要 dispose 自己这一份）
  Future<ui.Image?> get(int page, int width) async {
    final key = (page, width);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit.clone();
    }
    final img = await (_pending[key] ??= _render(page, width));
    if (img == null || _disposed) return null;
    return img.clone();
  }

  Future<ui.Image?> _render(int page, int width) async {
    final key = (page, width);
    try {
      final img = await engine.renderPage(page, width);
      if (_disposed) {
        img.dispose();
        return null;
      }
      _cache[key] = img;
      while (_cache.length > _keep) {
        _cache.remove(_cache.keys.first)?.dispose();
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
  }
}

/// 页面上框选摘录的位置（淡淡的框，点一下打开这条笔记）
class PdfBox {
  const PdfBox(this.noteId, this.rect, this.color);

  final String noteId;
  final Rect rect;
  final Color color;
}

/// 画在页面上的东西：涂鸦、摘录框、正在框选的框、刚跳过来时闪一下的框。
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

/// 一页：按显示大小（和放大倍数）渲染图片，上面画摘录框、涂鸦。
class PdfPageLayer extends StatefulWidget {
  const PdfPageLayer({
    super.key,
    required this.page,
    required this.images,
    required this.decor,
    required this.scale,
    this.tint,
  });

  final int page;
  final PdfImages images;
  final PdfDecor decor;

  /// 现在放大了几倍（放大后渲染一张更清楚的）
  final double scale;
  final ColorFilter? tint;

  @override
  State<PdfPageLayer> createState() => _PdfPageLayerState();
}

class _PdfPageLayerState extends State<PdfPageLayer> {
  ui.Image? _image;
  int _width = 0;
  int _wanted = 0;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  /// 要多宽的图片：按 128 像素取整（缓存更容易命中），最宽 4096
  void _want(int px) {
    final w = ((px + 127) ~/ 128 * 128).clamp(128, 4096);
    if (w <= _width || w == _wanted) return;
    _wanted = w;
    unawaited(
      widget.images.get(widget.page, w).then((img) {
        if (img == null) return;
        if (!mounted || w < _width) {
          img.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = img;
          _width = w;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      _want((box.maxWidth * dpr * min(widget.scale, 3)).round());
      final img = _image;
      Widget page = img == null
          ? const ColoredBox(color: Colors.white)
          : RawImage(
              image: img,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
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

  /// 自动阅读：往下滚 [dy]（只有上下连续时有用）；到底了返回 false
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

/// 左右一页一页翻：每页自己能放大（放大时不能翻页）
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
  });

  final PdfEngine engine;
  final PdfImages images;
  final PdfDecor decor;
  final int initialPage;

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

class PdfPagedSurfaceState extends State<PdfPagedSurface>
    implements PdfSurface {
  late final _pages = PageController(initialPage: widget.initialPage);
  late int _current = widget.initialPage;
  final _zooms = <int, TransformationController>{};
  final _moved = _Ping();
  Size _view = Size.zero;

  /// 手势开始时的倍数、左右位置：看是不是缩放了、是不是在边上往左右划（翻页）
  double _startScale = 1;
  double _startX = 0;

  TransformationController _zoomOf(int page) => _zooms.putIfAbsent(page, () {
    final c = TransformationController(_base(page));
    c
      ..addListener(() => _keepInCrop(page, c))
      ..addListener(_moved.ping);
    return c;
  });

  bool _fixing = false;

  /// 固定了宽度时，任何移动（包括松手后的惯性滑动）都不能露出切掉的左右空白
  void _keepInCrop(int page, TransformationController c) {
    if (widget.crop == null || _fixing || _view.isEmpty) return;
    final m = _clamp(page, c.value);
    if (m == c.value) return;
    _fixing = true;
    c.value = m;
    _fixing = false;
  }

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

  bool _zoomedAt(int page) =>
      _zoomOf(page).value.getMaxScaleOnAxis() > _minScale(page) * 1.01;

  /// 这一页不放大时在屏幕上的大小、位置
  Rect _fit(int page) {
    final s = fitPage(widget.engine.pageSizes[page], _view);
    return Rect.fromLTWH(
      (_view.width - s.width) / 2,
      (_view.height - s.height) / 2,
      s.width,
      s.height,
    );
  }

  double _minScale(int page) {
    final crop = widget.crop;
    if (crop == null || _view.isEmpty) return 1;
    return max(1, _view.width / (_fit(page).width * crop.width));
  }

  double _maxScale(int page) => max(4, _minScale(page) * _zoomRange);

  /// 拖动的范围：没固定宽度时是整个屏幕，固定了是这一页上固定的那一段
  Rect _region(int page) {
    final crop = widget.crop;
    if (crop == null || _view.isEmpty) return Offset.zero & _view;
    final f = _fit(page);
    return Rect.fromLTRB(
      f.left + crop.left * f.width,
      f.top,
      f.left + crop.right * f.width,
      f.bottom,
    );
  }

  Matrix4 _clamp(int page, Matrix4 m) => clampTransform(
    m,
    _view,
    _region(page),
    minScale: _minScale(page),
    maxScale: _maxScale(page),
  );

  /// 翻到一页时的样子：没固定宽度是整页；固定了是固定的那一段铺满宽、从页顶开始
  Matrix4 _base(int page) {
    if (widget.crop == null || _view.isEmpty) return Matrix4.identity();
    final k = _minScale(page);
    final r = _region(page);
    return _clamp(
      page,
      Matrix4.identity()
        ..translateByDouble(-r.left * k, -r.top * k, 0, 1)
        ..scaleByDouble(k, k, 1, 1),
    );
  }

  void _onPage(int i) {
    // 翻走的那一页回到不放大
    _zooms[_current]?.value = _base(_current);
    _zooms[i]?.value = _base(i);
    setState(() => _current = i);
    widget.onPage(i);
  }

  @override
  void jumpTo(int page, {Rect? focus}) {
    if (!_pages.hasClients) return;
    _pages.jumpToPage(page);
    if (page != _current) _onPage(page);
  }

  @override
  bool turn(int dir) {
    final next = _current + dir;
    if (next < 0 || next >= widget.engine.pageCount) return false;
    unawaited(
      _pages.animateToPage(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
    return true;
  }

  @override
  Rect? pageRect(int page) {
    if (page != _current || _view.isEmpty) return null;
    return MatrixUtils.transformRect(_zoomOf(page).value, _fit(page));
  }

  @override
  (int, Offset)? locate(Offset point) {
    final r = pageRect(_current);
    if (r == null || r.isEmpty) return null;
    return (
      _current,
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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.biggest != _view) {
        final first = _view.isEmpty;
        _view = box.biggest;
        // 第一次知道屏幕大小、转屏：按固定的宽度重新摆好
        if (!first || widget.crop != null) {
          for (final e in _zooms.entries) {
            e.value.value = _base(e.key);
          }
        }
      }
      final locked = widget.crop != null;
      return PageView.builder(
        controller: _pages,
        // 固定了宽度、没再放大时：页面只能上下拖（见下面的 panAxis），左右划还是照常翻页
        physics: !widget.interactive || zoomed
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        onPageChanged: _onPage,
        itemCount: widget.engine.pageCount,
        itemBuilder: (context, i) {
          final c = _zoomOf(i);
          final s = fitPage(widget.engine.pageSizes[i], box.biggest);
          return InteractiveViewer(
            transformationController: c,
            minScale: _minScale(i),
            maxScale: _maxScale(i),
            panEnabled:
                widget.interactive &&
                (locked || c.value.getMaxScaleOnAxis() > 1.01),
            panAxis: locked && !_zoomedAt(i) ? PanAxis.vertical : PanAxis.free,
            scaleEnabled: widget.interactive,
            onInteractionStart: (_) {
              _startScale = c.value.getMaxScaleOnAxis();
              _startX = c.value.getTranslation().x;
            },
            onInteractionUpdate: (_) {
              if (locked) c.value = _clamp(i, c.value);
            },
            onInteractionEnd: (d) {
              final scale = c.value.getMaxScaleOnAxis();
              if ((scale - _startScale).abs() > 0.01) {
                widget.onZoomed?.call();
              } else if (locked && _zoomedAt(i) && d.pointerCount <= 1) {
                // 左右已经拖到头了还在划：翻页
                final v = d.velocity.pixelsPerSecond;
                final stuck = (c.value.getTranslation().x - _startX).abs() < 2;
                if (stuck && v.dx.abs() > 350 && v.dx.abs() > v.dy.abs()) {
                  turn(v.dx < 0 ? 1 : -1);
                }
              }
              setState(() {});
            },
            child: SizedBox(
              width: box.maxWidth,
              height: box.maxHeight,
              child: Center(
                child: SizedBox(
                  width: s.width,
                  height: s.height,
                  child: ListenableBuilder(
                    listenable: c,
                    builder: (context, _) => PdfPageLayer(
                      page: i,
                      images: widget.images,
                      decor: widget.decor,
                      scale: c.value.getMaxScaleOnAxis(),
                      tint: widget.tint,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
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

  @override
  State<PdfScrollSurface> createState() => PdfScrollSurfaceState();
}

class PdfScrollSurfaceState extends State<PdfScrollSurface>
    implements PdfSurface {
  final _zoom = TransformationController();
  late int _current = widget.initialPage;
  Size _view = Size.zero;

  /// 每页在长条上的上边、高（宽都是屏幕宽）。
  /// 左右连续时是每页的左边、宽（[_cross] 是每页的上边、高）
  List<double> _tops = const [];
  List<double> _heights = const [];
  List<(double, double)> _cross = const [];
  double _total = 0;
  double _layoutWidth = -1;
  double _layoutHeight = -1;

  bool get _h => widget.horizontal;

  /// 左右连续时不用固定宽度
  PdfCrop? get _crop => _h ? null : widget.crop;
  bool _positioned = false;

  /// 第一次摆好之前要跳去的地方（从笔记"跳到原文"打开时）：摆好时用它代替 [PdfScrollSurface.initialPage]，
  /// 不然摆好时会跳回上次读到的页，盖掉这次跳转
  (int, Rect?)? _pendingJump;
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
    if (oldWidget.horizontal != widget.horizontal) {
      // 上下、左右连续换了：重新排，停在现在这一页
      final keep = _current;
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
        // 整页放进屏幕：宽、高都不超出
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
      ? Rect.fromLTWH(_tops[i], _cross[i].$1, _heights[i], _cross[i].$2)
      : Rect.fromLTWH(0, _tops[i], _layoutWidth, _heights[i]);

  /// 屏幕在长条方向上有多长
  double get _viewMain => _h ? _view.width : _view.height;

  double get _scale => _zoom.value.getMaxScaleOnAxis();

  /// 长条上第 y 处是第几页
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
        ? (_view.width / 2 - t.x) / _scale
        : (_view.height / 2 - t.y) / _scale;
    final p = _pageAt(center);
    if (p != _current) {
      _current = p;
      widget.onPage(p);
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
      _pendingJump = (page, focus);
      return;
    }
    final s = _scale;
    final t = _zoom.value.getTranslation();
    if (_h) {
      // 这一页在屏幕上左右居中（放大了时从这一页的左边看起）
      final box = _pageBox(page);
      var x = box.left;
      if (s * box.width < _view.width) {
        x -= (_view.width / s - box.width) / 2;
      } else if (focus != null) {
        x += focus.left * box.width - _view.width / 3 / s;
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
    _current = page;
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
        ..leftTranslateByDouble(_h ? -dy : 0, _h ? 0 : -dy, 0, 1),
    );
    setState(() {});
    final after = _zoom.value.getTranslation();
    return ((_h ? after.x - before.x : after.y - before.y)).abs() > 0.1;
  }

  @override
  Rect? pageRect(int page) {
    if (_tops.isEmpty) return null;
    return MatrixUtils.transformRect(_zoom.value, _pageBox(page));
  }

  @override
  (int, Offset)? locate(Offset point) {
    if (_tops.isEmpty) return null;
    final scene = _zoom.toScene(point);
    final page = _pageAt(_h ? scene.dx : scene.dy);
    final box = _pageBox(page);
    return (
      page,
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
          final (page, focus) = _pendingJump ?? (widget.initialPage, null);
          _pendingJump = null;
          jumpTo(page, focus: focus);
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
          final first = _pageAt(_h ? rect.left : rect.top);
          final last = _pageAt(_h ? rect.right : rect.bottom);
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

/// 页面缩放 / 拖动了：通知外面（框选的把手、摘录框要跟着动）
class _Ping extends ChangeNotifier {
  void ping() => notifyListeners();
}
