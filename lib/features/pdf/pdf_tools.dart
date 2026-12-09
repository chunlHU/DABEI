import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import 'pdf_ink.dart';
import 'pdf_surface.dart';

/// PDF 页面底部的编辑工具
enum PdfTool { select, lasso, pen, eraser }

/// 用编辑工具时盖在页面上的一层：一根手指交给工具（框选、画、擦），两根手指缩放、拖动页面。
/// 不参与手势竞争（只看原始触摸），页面本身这时不接手势。
class PdfToolLayer extends StatefulWidget {
  const PdfToolLayer({
    super.key,
    required this.tool,
    required this.surface,
    required this.decor,
    required this.pen,
    required this.penWidth,
    required this.onInkChanged,
    required this.onSelected,
  });

  final PdfTool tool;
  final PdfSurface Function() surface;
  final PdfDecor decor;
  final Color pen;
  final double penWidth;

  /// 这一页的涂鸦改了（画完一笔、擦掉了）
  final ValueChanged<int> onInkChanged;

  /// 框好了 / 圈好了（松手）：第几页、框（0–1；套索时是圈出形状的外框）
  final void Function(int page, Rect rect) onSelected;

  @override
  State<PdfToolLayer> createState() => _PdfToolLayerState();
}

class _PdfToolLayerState extends State<PdfToolLayer> {
  final _pointers = <int, Offset>{};

  /// 一根手指的这一下在哪一页
  int? _page;
  InkStroke? _stroke;
  Offset? _selectFrom;

  /// 拖着框选框的哪个角（0 左上、1 右上、2 右下、3 左下），或者整个框（4）
  int? _handle;
  Rect? _handleStart;
  Offset? _handleFrom;
  bool _erased = false;

  /// 两根手指上一刻的距离、中点
  double? _span;
  Offset? _mid;

