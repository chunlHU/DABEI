import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import 'pdf_ink.dart';
import 'pdf_note_store.dart';
import 'pdf_tools.dart' show EraserIcon;

/// 白板的钢笔：墨色、粗细（白板宽度的比例，笔压正好一半时）、橡皮半径
abstract final class BoardPens {
  static const colors = [
    Color(0xFF222222),
    Color(0xFF2B5DA8),
    Color(0xFFC8423B),
  ];

  /// 细、中、粗
  static const widths = [0.004, 0.007, 0.012];

  static const eraser = 0.02;
}

/// 平板 PDF 笔记栏的白板模式：整个笔记栏是一块往下长的白板，顶上一排悬浮的小按钮
/// （左边钢笔、橡皮、手掌，点钢笔时下面出颜色和粗细；右边撤销、重做、清空）。
///
/// 写的东西自动存成这本书的一张"白板"笔记（见 [PdfNoteStore.saveBoard]）：停笔一会儿就存，
/// 离开白板模式、关书时也存。坐标按白板宽度的比例记，拖动分隔线改宽度时内容跟着等比缩放。
///
/// 手指：[fingerScroll] 打开（手掌按钮）时手指只用来上下滑动，写字时手掌压在屏幕上也不会画出线；
/// 关着时一根手指写、两根手指滑。第一次用手写笔写字时自动打开（[onFingerScroll]）。
/// 有的手写笔报的是手指触点，认不出来，这时手掌按钮也能手动关掉。
class PdfBoard extends StatefulWidget {
  const PdfBoard({
    super.key,
    required this.load,
    required this.save,
    this.fingerScroll = false,
    this.onFingerScroll,
  });

  final Future<BoardInk?> Function() load;
  final Future<void> Function(List<InkStroke> strokes) save;
  final bool fingerScroll;
  final ValueChanged<bool>? onFingerScroll;

  /// 停笔多久后存
  static const saveDelay = Duration(milliseconds: 800);

  @override
  State<PdfBoard> createState() => PdfBoardState();
}

