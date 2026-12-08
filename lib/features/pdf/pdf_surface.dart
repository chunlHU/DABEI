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

  /// 正在框选的框
  (int, Rect)? selection;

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
    if (decor.selection case (final p, final rect) when p == page) {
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

  /// 双击：放大到 2.5 倍 / 还原
  void toggleZoom(Offset at);

  /// 自动阅读：往下滚 [dy]（只有上下连续时有用）；到底了返回 false
  bool scrollBy(double dy);
}

/// 放大倍数、平移限制在内容盖满屏幕的范围里
Matrix4 clampTransform(Matrix4 m, Size view, Size content) {
  final s = m.getMaxScaleOnAxis().clamp(1.0, 4.0);
  var tx = m.getTranslation().x, ty = m.getTranslation().y;
  final w = content.width * s, h = content.height * s;
  tx = w <= view.width ? (view.width - w) / 2 : tx.clamp(view.width - w, 0.0);
  ty = h <= view.height
      ? (view.height - h) / 2
      : ty.clamp(view.height - h, 0.0);
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(s, s, 1, 1);
}

Matrix4 _scaled(Matrix4 m, double scale, Offset focal, Offset pan) {
  final s0 = m.getMaxScaleOnAxis();
  final s1 = (s0 * scale).clamp(1.0, 4.0);
  final k = s1 / s0;
  final t = m.getTranslation();
  // 以 focal 为中心放大：focal 这一点在屏幕上不动
  final tx = focal.dx - (focal.dx - t.x) * k + pan.dx;
  final ty = focal.dy - (focal.dy - t.y) * k + pan.dy;
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(s1, s1, 1, 1);
}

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
  });

  final PdfEngine engine;
  final PdfImages images;
  final PdfDecor decor;
  final int initialPage;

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

  TransformationController _zoomOf(int page) => _zooms.putIfAbsent(page, () {
    final c = TransformationController();
    c.addListener(_moved.ping);
    return c;
  });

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
  Listenable get moved => _moved;

  @override
  bool get zoomed => _zoomOf(_current).value.getMaxScaleOnAxis() > 1.01;

  void _onPage(int i) {
    // 翻走的那一页回到不放大
    _zooms[_current]?.value = Matrix4.identity();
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

  /// 当前页（未放大时）在屏幕上的位置
  Rect _baseRect(int page) {
    final s = fitPage(widget.engine.pageSizes[page], _view);
    return Rect.fromLTWH(
      (_view.width - s.width) / 2,
      (_view.height - s.height) / 2,
      s.width,
      s.height,
    );
  }

  @override
  Rect? pageRect(int page) {
    if (page != _current || _view.isEmpty) return null;
    return MatrixUtils.transformRect(_zoomOf(page).value, _baseRect(page));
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
    c.value = clampTransform(_scaled(c.value, scale, focal, pan), _view, _view);
    setState(() {});
  }

  @override
  void toggleZoom(Offset at) {
    final c = _zoomOf(_current);
    if (c.value.getMaxScaleOnAxis() > 1.01) {
      c.value = Matrix4.identity();
    } else {
      c.value = clampTransform(
        _scaled(Matrix4.identity(), 2.5, at, Offset.zero),
        _view,
        _view,
      );
    }
    setState(() {});
  }

  @override
  bool scrollBy(double dy) => false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _view = box.biggest;
      return PageView.builder(
        controller: _pages,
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
            minScale: 1,
            maxScale: 4,
            panEnabled:
                widget.interactive && c.value.getMaxScaleOnAxis() > 1.01,
            scaleEnabled: widget.interactive,
            onInteractionEnd: (_) => setState(() {}),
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
  });

  final PdfEngine engine;
  final PdfImages images;
  final PdfDecor decor;
  final int initialPage;
  final bool interactive;
  final ValueChanged<int> onPage;
  final ColorFilter? tint;

  @override
  State<PdfScrollSurface> createState() => PdfScrollSurfaceState();
}