  PdfSurface get _surface => widget.surface();

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _cancelSingle();
      final pts = _pointers.values.toList();
      _span = (pts[0] - pts[1]).distance;
      _mid = (pts[0] + pts[1]) / 2;
      return;
    }
    if (_pointers.length > 2) return;
    final hit = _surface.locate(e.localPosition);
    if (hit == null) return;
    final (page, at) = hit;
    if (at.dx < -0.02 || at.dx > 1.02 || at.dy < -0.02 || at.dy > 1.02) {
      return;
    }
    _page = page;
    switch (widget.tool) {
      case PdfTool.pen:
        final s = InkStroke(widget.pen, widget.penWidth, [_clamp(at)]);
        _stroke = s;
        (widget.decor.ink[page] ??= []).add(s);
        widget.decor.changed();
      case PdfTool.eraser:
        _erased = false;
        _erase(page, at);
      case PdfTool.lasso:
        // 重新圈：之前圈好的不要了
        widget.decor
          ..selection = null
          ..lasso = (page, [_clamp(at)])
          ..changed();
      case PdfTool.select:
        final sel = widget.decor.selection;
        final corner = sel == null || sel.$1 != page
            ? null
            : _handleAt(e.localPosition, page, sel.$2);
        if (corner != null) {
          _handle = corner;
          _handleStart = sel!.$2;
          _handleFrom = at;
        } else {
          _selectFrom = _clamp(at);
          widget.decor.selection = (
            page,
            Rect.fromPoints(_selectFrom!, _selectFrom!),
          );
          widget.decor.changed();
        }
    }
  }

  /// 按下的地方是不是框选框的一个角（屏幕上 28 像素以内），或者框里面
  int? _handleAt(Offset screen, int page, Rect sel) {
    final r = _surface.pageRect(page);
    if (r == null) return null;
    Offset toScreen(Offset o) =>
        Offset(r.left + o.dx * r.width, r.top + o.dy * r.height);
    final corners = [
      sel.topLeft,
      sel.topRight,
      sel.bottomRight,
      sel.bottomLeft,
    ];
    for (var i = 0; i < 4; i++) {
      if ((toScreen(corners[i]) - screen).distance < 28) return i;
    }
    final inside = Rect.fromPoints(
      toScreen(sel.topLeft),
      toScreen(sel.bottomRight),
    );
    return inside.contains(screen) ? 4 : null;
  }

  static Offset _clamp(Offset o) =>
      Offset(o.dx.clamp(0.0, 1.0), o.dy.clamp(0.0, 1.0));

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length >= 2) {
      final pts = _pointers.values.take(2).toList();
      final span = (pts[0] - pts[1]).distance;
      final mid = (pts[0] + pts[1]) / 2;
      final s0 = _span, m0 = _mid;
      if (s0 != null && m0 != null && s0 > 0) {
        _surface.transformBy(span / s0, m0, mid - m0);
      }
      _span = span;
      _mid = mid;
      return;
    }
    final page = _page;
    if (page == null) return;
    final r = _surface.pageRect(page);
    if (r == null || r.isEmpty) return;
    final at = Offset(
      (e.localPosition.dx - r.left) / r.width,
      (e.localPosition.dy - r.top) / r.height,
    );
    switch (widget.tool) {
      case PdfTool.pen:
        final s = _stroke;
        if (s == null) return;
        final last = s.points.last;
        // 点太密时不记（屏幕上不到 1.5 像素）
        if ((Offset(
              (at.dx - last.dx) * r.width,
              (at.dy - last.dy) * r.height,
            )).distance <
            1.5) {
          return;
        }
        s.points.add(_clamp(at));
        widget.decor.changed();
      case PdfTool.eraser:
        _erase(page, at);
      case PdfTool.lasso:
        final points = widget.decor.lasso?.$2;
        if (points == null) return;
        final last = points.last;
        if ((Offset(
              (at.dx - last.dx) * r.width,
              (at.dy - last.dy) * r.height,
            )).distance <
            3) {
          return;
        }
        points.add(_clamp(at));
        widget.decor.changed();
      case PdfTool.select:
        if (_handle case final h?) {
          final start = _handleStart!, from = _handleFrom!;
          final d = at - from;
          final next = switch (h) {
            0 => Rect.fromPoints(start.topLeft + d, start.bottomRight),
            1 => Rect.fromPoints(start.topRight + d, start.bottomLeft),
            2 => Rect.fromPoints(start.topLeft, start.bottomRight + d),
            3 => Rect.fromPoints(start.bottomLeft + d, start.topRight),
            _ => start.shift(d),
          };
          widget.decor.selection = (page, _clampRect(next));
        } else if (_selectFrom case final from?) {
          widget.decor.selection = (page, Rect.fromPoints(from, _clamp(at)));
        }
        widget.decor.changed();
    }
  }

  static Rect _clampRect(Rect r) => Rect.fromLTRB(
    r.left.clamp(0.0, 1.0),
    r.top.clamp(0.0, 1.0),
    r.right.clamp(0.0, 1.0),
    r.bottom.clamp(0.0, 1.0),
  );

  void _erase(int page, Offset at) {
    final list = widget.decor.ink[page];
    if (list == null || list.isEmpty) return;
    final size = _surface.pageRect(page);
    final aspect = size == null || size.width == 0
        ? 1.4
        : size.height / size.width;
    final before = list.length;
    list.removeWhere((s) => s.hits(at, InkPens.eraser, aspect));
    if (list.length != before) {
      _erased = true;
      widget.decor.changed();
    }
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length == 1) {
      // 两根手指松开一根：剩下那根不再算工具操作
      _span = null;
      _mid = null;
      return;
    }
    if (_pointers.isNotEmpty) return;
    _span = null;
    _mid = null;
    final page = _page;
    _page = null;
    if (page == null) return;
    switch (widget.tool) {
      case PdfTool.pen:
        if (_stroke != null) widget.onInkChanged(page);
        _stroke = null;
      case PdfTool.eraser:
        if (_erased) widget.onInkChanged(page);
      case PdfTool.lasso:
        final lasso = widget.decor.lasso;
        if (lasso == null) return;
        final pr = _surface.pageRect(lasso.$1);
        final r = lassoBounds(lasso.$2);
        // 圈得太小（屏幕上不到 16 像素）或者只是点了一下：不算
        if (pr == null ||
            lasso.$2.length < 3 ||
            r.width * pr.width < 16 ||
            r.height * pr.height < 16) {
          widget.decor
            ..lasso = null
            ..changed();
          return;
        }
        widget.decor
          ..selection = (lasso.$1, r)
          ..changed();
        widget.onSelected(lasso.$1, r);
      case PdfTool.select:
        _selectFrom = null;
        _handle = null;
        final sel = widget.decor.selection;
        if (sel == null) return;
        final r = sel.$2;
        final pr = _surface.pageRect(sel.$1);
        // 太小（屏幕上不到 16 像素）当成点了一下：不算
        if (pr == null ||
            r.width * pr.width < 16 ||
            r.height * pr.height < 16) {
          widget.decor.selection = null;
          widget.decor.changed();
          return;
        }
        widget.onSelected(sel.$1, r);
    }
  }

  /// 第二根手指按下：刚开始的这一笔 / 框不算
  void _cancelSingle() {
    final page = _page;
    if (page != null && _stroke != null) {
      widget.decor.ink[page]?.remove(_stroke);
      widget.decor.changed();
    }
    if (widget.tool == PdfTool.select && _selectFrom != null) {
      widget.decor.selection = null;
      widget.decor.changed();
    }
    if (widget.tool == PdfTool.lasso && widget.decor.selection == null) {
      widget.decor
        ..lasso = null
        ..changed();
    }
    _stroke = null;
    _selectFrom = null;
    _handle = null;
    _page = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: const SizedBox.expand(),
  );
}