class PdfBoardState extends State<PdfBoard>
    with SingleTickerProviderStateMixin {
  List<InkStroke> _strokes = const [];
  bool _loaded = false;

  /// 撤销、重做：每一步之前的全部笔迹
  final _undo = <List<InkStroke>>[];
  final _redo = <List<InkStroke>>[];
  static const _maxUndo = 100;

  bool _eraser = false;
  int _color = 0;
  int _width = 1;

  /// 钢笔的颜色、粗细那一排开着
  bool _penOptions = false;

  /// 手指只滑动（手掌按钮）。跟着 [PdfBoard.fingerScroll]，自己改了先用自己的，等外面存好再跟上
  late bool _fingerScroll = widget.fingerScroll;

  @override
  void didUpdateWidget(PdfBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fingerScroll != widget.fingerScroll) {
      _fingerScroll = widget.fingerScroll;
    }
  }

  void _setFingerScroll(bool v) {
    if (v == _fingerScroll) return;
    setState(() => _fingerScroll = v);
    widget.onFingerScroll?.call(v);
  }

  /// 往下滑了多少（逻辑像素）
  double _scroll = 0;
  Size _view = Size.zero;

  // 正在写的这一笔
  int? _drawPointer;
  bool _drawByTouch = false;
  final _pts = <Offset>[];
  final _qs = <double>[];
  Offset _lastPos = Offset.zero;
  Duration _lastTime = Duration.zero;
  double _lastQ = 0.6;
  final _live = _Ping();

  // 正在擦
  int? _erasePointer;
  List<InkStroke>? _beforeErase;

  // 手指滑动
  final _touches = <int>{};
  bool _touchScroll = false;
  final _trackers = <int, VelocityTracker>{};
  late final AnimationController _fling = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => _setScroll(_fling.value));

  // 已经写好的笔迹录成一张 Picture，写新的一笔时不用重画全部
  ui.Picture? _picture;
  double _pictureWidth = 0;
  List<InkStroke>? _pictureOf;

  Timer? _saveTimer;
  bool _dirty = false;
  Future<void> _saving = Future.value();

  /// 现在的全部笔迹（测试用）
  @visibleForTesting
  List<InkStroke> get strokes => _strokes;

  /// 往下滑了多少（测试用）
  @visibleForTesting
  double get scrollOffset => _scroll;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.load().then((b) {
        if (!mounted) return;
        setState(() {
          _strokes = b?.strokes ?? const [];
          _loaded = true;
        });
      }),
    );
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    // 离开白板（换模式、关书）时还没存的马上存
    if (_dirty) _flush();
    _fling.dispose();
    _live.dispose();
    _picture?.dispose();
    super.dispose();
  }

  void _changed(List<InkStroke> next, {List<InkStroke>? before}) {
    _undo.add(before ?? _strokes);
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
    setState(() => _strokes = next);
    _scheduleSave();
  }

  void _scheduleSave() {
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(PdfBoard.saveDelay, _flush);
  }

  /// 马上存（排队：上一次还没存完时等它存完）
  Future<void> _flush() {
    _saveTimer?.cancel();
    if (!_dirty) return _saving;
    _dirty = false;
    final snapshot = _strokes;
    return _saving = _saving.then((_) async {
      try {
        await widget.save(snapshot);
      } catch (_) {
        // 存不了（书已经关了）：数据库里还是上一次存的
      }
    });
  }

  /// 测试用：把还没存的马上存掉，等存完
  @visibleForTesting
  Future<void> flush() => _flush();

  void _undoStep() {
    if (_undo.isEmpty) return;
    _redo.add(_strokes);
    setState(() => _strokes = _undo.removeLast());
    _scheduleSave();
  }

  void _redoStep() {
    if (_redo.isEmpty) return;
    _undo.add(_strokes);
    setState(() => _strokes = _redo.removeLast());
    _scheduleSave();
  }

  Future<void> _clear() async {
    if (_strokes.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(S.boardClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.boardClearOk),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _changed(const []);
    _setScroll(0);
  }

  // ---------------- 位置 ----------------

  double get _w => _view.width;

  /// 白板一共多高（逻辑像素）：最下面一笔再往下留大半屏，写到底下时可以接着往下滑
  double get _contentHeight =>
      max(_view.height, boardBottom(_strokes) * _w + _view.height * 0.6);

  double get _maxScroll => max(0, _contentHeight - _view.height);

  void _setScroll(double v) {
    final next = v.clamp(0.0, _maxScroll).toDouble();
    if (next == _scroll) return;
    setState(() => _scroll = next);
  }

  /// 屏幕上的点 → 白板坐标
  Offset _toBoard(Offset local) =>
      _w <= 0 ? Offset.zero : Offset(local.dx / _w, (local.dy + _scroll) / _w);

  // ---------------- 手势 ----------------

  static bool _isStylus(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;

  void _onDown(PointerDownEvent e) {
    if (!_loaded || _w <= 0) return;
    _fling.stop();
    if (_penOptions) setState(() => _penOptions = false);
    if (_isStylus(e)) {
      // 第一次用手写笔：手指改成只滑动
      if (!_fingerScroll) _setFingerScroll(true);
      if (_drawByTouch) _cancelStroke();
      // 笔的另一头（橡皮头）按下就是擦
      _start(e, erase: _eraser || e.kind == PointerDeviceKind.invertedStylus);
      return;
    }
    if (e.kind == PointerDeviceKind.mouse) {
      if (e.buttons & kPrimaryButton != 0) _start(e, erase: _eraser);
      return;
    }
    _touches.add(e.pointer);
    _trackers[e.pointer] = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
    if (_fingerScroll || _touches.length > 1) {
      // 第二根手指按下：刚才那根手指写的一点点不算，两根手指一起滑
      if (_drawByTouch) _cancelStroke();
      if (_erasePointer != null && !_isStylusPointer) _endErase();
      _touchScroll = true;
      return;
    }
    if (_drawPointer == null && _erasePointer == null) {
      _start(e, erase: _eraser);
    }
  }

  bool _isStylusPointer = false;

  void _start(PointerDownEvent e, {required bool erase}) {
    if (_drawPointer != null || _erasePointer != null) return;
    _isStylusPointer = _isStylus(e);
    if (erase) {
      _erasePointer = e.pointer;
      _beforeErase = _strokes;
      _eraseAt(e.localPosition);
      return;
    }
    _drawPointer = e.pointer;
    _drawByTouch = e.kind == PointerDeviceKind.touch;
    _pts
      ..clear()
      ..add(_toBoard(e.localPosition));
    _lastPos = e.localPosition;
    _lastTime = e.timeStamp;
    _lastQ = _isStylusPointer ? _stylusPressure(e) : 0.6;
    _qs
      ..clear()
      ..add(_lastQ);
    _live.ping();
  }

  static double _stylusPressure(PointerEvent e) {
    final range = e.pressureMax - e.pressureMin;
    if (range <= 0) return 0.6;
    return ((e.pressure - e.pressureMin) / range).clamp(0.0, 1.0);
  }

  /// 这一点的笔压：手写笔按压力；手指、鼠标没有压力，按速度——划得快出墨少、线细，慢了粗
  double _pressureAt(PointerEvent e) {
    double target;
    if (_isStylusPointer && e.pressureMax > e.pressureMin) {
      target = _stylusPressure(e);
    } else {
      final ms = (e.timeStamp - _lastTime).inMicroseconds / 1000;
      if (ms <= 0) return _lastQ;
      final speed = (e.localPosition - _lastPos).distance / ms;
      target = (1 - speed / 2.2).clamp(0.15, 0.9);
    }
    // 平滑一点，粗细不会一跳一跳的
    return _lastQ + (target - _lastQ) * 0.4;
  }

  void _onMove(PointerMoveEvent e) {
    _trackers[e.pointer]?.addPosition(e.timeStamp, e.position);
    if (e.pointer == _drawPointer) {
      // 太近的点不要（手指抖动、采样太密）
      if ((e.localPosition - _lastPos).distance < 1) return;
      final q = _pressureAt(e);
      _pts.add(_toBoard(e.localPosition));
      _qs.add(q);
      _lastQ = q;
      _lastPos = e.localPosition;
      _lastTime = e.timeStamp;
      _live.ping();
      return;
    }
    if (e.pointer == _erasePointer) {
      _eraseAt(e.localPosition);
      return;
    }
    if (_touchScroll && _touches.contains(e.pointer)) {
      _setScroll(_scroll - e.localDelta.dy / _touches.length);
    }
  }

  void _onUp(PointerEvent e) {
    final cancelled = e is PointerCancelEvent;
    if (e.pointer == _drawPointer) {
      if (cancelled) {
        _cancelStroke();
      } else {
        _commitStroke();
      }
    } else if (e.pointer == _erasePointer) {
      _endErase();
    }
    final tracker = _trackers.remove(e.pointer);
    if (_touches.remove(e.pointer) && _touchScroll && _touches.isEmpty) {
      _touchScroll = false;
      final v = cancelled
          ? 0.0
          : -(tracker?.getVelocity().pixelsPerSecond.dy ?? 0);
      if (v.abs() > 50) {
        _fling.value = _scroll;
        unawaited(
          _fling.animateWith(
            ClampingScrollSimulation(position: _scroll, velocity: v),
          ),
        );
      }
    }
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) _setScroll(_scroll + e.scrollDelta.dy);
  }

  void _commitStroke() {
    final stroke = InkStroke(
      BoardPens.colors[_color],
      BoardPens.widths[_width],
      List.of(_pts),
      List.of(_qs),
    );
    _resetStroke();
    _changed([..._strokes, stroke]);
  }

  void _cancelStroke() {
    _resetStroke();
    setState(() {});
  }

  void _resetStroke() {
    _drawPointer = null;
    _drawByTouch = false;
    _pts.clear();
    _qs.clear();
    _live.ping();
  }

  void _eraseAt(Offset local) {
    final at = _toBoard(local);
    final keep = [
      for (final s in _strokes)
        if (!s.hits(at, BoardPens.eraser, 1)) s,
    ];
    if (keep.length != _strokes.length) setState(() => _strokes = keep);
  }

  void _endErase() {
    final before = _beforeErase;
    _erasePointer = null;
    _beforeErase = null;
    if (before != null && !identical(before, _strokes)) {
      _changed(_strokes, before: before);
    }
  }

  // ---------------- 画 ----------------

  ui.Picture _pictureFor(double width) {
    final old = _picture;
    if (old != null &&
        _pictureWidth == width &&
        identical(_pictureOf, _strokes)) {
      return old;
    }
    old?.dispose();
    final rec = ui.PictureRecorder();
    paintInk(Canvas(rec), Size(width, width), _strokes);
    _pictureWidth = width;
    _pictureOf = _strokes;
    return _picture = rec.endRecording();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, box) {
        _view = box.biggest;
        if (_scroll > _maxScroll) _scroll = _maxScroll;
        final picture = _pictureFor(_w);
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onDown,
                onPointerMove: _onMove,
                onPointerUp: _onUp,
                onPointerCancel: _onUp,
                onPointerSignal: _onSignal,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: boardPaper),
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: _PicturePainter(picture, _scroll),
                      ),
                    ),
                    CustomPaint(
                      painter: _LivePainter(this, _scroll, repaint: _live),
                    ),
                    if (_loaded && _strokes.isEmpty && _pts.isEmpty)
                      IgnorePointer(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              S.boardHint,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.5,
                                color: Color(0xFF9A9A92),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_maxScroll > 0) _scrollbar(),
                  ],
                ),
              ),
              // 工具条浮在白板上面、放在 Listener 外面：点按钮不会在白板上画出点来
              Positioned(left: 8, right: 8, top: 8, child: _toolbar(p)),
              if (_penOptions && !_eraser)
                Positioned(left: 8, top: 8 + _barH + 6, child: _penBar(p)),
            ],
          ),
        );
      },
    );
  }

  /// 右边一条细细的滚动位置
  Widget _scrollbar() {
    final total = _contentHeight;
    final h = max(24.0, _view.height * _view.height / total);
    final top = (_view.height - h) * (_scroll / max(1, _maxScroll));
    return Positioned(
      right: 2,
      top: top,
      width: 3,
      height: h,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0x33000000),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }

  static const _barH = 40.0;

  /// 一组浮着的小按钮（圆角白底、带一点阴影），和 PDF 页面上的浮动工具条一个样子
  Widget _pill(Palette p, List<Widget> children) => Material(
    color: p.surface,
    elevation: 3,
    borderRadius: BorderRadius.circular(_barH / 2),
    child: SizedBox(
      height: _barH,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    ),
  );

  Widget _button(
    Palette p, {
    required String label,
    required Widget icon,
    required VoidCallback? onTap,
    bool selected = false,
  }) => Semantics(
    button: true,
    selected: selected,
    enabled: onTap != null,
    label: label,
    child: Tooltip(
      message: label,
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? p.accentWash : null,
            shape: BoxShape.circle,
          ),
          child: ExcludeSemantics(child: icon),
        ),
      ),
    ),
  );

  Widget _toolbar(Palette p) {
    Color tint(bool on) => on ? p.ink : p.inkFaint;
    Widget action(String label, IconData icon, VoidCallback? onTap) => _button(
      p,
      label: label,
      icon: Icon(icon, size: 19, color: onTap == null ? p.hairline : p.inkSoft),
      onTap: onTap,
    );
    return Row(
      children: [
        _pill(p, [
          _button(
            p,
            label: S.boardPen,
            selected: !_eraser,
            icon: FountainPenIcon(color: tint(!_eraser), size: 19),
            // 已经是钢笔时点一下开关颜色和粗细；从橡皮换回钢笔时顺手打开
            onTap: () => setState(() {
              _penOptions = _eraser || !_penOptions;
              _eraser = false;
            }),
          ),
          _button(
            p,
            label: S.boardEraser,
            selected: _eraser,
            icon: EraserIcon(color: tint(_eraser), size: 19),
            onTap: () => setState(() {
              _eraser = true;
              _penOptions = false;
            }),
          ),
          _button(
            p,
            label: S.boardFingerScroll,
            selected: _fingerScroll,
            icon: Icon(
              Icons.back_hand_outlined,
              size: 18,
              color: tint(_fingerScroll),
            ),
            onTap: () => _setFingerScroll(!_fingerScroll),
          ),
        ]),
        const Spacer(),
        _pill(p, [
          action(
            S.boardUndo,
            Icons.undo_rounded,
            _undo.isEmpty ? null : _undoStep,
          ),
          action(
            S.boardRedo,
            Icons.redo_rounded,
            _redo.isEmpty ? null : _redoStep,
          ),
          action(
            S.boardClear,
            Icons.delete_sweep_outlined,
            _strokes.isEmpty ? null : _clear,
          ),
        ]),
      ],
    );
  }

  /// 点钢笔时出来的一排：三种颜色、三种粗细
  Widget _penBar(Palette p) {
    final colorNames = [S.boardInkBlack, S.boardInkBlue, S.boardInkRed];
    final widthNames = [S.boardThin, S.boardMedium, S.boardThick];
    return _pill(p, [
      for (var i = 0; i < BoardPens.colors.length; i++)
        _button(
          p,
          label: colorNames[i],
          selected: _color == i,
          icon: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: BoardPens.colors[i],
              shape: BoxShape.circle,
            ),
          ),
          onTap: () => setState(() => _color = i),
        ),
      Container(
        width: hairlineWidth,
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: p.hairline,
      ),
      for (var i = 0; i < BoardPens.widths.length; i++)
        _button(
          p,
          label: widthNames[i],
          selected: _width == i,
          icon: Container(
            width: 4.0 + i * 4,
            height: 4.0 + i * 4,
            decoration: BoxDecoration(
              color: _width == i ? BoardPens.colors[_color] : p.inkFaint,
              shape: BoxShape.circle,
            ),
          ),
          onTap: () => setState(() => _width = i),
        ),
    ]);
  }
}

