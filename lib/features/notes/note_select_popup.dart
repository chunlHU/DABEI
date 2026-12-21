import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import 'marks.dart';
import 'note_entry.dart';
import 'note_select.dart' show SelectionActions;

/// "长按拖选"的选文字层（多数阅读 App 的习惯）：
///
/// - 长按一个词选中它，手指不松开接着拖，逐字扩大（由阅读页处理，这一层只转发手势）
/// - 松手后选区两头各一个水滴形拖柄，拖动可以微调
/// - 选区上方（放不下时下方）弹出深色的浮动菜单（[SelectionMenu]）
/// - 点别处取消；在别处再长按，从那里重新选
///
/// 选中的字由阅读页画在页面里；这一层不蒙整页，只放拖柄和菜单。
class SpanSelectOverlay extends StatefulWidget {
  const SpanSelectOverlay({
    super.key,
    required this.start,
    required this.end,
    required this.dragging,
    required this.actions,
    required this.onCancel,
    required this.onLongPressStart,
    required this.onLongPressMove,
    required this.onLongPressEnd,
    required this.onHandleStart,
    required this.onHandleMove,
    required this.onHandleEnd,
    this.anchor,
    this.passThrough = false,
  });

  /// 不盖住整页：点、长按、拖动、缩放都落到下面的页面上，由阅读页自己处理（PDF 选区显示着时
  /// 还能拖动、缩放页面）；这一层只有拖柄和菜单接手势
  final bool passThrough;

  /// 两头都不在这一页上时（点的划线跨了页），菜单对着它放（这一层的坐标）
  final Rect? anchor;

  /// 选区起点、终点那一行的竖条（这一层的坐标：宽度为 0，上下是那一行的字高）；不在屏幕上时为 null。
  /// 竖排时是横条（高度为 0，左右是那一列的宽）
  final Rect? start;
  final Rect? end;

  /// 手指还按着（长按拖动或拖柄）：先不弹菜单
  final bool dragging;
  final SelectionActions actions;
  final VoidCallback onCancel;

  /// 在选区外再长按：从那里重新选（这一层的坐标）
  final void Function(Offset local) onLongPressStart;
  final void Function(Offset local) onLongPressMove;
  final VoidCallback onLongPressEnd;

  /// 开始拖拖柄（0 起点、1 终点）；拖动中给出拖柄对准的那一点（这一层的坐标，在那一行的中间）
  final void Function(int which) onHandleStart;
  final void Function(Offset local) onHandleMove;
  final VoidCallback onHandleEnd;

  /// 拖柄的圆点直径
  static const handleSize = 18.0;

  @override
  State<SpanSelectOverlay> createState() => _SpanSelectOverlayState();
}

class _SpanSelectOverlayState extends State<SpanSelectOverlay> {
  /// 每重新选一次加一：菜单换一个新的
  int _serial = 0;

  /// 拖柄：按下时手指和拖柄对准的那一点差多少（拖动时保持，手指不挡字）
  Offset _grab = Offset.zero;

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  @override
  void didUpdateWidget(SpanSelectOverlay old) {
    super.didUpdateWidget(old);
    // 重新选了一段（长按、拖柄）：菜单从头来
    if (widget.dragging && !old.dragging) _serial++;
  }