/// 套索圈出的形状的外框（页面上 0–1）
Rect lassoBounds(List<Offset> points) {
  if (points.isEmpty) return Rect.zero;
  var l = points.first.dx, r = l, t = points.first.dy, b = t;
  for (final o in points) {
    l = min(l, o.dx);
    r = max(r, o.dx);
    t = min(t, o.dy);
    b = max(b, o.dy);
  }
  return Rect.fromLTRB(l, t, r, b);
}

/// 框选好以后框旁边的"取消 / 摘录 / 问AI"，和四个角的把手（跟着页面放大拖动走）
class PdfSelectionActions extends StatelessWidget {
  const PdfSelectionActions({
    super.key,
    required this.surface,
    required this.decor,
    required this.onCancel,
    required this.onConfirm,
    this.onAsk,
  });

  final PdfSurface surface;
  final PdfDecor decor;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  /// 框住的内容拿去问 AI
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([surface.moved, decor]),
    builder: (context, _) {
      final sel = decor.selection;
      if (sel == null) return const SizedBox.shrink();
      final pr = surface.pageRect(sel.$1);
      if (pr == null) return const SizedBox.shrink();
      final r = Rect.fromLTRB(
        pr.left + sel.$2.left * pr.width,
        pr.top + sel.$2.top * pr.height,
        pr.left + sel.$2.right * pr.width,
        pr.top + sel.$2.bottom * pr.height,
      );
      return LayoutBuilder(
        builder: (context, box) {
          const barH = 44.0;
          // 框下面放得下就放下面，否则放上面，再不行放框里
          var top = r.bottom + 10;
          if (top + barH > box.maxHeight - 16) top = r.top - barH - 10;
          if (top < 16) {
            top = min(r.bottom - barH - 8, box.maxHeight - barH - 16);
          }
          final barW = onAsk == null ? 180.0 : 260.0;
          final left = (r.center.dx - barW / 2)
              .clamp(8.0, max(8.0, box.maxWidth - barW - 8))
              .toDouble();
          final p = context.palette;
          // 套索圈的是不规则形状：不画四个角的把手（拖不了）
          final corners = decor.lasso == null;
          return Stack(
            children: [
              if (corners)
                for (final c in [
                  r.topLeft,
                  r.topRight,
                  r.bottomRight,
                  r.bottomLeft,
                ])
                  Positioned(
                    left: c.dx - 7,
                    top: c.dy - 7,
                    child: IgnorePointer(
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF2E9C8F),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ),
              Positioned(
                left: left,
                top: top,
                child: Material(
                  color: p.surface,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox(
                    height: barH,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: onCancel,
                          style: TextButton.styleFrom(
                            foregroundColor: p.inkSoft,
                          ),
                          child: Text(S.noteCancel),
                        ),
                        FilledButton.icon(
                          onPressed: onConfirm,
                          icon: const Icon(Icons.crop_rounded, size: 18),
                          label: Text(S.pdfExcerpt),
                        ),
                        if (onAsk != null)
                          TextButton.icon(
                            onPressed: onAsk,
                            icon: const Icon(
                              Icons.auto_awesome_outlined,
                              size: 18,
                            ),
                            label: Text(S.popAsk),
                          ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// 编辑工具按钮的颜色：三个工具用 App 的鼠尾草绿；"完成"的对号、"收起"的叉号用勃艮第红，和工具一眼分开。
/// 深色背景上各用浅一档的，看得清
Color _toolColorOn(Color background) =>
    background.computeLuminance() < 0.3 ? Sage.s400 : Sage.s600;

Color _doneColorOn(Color background) => background.computeLuminance() < 0.3
    ? const Color(0xFFB4536A)
    : const Color(0xFF800020);

/// 工具按钮的大小（"完成"的对号、"收起"的叉号也一样大）
const _buttonSize = 44.0;

/// 页面右下角的编辑工具：框选摘录、套索摘录、涂鸦笔、橡皮，竖着一列或横着一行（设置里选）。展开时按钮常驻；
/// 折叠时是一个小圆钮，点开才展开（用完收回去）。按钮半透明，和背景贴合。
/// 工具按钮后面总留着一格：用着工具时放"完成"，折叠后点开时放"收起"，都不用时空着——
/// 这样点了工具、出现"完成"时按钮不会挪位置。
/// 用涂鸦笔时多一排选颜色、粗细；框选、套索时旁边有一句提示。
class PdfToolBar extends StatelessWidget {
  const PdfToolBar({
    super.key,
    required this.tool,
    required this.expanded,
    required this.opacity,
    required this.background,
    required this.foreground,
    required this.pen,
    required this.penWidth,
    required this.onTool,
    required this.onExpand,
    required this.onPen,
    required this.onPenWidth,
    this.vertical = true,
  });

  final PdfTool? tool;

  /// 竖着一列（在页面右边），否则横着一行（在页面底下）
  final bool vertical;

  /// 现在是不是展开着（设置里是展开，或者折叠时点开了）
  final bool expanded;
  final double opacity;
  final Color background;
  final Color foreground;
  final Color pen;
  final double penWidth;
  final ValueChanged<PdfTool?> onTool;

  /// 折叠时点小圆钮（展开 / 收回）
  final VoidCallback? onExpand;
  final ValueChanged<Color> onPen;
  final ValueChanged<double> onPenWidth;

  @override
  Widget build(BuildContext context) {
    final toolColor = _toolColorOn(background);
    final doneColor = _doneColorOn(background);
    // 不在用工具时按设置的透明度；用着工具时看得清楚一些
    final alpha = tool == null ? opacity : max(opacity, 0.9);
    Widget round(
      Widget Function(Color color, double size) icon,
      String label,
      Color color,
      bool on,
      VoidCallback onTap, {
      double size = _buttonSize,
    }) => Semantics(
      button: true,
      selected: on,
      label: label,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            margin: vertical
                ? const EdgeInsets.symmetric(vertical: 5)
                : const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on
                  ? color.withValues(alpha: alpha)
                  : Color.alphaBlend(
                      color.withValues(alpha: 0.12),
                      background,
                    ).withValues(alpha: alpha),
              border: Border.all(
                color: color.withValues(alpha: 0.45 * alpha),
                width: hairlineWidth * 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12 * alpha),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: icon(
              on ? Colors.white : color.withValues(alpha: alpha),
              size * 0.5,
            ),
          ),
        ),
      ),
    );
    if (!expanded) {
      return round(
        (c, s) => Icon(Icons.edit_rounded, size: s, color: c),
        S.pdfTools,
        toolColor,
        false,
        onExpand ?? () {},
      );
    }
    final buttons = [
      for (final (t, label) in [
        (PdfTool.select, S.pdfToolSelect),
        (PdfTool.lasso, S.pdfToolLasso),
        (PdfTool.pen, S.pdfToolPen),
        (PdfTool.eraser, S.pdfToolEraser),
      ])
        round(
          (c, s) => switch (t) {
            PdfTool.select => Icon(Icons.crop_free_rounded, size: s, color: c),
            PdfTool.lasso => LassoIcon(color: c, size: s),
            PdfTool.pen => PenNibIcon(color: c, size: s),
            PdfTool.eraser => EraserIcon(color: c, size: s),
          },
          label,
          toolColor,
          tool == t,
          () => onTool(tool == t ? null : t),
        ),
      if (tool != null)
        round(
          (c, s) => Icon(Icons.check_rounded, size: s, color: c),
          S.pdfToolDone,
          doneColor,
          false,
          () => onTool(null),
        )
      else if (onExpand != null)
        round(
          (c, s) => Icon(Icons.close_rounded, size: s, color: c),
          S.pdfToolsFold,
          doneColor,
          false,
          onExpand!,
        )
      else
        // 空着的一格（见类的说明）
        vertical
            ? const SizedBox(width: _buttonSize, height: _buttonSize + 10)
            : const SizedBox(width: _buttonSize + 10, height: _buttonSize),
    ];
    final hint = switch (tool) {
      PdfTool.select => S.pdfSelectHint,
      PdfTool.lasso => S.pdfLassoHint,
      _ => null,
    };
    if (!vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, right: 4),
              child: _Hint(hint, background, foreground),
            ),
          if (tool == PdfTool.pen) _palette(),
          Row(mainAxisSize: MainAxisSize.min, children: buttons),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 8),
            child: _Hint(hint, background, foreground),
          ),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [if (tool == PdfTool.pen) _palette(), ...buttons],
        ),
      ],
    );
  }

