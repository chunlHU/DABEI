import 'dart:math';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import 'marks.dart';
import 'note_entry.dart';
import 'note_select_popup.dart';

/// 选中文字之后能做的事
class SelectionActions {
  const SelectionActions({
    required this.onMark,
    required this.onTextNote,
    required this.onVoiceNote,
    required this.onExcerpt,
    required this.onCopy,
    this.onMarkAd,
    this.lastMark = (MarkStyle.line, MarkColor.red),
    this.onAsk,
    this.onTranslate,
    this.onClear,
    this.editingMark = false,
  });

  /// 划直线、波浪线、高亮。浮动菜单里点"划线"先用 [lastMark] 划上（选区不收起），
  /// 再在上面一排换样式、换颜色时又调一次（换掉刚划的那条）
  final void Function(MarkStyle style, MarkColor color) onMark;

  /// 上一次划线用的样式和颜色
  final (MarkStyle, MarkColor) lastMark;
  final VoidCallback onTextNote;
  final VoidCallback onVoiceNote;

  /// 摘录：成为"摘录"类别的笔记
  final VoidCallback onExcerpt;
  final VoidCallback onCopy;

  /// 标为广告（直接加成净化规则，不用再编辑）；PDF 没有净化，为 null 时不显示
  final VoidCallback? onMarkAd;

  /// 问 AI：打开"问这本书"，选中的文字作为引用；没设置 AI 等情况下为 null
  final VoidCallback? onAsk;

  /// 翻译：交给手机里的翻译应用（不联网、不接 SDK）；不支持时为 null
  final VoidCallback? onTranslate;

  /// 清除选中处的划线（选中的地方有划线时才有）
  final VoidCallback? onClear;

  /// 点的是已有的划线（选区就是那条划线）："划线"换成"删除划线"
  final bool editingMark;
}

/// 选文字：像截屏点选一样——
///
/// - 点一下没选中的字：选中整段；点已选中的字：取消那一句；可以选好几段
/// - 按住上下拖动：拖过的段落整段选上（左右铺满）；竖排时左右拖动、上下铺满
/// - 右边两个淡淡的小箭头翻上一页 / 下一页，可以跨页接着选
/// - 选中后在选区旁边浮出和"长按拖选"一样的深色菜单（[SelectionMenu]）
///
/// 选中的字、整页的蒙层（像截图）由阅读页画在页面里（跟着页面走）；这一层只管手势、拖动的框和按钮。
class TextSelectOverlay extends StatefulWidget {
  const TextSelectOverlay({
    super.key,
    required this.selectedChars,
    required this.onTap,
    required this.onDrag,
    required this.onDragEnd,
    required this.onPage,
    required this.onCancel,
    required this.actions,
    required this.cancelRect,
    this.selectionBounds,
    this.selectionCenterX,
    this.dark = false,
    this.vertical = false,
  });

  /// 竖排：拖动的框是竖的（左右拖过的列整段选上，上下铺满）
  final bool vertical;

  /// 选中的字在这一屏上占的范围（这一层的坐标）：浮动菜单放在它上面或下面；不在屏幕上时为 null
  final Rect? selectionBounds;

  /// 浮动菜单左右对准哪里（这一层的坐标）：平板横屏两页并排时对准选中的字所在的那一页；null 居中
  final double? selectionCenterX;

  /// 选了多少字（0 = 还没选）
  final int selectedChars;

  /// 点了一下（这一层的坐标）
  final void Function(Offset point) onTap;

  /// 拖动中：从 [from] 拖到 [to]（这一层的坐标）
  final void Function(Offset from, Offset to) onDrag;
  final VoidCallback onDragEnd;

  /// 翻页（1 下一页，-1 上一页）
  final void Function(int dir) onPage;
  final VoidCallback onCancel;
  final SelectionActions actions;

  /// 还没选时"取消"放在随笔记小笔的位置
  final Rect cancelRect;
  final bool dark;

  /// 拖动的框离屏幕左右边多远（阅读页按同样的宽度在页面上留出不蒙的地方）
  static const bandInset = 6.0;

  @override
  State<TextSelectOverlay> createState() => TextSelectOverlayState();
}

class TextSelectOverlayState extends State<TextSelectOverlay> {
  Offset? _from;
  Offset? _to;

  bool get _dragging => _from != null;

  void _onPanStart(DragStartDetails d) => setState(() {
    _from = d.localPosition;
    _to = d.localPosition;
  });

  void _onPanUpdate(DragUpdateDetails d) {
    setState(() => _to = d.localPosition);
    widget.onDrag(_from!, d.localPosition);
  }

  void _onPanEnd(DragEndDetails _) {
    setState(() {
      _from = null;
      _to = null;
    });
    widget.onDragEnd();
    HapticFeedback.selectionClick();
  }