  Widget _handle(int which, Rect caret) {
    const d = SpanSelectOverlay.handleSize;
    if (caret.height == 0) return _crossHandle(which, caret);
    // 起点的圆点挂在左下、尖角朝右上；终点的挂在右下、尖角朝左上
    final left = which == 0 ? caret.left - d : caret.left;
    return Positioned(
      // 点击区域比圆点大一圈，好按
      left: left - 12,
      top: caret.bottom - 4,
      width: d + 24,
      height: d + 20,
      child: Semantics(
        label: which == 0 ? S.popHandleStart : S.popHandleEnd,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (s) {
            _grab =
                Offset(caret.left, caret.center.dy) - _local(s.globalPosition);
            widget.onHandleStart(which);
          },
          onPanUpdate: (u) =>
              widget.onHandleMove(_local(u.globalPosition) + _grab),
          onPanEnd: (_) {
            widget.onHandleEnd();
            HapticFeedback.selectionClick();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            child: CustomPaint(painter: _HandlePainter(start: which == 0)),
          ),
        ),
      ),
    );
  }

  /// 竖排的拖柄：起点的挂在横条右上、终点的挂在横条左下，拖动时对准横条的中点
  Widget _crossHandle(int which, Rect caret) {
    const d = SpanSelectOverlay.handleSize;
    final start = which == 0;
    return Positioned(
      left: (start ? caret.right : caret.left - d) - 12,
      top: start ? caret.top - d - 16 : caret.top - 4,
      width: d + 24,
      height: d + 20,
      child: Semantics(
        label: start ? S.popHandleStart : S.popHandleEnd,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (s) {
            _grab = caret.center - _local(s.globalPosition);
            widget.onHandleStart(which);
          },
          onPanUpdate: (u) =>
              widget.onHandleMove(_local(u.globalPosition) + _grab),
          onPanEnd: (_) {
            widget.onHandleEnd();
            HapticFeedback.selectionClick();
          },
          child: Padding(
            padding: start
                ? const EdgeInsets.fromLTRB(12, 16, 12, 4)
                : const EdgeInsets.fromLTRB(12, 4, 12, 16),
            child: RotatedBox(
              quarterTurns: start ? 2 : 0,
              child: CustomPaint(painter: _HandlePainter(start: true)),
            ),
          ),
        ),
      ),
    );
  }

  /// 拖柄上方那一截竖线（标出选区的头尾）；竖排时是横线
  Widget _stem(Rect caret) => caret.height == 0
      ? Positioned(
          left: caret.left,
          top: caret.top - 1,
          width: caret.width,
          height: 2,
          child: const IgnorePointer(
            child: ColoredBox(color: NoteColors.green),
          ),
        )
      : Positioned(
          left: caret.left - 1,
          top: caret.top,
          width: 2,
          height: caret.height,
          child: const IgnorePointer(
            child: ColoredBox(color: NoteColors.green),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final start = widget.start, end = widget.end;
    final safe = MediaQuery.paddingOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onCancel();
      },
      child: Stack(
        children: [
          if (!widget.passThrough)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (_) => widget.onCancel(),
                onLongPressStart: (d) =>
                    widget.onLongPressStart(d.localPosition),
                onLongPressMoveUpdate: (d) =>
                    widget.onLongPressMove(d.localPosition),
                onLongPressEnd: (_) => widget.onLongPressEnd(),
              ),
            ),
          if (start != null) ...[_stem(start), _handle(0, start)],
          if (end != null) ...[_stem(end), _handle(1, end)],
          if (!widget.dragging &&
              (start != null || end != null || widget.anchor != null))
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: SelectionMenuLayout(
                  // 竖排时起点的拖柄挂在横条上方：菜单再往上让开它
                  top:
                      (start ?? end ?? widget.anchor)!.top -
                      (start != null && start.height == 0
                          ? SpanSelectOverlay.handleSize + 8
                          : 0),
                  bottom: (end ?? start ?? widget.anchor)!.bottom,
                  centerX: start != null && end != null && start.top == end.top
                      ? (start.left + end.left) / 2
                      : null,
                  safeTop: safe.top,
                  safeBottom: safe.bottom,
                ),
                child: SelectionMenu(
                  // 重新选了一段：菜单从头来（第一屏、没点划线）
                  key: ValueKey(_serial),
                  actions: widget.actions,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 菜单放在选区上方；上方放不下放下方（让开拖柄）；都放不下（选了一整屏）放在屏幕下部
class SelectionMenuLayout extends SingleChildLayoutDelegate {
  SelectionMenuLayout({
    required this.top,
    required this.bottom,
    required this.centerX,
    required this.safeTop,
    required this.safeBottom,
    this.below = SpanSelectOverlay.handleSize,
  });

  final double top;
  final double bottom;

  /// 选区在一行里时菜单对准选区中间；跨行时居中
  final double? centerX;
  final double safeTop;
  final double safeBottom;

  /// 放在选区下方时多让开多少（拖柄的高度）
  final double below;

  static const gap = 12.0;
  static const side = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(constraints.maxWidth - side * 2, constraints.maxHeight),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final child = childSize;
    final cx = centerX ?? size.width / 2;
    final double x = (cx - child.width / 2).clamp(
      side,
      max(side, size.width - side - child.width).toDouble(),
    );
    final above = top - gap - child.height;
    if (above >= safeTop + 8) return Offset(x, above);
    final under = bottom + below + gap;
    if (under + child.height <= size.height - safeBottom - 8) {
      return Offset(x, under);
    }
    return Offset(x, size.height - safeBottom - 24 - child.height);
  }

  @override
  bool shouldRelayout(SelectionMenuLayout old) =>
      old.top != top ||
      old.bottom != bottom ||
      old.centerX != centerX ||
      old.safeTop != safeTop ||
      old.safeBottom != safeBottom ||
      old.below != below;
}

/// 选中文字后浮在选区旁边的深色菜单（三种选文字方式共用）：
/// 复制、划线、写想法、说一句、摘录、问 AI、翻译、广告（PDF 没有）。
///
/// - 一行放得下（平板、横屏）就一行全放；放不下时放前面几个，右边一个小箭头翻到其余的
/// - 点"划线"：先用上一次的样式和颜色划上，菜单上面再出一排样式和颜色，点了就换掉刚划的
/// - 点的是已有的划线（[SelectionActions.editingMark]）："划线"换成"删除划线"
class SelectionMenu extends StatefulWidget {
  const SelectionMenu({super.key, required this.actions});

  final SelectionActions actions;

  /// 一个按键多宽、多高；翻页小箭头多宽
  static const itemWidth = 54.0;
  static const itemHeight = 60.0;
  static const arrowWidth = 30.0;

  @override
  State<SelectionMenu> createState() => _SelectionMenuState();
}

class _SelectionMenuState extends State<SelectionMenu> {
  /// 第几屏（放不下一行时）
  int _page = 0;

  /// 点了"划线"：上面那一排正在用的样式和颜色（null = 没点）
  (MarkStyle, MarkColor)? _mark;

  static const _bg = Color(0xF22C2C2E);
  static const _fg = Color(0xFFF2F2F2);

  void _markNow() {
    final m = widget.actions.lastMark;
    widget.actions.onMark(m.$1, m.$2);
    setState(() => _mark = m);
  }

  void _change(MarkStyle style, MarkColor color) {
    if (_mark == (style, color)) return;
    widget.actions.onMark(style, color);
    setState(() => _mark = (style, color));
  }

  List<Widget> _items() {
    final a = widget.actions;
    return [
      _Item(Icons.copy_rounded, S.copy, a.onCopy),
      if (a.editingMark && a.onClear != null)
        _Item(Icons.format_clear_rounded, S.popDeleteMark, a.onClear)
      else
        _Item(
          Icons.format_underlined_rounded,
          S.popMark,
          _mark == null ? _markNow : null,
          active: _mark != null,
        ),
      _Item(Icons.edit_note_rounded, S.popThought, a.onTextNote),
      _Item(Icons.mic_none_rounded, S.popSay, a.onVoiceNote),
      _Item(Icons.format_quote_rounded, S.selectExcerpt, a.onExcerpt),
      if (a.onAsk != null)
        _Item(Icons.auto_awesome_outlined, S.popAsk, a.onAsk),
      if (a.onTranslate != null)
        _Item(Icons.translate_rounded, S.selectTranslate, a.onTranslate),
      if (a.onMarkAd != null)
        _Item(Icons.block_rounded, S.selectAd, a.onMarkAd),
    ];
  }

  Widget _pill(Widget child) => Material(
    color: _bg,
    elevation: 6,
    shadowColor: Colors.black54,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: const EdgeInsets.all(4), child: child),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const w = SelectionMenu.itemWidth;
      const arrow = SelectionMenu.arrowWidth;
      final items = _items();
      final room = c.maxWidth - 8;
      List<Widget> row;
      if (items.length * w <= room) {
        row = items;
      } else {
        // 第一屏放得下几个（留出箭头），其余翻到第二屏
        final first = max(1, ((room - arrow) / w).floor());
        final page = _page.clamp(0, 1);
        row = page == 0
            ? [
                ...items.take(first),
                _Arrow(forward: true, onTap: () => setState(() => _page = 1)),
              ]
            : [
                _Arrow(forward: false, onTap: () => setState(() => _page = 0)),
                ...items.skip(first),
              ];
      }
      final menu = _pill(
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: row),
        ),
      );
      final mark = _mark;
      if (mark == null) return menu;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: _MarkPicker(current: mark, onPick: _change),
            ),
          ),
          const SizedBox(height: 6),
          menu,
        ],
      );
    },
  );
}