  /// 涂鸦笔的颜色、粗细：在按钮上面，竖着一列（工具竖放时）或横着一排
  Widget _palette() => Container(
    margin: vertical
        ? const EdgeInsets.only(bottom: 6)
        : const EdgeInsets.only(bottom: 6, right: 4),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    decoration: BoxDecoration(
      color: background.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: foreground.withValues(alpha: 0.2),
        width: hairlineWidth * 2,
      ),
    ),
    child: Flex(
      direction: vertical ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in InkPens.colors)
          GestureDetector(
            onTap: () => onPen(c),
            child: Container(
              width: 24,
              height: 24,
              margin: vertical
                  ? const EdgeInsets.symmetric(vertical: 4)
                  : const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                  color: c == pen ? foreground : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
          ),
        Container(
          width: vertical ? 18 : hairlineWidth * 2,
          height: vertical ? hairlineWidth * 2 : 18,
          margin: vertical
              ? const EdgeInsets.symmetric(vertical: 6)
              : const EdgeInsets.symmetric(horizontal: 6),
          color: foreground.withValues(alpha: 0.25),
        ),
        for (final (i, w) in InkPens.widths.indexed)
          GestureDetector(
            onTap: () => onPenWidth(w),
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: w == penWidth
                      ? foreground.withValues(alpha: 0.6)
                      : Colors.transparent,
                ),
              ),
              child: Container(
                width: 4.0 + i * 4,
                height: 4.0 + i * 4,
                decoration: BoxDecoration(color: pen, shape: BoxShape.circle),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text, this.background, this.foreground);

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 200),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: background.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(text, style: TextStyle(fontSize: 12, color: foreground)),
  );
}