class PdfScrollSurfaceState extends State<PdfScrollSurface>
    implements PdfSurface {
  final _zoom = TransformationController();
  late int _current = widget.initialPage;
  Size _view = Size.zero;

  /// 每页在长条上的上边、高（宽都是屏幕宽）
  List<double> _tops = const [];
  List<double> _heights = const [];
  double _total = 0;
  double _layoutWidth = -1;
  bool _positioned = false;

  static const gap = 8.0;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onMoved);
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _layout(double width) {
    if (width == _layoutWidth) return;
    final old = _layoutWidth;
    // 宽度变了（转屏、平板开关笔记栏）：保持在同一页
    final keep = _current;
    _layoutWidth = width;
    final sizes = widget.engine.pageSizes;
    final tops = <double>[], heights = <double>[];
    var y = 0.0;
    for (final s in sizes) {
      final h = s.width <= 0 ? width * 1.4 : width * s.height / s.width;
      tops.add(y);
      heights.add(h);
      y += h + gap;
    }
    _tops = tops;
    _heights = heights;
    _total = max(0, y - gap);
    if (old >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jumpTo(keep);
      });
    }
  }

  Size get _content => Size(_layoutWidth, _total);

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
    final centerY = (_view.height / 2 - t.y) / _scale;
    final p = _pageAt(centerY);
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
  bool get zoomed => _scale > 1.01;

  @override
  void jumpTo(int page, {Rect? focus}) {
    if (_tops.isEmpty) return;
    final s = _scale;
    var y = _tops[page];
    if (focus != null) {
      // 让框住的地方出现在屏幕上三分之一处
      y += focus.top * _heights[page] - _view.height / 3 / s;
    }
    final t = _zoom.value.getTranslation();
    _zoom.value = clampTransform(
      Matrix4.identity()
        ..translateByDouble(t.x, -y * s, 0, 1)
        ..scaleByDouble(s, s, 1, 1),
      _view,
      _content,
    );
    _current = page;
    _onMoved();
    setState(() {});
  }

  @override
  bool turn(int dir) => scrollBy(dir * _view.height * 0.9);

  @override
  bool scrollBy(double dy) {
    final before = _zoom.value.getTranslation().y;
    _zoom.value = clampTransform(
      _zoom.value.clone()..leftTranslateByDouble(0, -dy, 0, 1),
      _view,
      _content,
    );
    setState(() {});
    return (_zoom.value.getTranslation().y - before).abs() > 0.1;
  }

  @override
  Rect? pageRect(int page) {
    if (_tops.isEmpty) return null;
    return MatrixUtils.transformRect(
      _zoom.value,
      Rect.fromLTWH(0, _tops[page], _layoutWidth, _heights[page]),
    );
  }

  @override
  (int, Offset)? locate(Offset point) {
    if (_tops.isEmpty) return null;
    final scene = _zoom.toScene(point);
    final page = _pageAt(scene.dy);
    return (
      page,
      Offset(
        scene.dx / _layoutWidth,
        (scene.dy - _tops[page]) / _heights[page],
      ),
    );
  }

  @override
  void transformBy(double scale, Offset focal, Offset pan) {
    _zoom.value = clampTransform(
      _scaled(_zoom.value, scale, focal, pan),
      _view,
      _content,
    );
    setState(() {});
  }

  @override
  void toggleZoom(Offset at) {
    if (zoomed) {
      final y = _zoom.toScene(at).dy;
      _zoom.value = clampTransform(
        Matrix4.identity()..translateByDouble(0, -(y - at.dy), 0, 1),
        _view,
        _content,
      );
    } else {
      transformBy(2.5, at, Offset.zero);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _view = box.biggest;
      _layout(box.maxWidth);
      if (!_positioned) {
        _positioned = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) jumpTo(widget.initialPage);
        });
      }
      return InteractiveViewer.builder(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 4,
        panEnabled: widget.interactive,
        scaleEnabled: widget.interactive,
        boundaryMargin: EdgeInsets.zero,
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
          final first = _pageAt(rect.top);
          final last = _pageAt(rect.bottom);
          return SizedBox(
            width: _layoutWidth,
            height: _total,
            child: Stack(
              children: [
                for (var i = first; i <= last; i++)
                  Positioned(
                    key: ValueKey(i),
                    left: 0,
                    top: _tops[i],
                    width: _layoutWidth,
                    height: _heights[i],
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