/// 点了"划线"后菜单上面那一排：直线、波浪线、高亮，再是这种样式的几个颜色
class _MarkPicker extends StatelessWidget {
  const _MarkPicker({required this.current, required this.onPick});

  final (MarkStyle, MarkColor) current;
  final void Function(MarkStyle style, MarkColor color) onPick;

  static String _styleName(MarkStyle s) => switch (s) {
    MarkStyle.line => S.markLine,
    MarkStyle.wave => S.markWave,
    MarkStyle.highlight => S.markHighlight,
  };

  @override
  Widget build(BuildContext context) {
    final (style, color) = current;
    final colors = MarkColor.choicesFor(style);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final s in MarkStyle.values)
          _PickerButton(
            label: _styleName(s),
            selected: s == style,
            onTap: () {
              // 换样式时颜色尽量不变（直线和波浪线之间），换到高亮用它的第一个颜色
              final choices = MarkColor.choicesFor(s);
              onPick(s, choices.contains(color) ? color : choices.first);
            },
            child: SizedBox.square(
              dimension: 22,
              child: CustomPaint(
                painter: MarkStyleIconPainter(
                  style: s,
                  ink: _SelectionMenuState._fg,
                  color: s == style ? color.color : null,
                ),
              ),
            ),
          ),
        Container(
          width: 1,
          height: 22,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          color: _SelectionMenuState._fg.withValues(alpha: 0.25),
        ),
        for (final (i, c) in colors.indexed)
          _PickerButton(
            label: S.markColorNames[c.index],
            selected: c == color,
            onTap: () => onPick(style, c),
            child: Container(
              key: ValueKey('markColor$i'),
              width: 20,
              height: 20,
              decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
            ),
          ),
      ],
    );
  }
}