/// 套索：一个虚线圈，下面拖一根绳头
class LassoIcon extends StatelessWidget {
  const LassoIcon({super.key, required this.color, this.size = 22});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LassoPainter(color));
}

class _LassoPainter extends CustomPainter {
  _LassoPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.075
      ..strokeCap = StrokeCap.round;
    // 斜着的椭圆圈，画成一段一段的虚线
    final oval = Rect.fromCenter(
      center: Offset(s * 0.52, s * 0.4),
      width: s * 0.8,
      height: s * 0.56,
    );
    const dashes = 9;
    for (var i = 0; i < dashes; i++) {
      final start = 2 * pi * i / dashes;
      canvas.drawArc(oval, start, 2 * pi / dashes * 0.6, false, line);
    }
    // 绳头：从圈的左下角垂下来，打个小弯
    final tail = Path()
      ..moveTo(s * 0.26, s * 0.6)
      ..quadraticBezierTo(s * 0.12, s * 0.78, s * 0.3, s * 0.86)
      ..quadraticBezierTo(s * 0.42, s * 0.92, s * 0.34, s * 0.98);
    canvas.drawPath(tail, line);
  }

  @override
  bool shouldRepaint(_LassoPainter old) => old.color != color;
}

/// 钢笔笔尖，笔尖下面一道波浪线（涂鸦笔）
class PenNibIcon extends StatelessWidget {
  const PenNibIcon({super.key, required this.color, this.size = 22});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _NibPainter(color));
}