/// 白板的钢笔：整支笔斜放（笔杆、笔握、笔尖），和 PDF 涂鸦笔那个"笔尖 + 波浪线"区分开
class FountainPenIcon extends StatelessWidget {
  const FountainPenIcon({super.key, required this.color, this.size = 22});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _FountainPenPainter(color));
}

class _FountainPenPainter extends CustomPainter {
  _FountainPenPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    canvas.save();
    // 从右上斜到左下，笔尖朝左下；竖着画好再转 45°
    canvas.translate(s / 2, s / 2);
    canvas.rotate(pi / 4);
    final len = s * 1.18, w = s * 0.24;
    final top = -len / 2;
    final fill = Paint()..color = color;
    // 笔杆（顶端圆头）
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(-w / 2, top, w / 2, top + len * 0.5),
        topLeft: Radius.circular(w / 2),
        topRight: Radius.circular(w / 2),
      ),
      fill,
    );
    // 笔握：比笔杆细一点，中间空一道缝分开
    final grip = top + len * 0.53;
    canvas.drawRect(
      Rect.fromLTRB(-w * 0.4, grip, w * 0.4, grip + len * 0.13),
      fill,
    );
    // 笔尖：从笔握下面收成尖
    final nibTop = grip + len * 0.15;
    final nib = Path()
      ..moveTo(-w * 0.4, nibTop)
      ..lineTo(w * 0.4, nibTop)
      ..quadraticBezierTo(w * 0.4, nibTop + len * 0.16, 0, len / 2)
      ..quadraticBezierTo(-w * 0.4, nibTop + len * 0.16, -w * 0.4, nibTop)
      ..close();
    canvas.drawPath(nib, fill);
    // 笔尖中间的缝和气孔
    final cut = Paint()
      ..color = color.computeLuminance() > 0.5
          ? Colors.black.withValues(alpha: 0.35)
          : Colors.white
      ..strokeWidth = s * 0.045
      ..strokeCap = StrokeCap.round;
    final hole = nibTop + len * 0.07;
    canvas.drawCircle(Offset(0, hole), s * 0.04, cut);
    canvas.drawLine(Offset(0, hole), Offset(0, len / 2 - len * 0.05), cut);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FountainPenPainter old) => old.color != color;
}

/// 已经写好的笔迹（一张 Picture），按滑动的位置往上挪
class _PicturePainter extends CustomPainter {
  _PicturePainter(this.picture, this.scroll);

  final ui.Picture picture;
  final double scroll;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(0, -scroll)
      ..drawPicture(picture)
      ..restore();
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.picture != picture || old.scroll != scroll;
}

/// 正在写的这一笔
class _LivePainter extends CustomPainter {
  _LivePainter(this.board, this.scroll, {super.repaint});

  final PdfBoardState board;
  final double scroll;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = board._pts;
    if (pts.isEmpty) return;
    canvas
      ..save()
      ..translate(0, -scroll);
    paintInk(canvas, Size(size.width, size.width), [
      InkStroke(
        BoardPens.colors[board._color],
        BoardPens.widths[board._width],
        pts,
        board._qs,
      ),
    ]);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}

class _Ping extends ChangeNotifier {
  void ping() => notifyListeners();
}
