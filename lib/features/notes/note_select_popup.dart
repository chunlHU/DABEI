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
/// - 选区上方（放不下时下方）弹出深色的浮动菜单：复制、划线、写想法、摘录、听、更多；
///   "更多"翻到第二屏：波浪线、高亮、语音、翻译、广告、清除划线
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
  });

  /// 选区起点、终点那一行的竖条（这一层的坐标：宽度为 0，上下是那一行的字高）；不在屏幕上时为 null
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
  /// 菜单第几屏（0 常用，1 更多）
  int _page = 0;

  /// 拖柄：按下时手指和拖柄对准的那一点差多少（拖动时保持，手指不挡字）
  Offset _grab = Offset.zero;

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  @override
  void didUpdateWidget(SpanSelectOverlay old) {
    super.didUpdateWidget(old);
    // 重新选了一段：菜单回到第一屏
    if (widget.dragging && !old.dragging) _page = 0;
  }

  Widget _handle(int which, Rect caret) {
    const d = SpanSelectOverlay.handleSize;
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

  /// 拖柄上方那一截竖线（标出选区的头尾）
  Widget _stem(Rect caret) => Positioned(
    left: caret.left - 1,
    top: caret.top,
    width: 2,
    height: caret.height,
    child: const IgnorePointer(child: ColoredBox(color: NoteColors.green)),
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
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (_) => widget.onCancel(),
              onLongPressStart: (d) => widget.onLongPressStart(d.localPosition),
              onLongPressMoveUpdate: (d) =>
                  widget.onLongPressMove(d.localPosition),
              onLongPressEnd: (_) => widget.onLongPressEnd(),
            ),
          ),
          if (start != null) ...[_stem(start), _handle(0, start)],
          if (end != null) ...[_stem(end), _handle(1, end)],
          if (!widget.dragging && (start != null || end != null))
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _MenuLayout(
                  top: (start ?? end)!.top,
                  bottom: (end ?? start)!.bottom,
                  centerX: start != null && end != null && start.top == end.top
                      ? (start.left + end.left) / 2
                      : null,
                  safeTop: safe.top,
                  safeBottom: safe.bottom,
                ),
                child: _Menu(
                  actions: widget.actions,
                  page: _page,
                  onPage: (p) => setState(() => _page = p),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 菜单放在选区上方；上方放不下放下方（让开拖柄）；都放不下（选了一整屏）放在屏幕下部
class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout({
    required this.top,
    required this.bottom,
    required this.centerX,
    required this.safeTop,
    required this.safeBottom,
  });

  final double top;
  final double bottom;

  /// 选区在一行里时菜单对准选区中间；跨行时居中
  final double? centerX;
  final double safeTop;
  final double safeBottom;

  static const gap = 12.0;
  static const side = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) =>
      BoxConstraints.loose(Size(c.maxWidth - side * 2, c.maxHeight));

  @override
  Offset getPositionForChild(Size size, Size child) {
    final cx = centerX ?? size.width / 2;
    final double x = (cx - child.width / 2).clamp(
      side,
      max(side, size.width - side - child.width).toDouble(),
    );
    final above = top - gap - child.height;
    if (above >= safeTop + 8) return Offset(x, above);
    final below = bottom + SpanSelectOverlay.handleSize + gap;
    if (below + child.height <= size.height - safeBottom - 8) {
      return Offset(x, below);
    }
    return Offset(x, size.height - safeBottom - 24 - child.height);
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      old.top != top ||
      old.bottom != bottom ||
      old.centerX != centerX ||
      old.safeTop != safeTop ||
      old.safeBottom != safeBottom;
}

/// 深色圆角的浮动菜单：一排图标，下面一行小字
class _Menu extends StatelessWidget {
  const _Menu({
    required this.actions,
    required this.page,
    required this.onPage,
  });

  final SelectionActions actions;
  final int page;
  final ValueChanged<int> onPage;

  static const _bg = Color(0xF22C2C2E);
  static const _fg = Color(0xFFF2F2F2);

  @override
  Widget build(BuildContext context) {
    final a = actions;
    void mark(MarkStyle style) =>
        a.onMark(style, MarkColor.choicesFor(style).first);
    final items = page == 0
        ? <Widget>[
            _Item(Icons.copy_rounded, S.copy, a.onCopy),
            _Item(
              Icons.format_underlined_rounded,
              S.popMark,
              () => mark(MarkStyle.line),
            ),
            _Item(Icons.edit_note_rounded, S.popThought, a.onTextNote),
            _Item(Icons.format_quote_rounded, S.selectExcerpt, a.onExcerpt),
            if (a.onListen != null)
              _Item(Icons.headphones_outlined, S.popListen, a.onListen),
            _Arrow(forward: true, onTap: () => onPage(1)),
          ]
        : <Widget>[
            _Arrow(forward: false, onTap: () => onPage(0)),
            _Item(Icons.waves_rounded, S.markWave, () => mark(MarkStyle.wave)),
            _Item(
              Icons.border_color_outlined,
              S.markHighlight,
              () => mark(MarkStyle.highlight),
            ),
            _Item(Icons.mic_none_rounded, S.popVoice, a.onVoiceNote),
            if (a.onTranslate != null)
              _Item(Icons.translate_rounded, S.selectTranslate, a.onTranslate),
            _Item(Icons.block_rounded, S.selectAd, a.onMarkAd),
            if (a.onClear != null)
              _Item(Icons.format_clear_rounded, S.popClear, a.onClear),
          ];
    return Material(
      color: _bg,
      elevation: 6,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: items),
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 54,
        height: 60,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: _Menu._fg),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: const TextStyle(fontSize: 11.5, color: _Menu._fg),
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
        width: 30,
        height: 60,
        child: Icon(
          forward ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
          size: 22,
          color: _Menu._fg.withValues(alpha: 0.7),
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