  void _onTapUp(TapUpDetails d) {
    widget.onTap(d.localPosition);
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) widget.onCancel();
    },
    child: LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final top = MediaQuery.paddingOf(context).top;
        final selected = widget.selectedChars > 0;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onPanStart: _onPanStart,
                onPanUpdate: _onPanUpdate,
                onPanEnd: _onPanEnd,
                onTapUp: _onTapUp,
                child: CustomPaint(
                  painter: _BandPainter(
                    band: !_dragging
                        ? null
                        : widget.vertical
                        ? Rect.fromLTRB(
                            min(_from!.dx, _to!.dx),
                            TextSelectOverlay.bandInset,
                            max(_from!.dx, _to!.dx),
                            size.height - TextSelectOverlay.bandInset,
                          )
                        : Rect.fromLTRB(
                            TextSelectOverlay.bandInset,
                            min(_from!.dy, _to!.dy),
                            size.width - TextSelectOverlay.bandInset,
                            max(_from!.dy, _to!.dy),
                          ),
                  ),
                ),
              ),
            ),
            // 顶部提示：怎么选、选了多少字；选了以后右边一个"×"退出
            if (!_dragging)
              Positioned(
                left: 12,
                right: 12,
                top: top + 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: _Hint(
                        selected
                            ? S.selectCount(widget.selectedChars)
                            : widget.vertical
                            ? S.selectHintVertical
                            : S.selectHint,
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 8),
                      _CloseDot(onTap: widget.onCancel),
                    ],
                  ],
                ),
              ),
            // 右边两个淡淡的翻页箭头：跨页接着选
            Positioned(
              right: 6,
              top: size.height / 2 - 52,
              child: Column(
                children: [
                  _PageArrow(
                    up: true,
                    dark: widget.dark,
                    onTap: () => widget.onPage(-1),
                  ),
                  const SizedBox(height: 16),
                  _PageArrow(
                    up: false,
                    dark: widget.dark,
                    onTap: () => widget.onPage(1),
                  ),
                ],
              ),
            ),
            if (selected && !_dragging)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: SelectionMenuLayout(
                    top: widget.selectionBounds?.top ?? size.height,
                    bottom: widget.selectionBounds?.bottom ?? size.height,
                    centerX: widget.selectionCenterX,
                    safeTop: top + 52,
                    safeBottom: MediaQuery.paddingOf(context).bottom,
                    below: 0,
                  ),
                  child: SelectionMenu(actions: widget.actions),
                ),
              )
            else if (!selected)
              Positioned.fromRect(
                rect: widget.cancelRect,
                child: _CancelPill(onTap: widget.onCancel),
              ),
          ],
        );
      },
    ),
  );
}

/// 拖动时的框（左右铺满）：边线和四个角的粗线，和第一版框选一样。
/// 框外的蒙层、框里不蒙由阅读页画在页面上。
class _BandPainter extends CustomPainter {
  _BandPainter({required this.band});

  final Rect? band;

  @override
  void paint(Canvas canvas, Size size) {
    final r = band;
    if (r == null || r.isEmpty) return;
    canvas.drawRect(
      r,
      Paint()
        ..color = NoteColors.green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final corner = Paint()
      ..color = NoteColors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final l = min(16.0, min(r.width, r.height) / 2);
    for (final (c, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas
        ..drawLine(c, c + Offset(l * dx, 0), corner)
        ..drawLine(c, c + Offset(0, l * dy), corner);
    }
  }

  @override
  bool shouldRepaint(_BandPainter old) => old.band != band;
}

class _PageArrow extends StatelessWidget {
  const _PageArrow({required this.up, required this.dark, required this.onTap});

  final bool up;
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: up ? S.selectPrevPage : S.selectNextPage,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.08),
          ),
          child: Icon(
            up
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.45),
          ),
        ),
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xB3000000),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 13),
        ),
      ),
    ),
  );
}

/// 顶部提示右边的"×"：退出选文字
class _CloseDot extends StatelessWidget {
  const _CloseDot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: S.noteCancel,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          color: Color(0xB3000000),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close_rounded, size: 17, color: Colors.white),
      ),
    ),
  );
}

class _CancelPill extends StatelessWidget {
  const _CancelPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: S.noteCancel,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xCCFFFFFF),
          borderRadius: BorderRadius.circular(NoteEntryTarget.cancelHeight / 2),
          border: Border.all(color: const Color(0x33000000), width: 0.5),
        ),
        child: Text(
          S.noteCancel,
          style: const TextStyle(
            fontSize: 12.5,
            height: 1,
            letterSpacing: 3,
            color: Color(0xFF555555),
          ),
        ),
      ),
    ),
  );
}