class _PickerButton extends StatelessWidget {
  const _PickerButton({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: selected
            ? BoxDecoration(
                color: _SelectionMenuState._fg.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: child,
      ),
    ),
  );
}

/// 直线、波浪线、高亮的小图标：一个"文"字，下面画线 / 底下铺色
class MarkStyleIconPainter extends CustomPainter {
  MarkStyleIconPainter({required this.style, required this.ink, this.color});

  final MarkStyle style;
  final Color ink;

  /// 线和高亮的颜色（null 用字的颜色）
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = color ?? ink;
    if (style == MarkStyle.highlight) {
      canvas.drawRRect(
        RRect.fromLTRBR(0, h * 0.12, w, h * 0.88, const Radius.circular(3)),
        Paint()..color = c.withValues(alpha: color == null ? 0.25 : 0.7),
      );
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '文',
        style: TextStyle(fontSize: h * 0.62, color: ink, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.14));
    tp.dispose();
    if (style == MarkStyle.highlight) return;
    final line = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final y = h * 0.9;
    if (style == MarkStyle.line) {
      canvas.drawLine(Offset(w * 0.1, y), Offset(w * 0.9, y), line);
      return;
    }
    final path = Path()..moveTo(w * 0.1, y);
    const waves = 3;
    final step = w * 0.8 / waves;
    for (var i = 0; i < waves; i++) {
      final x = w * 0.1 + step * i;
      path
        ..quadraticBezierTo(x + step / 4, y - 2.5, x + step / 2, y)
        ..quadraticBezierTo(x + step * 3 / 4, y + 2.5, x + step, y);
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(MarkStyleIconPainter old) =>
      old.style != style || old.ink != ink || old.color != color;
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, this.onTap, {this.active = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// 正在用（点了"划线"后它亮着）
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: SelectionMenu.itemWidth,
        height: SelectionMenu.itemHeight,
        decoration: active
            ? BoxDecoration(
                color: _SelectionMenuState._fg.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: _SelectionMenuState._fg),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: const TextStyle(
                fontSize: 11.5,
                color: _SelectionMenuState._fg,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.forward, required this.onTap});

  final bool forward;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: forward ? S.popMore : S.popBack,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: SelectionMenu.arrowWidth,
        height: SelectionMenu.itemHeight,
        child: Icon(
          forward ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
          size: 22,
          color: _SelectionMenuState._fg.withValues(alpha: 0.7),
        ),
      ),
    ),
  );
}

/// 水滴形拖柄：圆点加一个尖角，起点的尖角在右上、终点的在左上（指着选区的头尾）
class _HandlePainter extends CustomPainter {
  _HandlePainter({required this.start});

  final bool start;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, size.height - r);
    final corner = Offset(start ? size.width : 0, size.height - r * 2);
    final path = Path()
      ..addOval(Rect.fromCircle(center: c, radius: r))
      ..addRect(Rect.fromPoints(corner, Offset(r, size.height - r)));
    canvas.drawPath(path, Paint()..color = NoteColors.green);
  }

  @override
  bool shouldRepaint(_HandlePainter old) => old.start != start;
}