class _NibPainter extends CustomPainter {
  _NibPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.save();
    // 和橡皮一样大、放在同一个地方（中心、长宽、45° 斜放），笔尖朝左下
    canvas.translate(s * _iconCenter.dx, s * _iconCenter.dy);
    canvas.rotate(pi / 4);
    final w = s * _iconThick, h = s * _iconLong;
    // 笔尖：上面是方的笔握，下面收成尖
    final nib = Path()
      ..moveTo(-w / 2, -h / 2)
      ..lineTo(w / 2, -h / 2)
      ..lineTo(w / 2, -h * 0.05)
      ..quadraticBezierTo(w * 0.45, h * 0.22, 0, h / 2)
      ..quadraticBezierTo(-w * 0.45, h * 0.22, -w / 2, -h * 0.05)
      ..close();
    canvas.drawPath(nib, Paint()..color = color);
    final cut = Paint()
      ..color = color.computeLuminance() > 0.5
          ? Colors.black.withValues(alpha: 0.35)
          : Colors.white
      ..strokeWidth = s * 0.05
      ..strokeCap = StrokeCap.round;
    // 中间的缝和气孔
    canvas.drawLine(Offset(0, h * 0.04), Offset(0, h * 0.4), cut);
    canvas.drawCircle(Offset(0, h * 0.02), s * 0.05, cut);
    // 笔握和笔尖的分界
    canvas.drawLine(
      Offset(-w / 2, -h * 0.2),
      Offset(w / 2, -h * 0.2),
      cut..strokeWidth = s * 0.035,
    );
    canvas.restore();
    // 波浪线：和橡皮底下那道线一样的位置、长短、粗细
    const n = 4;
    final seg = s * (_baseRight - _baseLeft) / n;
    final wave = Path()..moveTo(s * _baseLeft, s * _baseY);
    for (var i = 0; i < n; i++) {
      final x = s * _baseLeft + seg * i;
      wave.quadraticBezierTo(
        x + seg / 2,
        s * (_baseY + (i.isEven ? -0.07 : 0.07)),
        x + seg,
        s * _baseY,
      );
    }
    canvas.drawPath(
      wave,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * _baseStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_NibPainter old) => old.color != color;
}

// 笔和橡皮两个图标共用的比例（按图标边长算）：主体的中心、长、宽，底下那道线的位置、粗细
const _iconCenter = Offset(0.54, 0.42);
const _iconLong = 0.8;
const _iconThick = 0.38;
const _baseLeft = 0.12;
const _baseRight = 0.88;
const _baseY = 0.9;
const _baseStroke = 0.065;

/// 常见的橡皮：斜放的一块，前端一截颜色不同
class EraserIcon extends StatelessWidget {
  const EraserIcon({super.key, required this.color, this.size = 22});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _EraserPainter(color));
}

class _EraserPainter extends CustomPainter {
  _EraserPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.save();
    canvas.translate(s * _iconCenter.dx, s * _iconCenter.dy);
    canvas.rotate(-pi / 4);
    final w = s * _iconLong, h = s * _iconThick;
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      Radius.circular(s * 0.07),
    );
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.065
      ..strokeJoin = StrokeJoin.round;
    // 擦的那一头（左边约四成）涂满，另一头空心
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(-w / 2, -h, -w / 2 + w * 0.42, h));
    canvas.drawRRect(body, Paint()..color = color);
    canvas.restore();
    canvas.drawRRect(body, line);
    canvas.restore();
    // 底下擦过的一道线
    canvas.drawLine(
      Offset(s * _baseLeft, s * _baseY),
      Offset(s * _baseRight, s * _baseY),
      Paint()
        ..color = color
        ..strokeWidth = s * _baseStroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_EraserPainter old) => old.color != color;
}
