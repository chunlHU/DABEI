import 'dart:math';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/sheet_parts.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import 'marks.dart';
import 'note_entry.dart';
import 'note_labels.dart';
import 'note_tiles.dart' show noteTintOf;

/// 选中文字之后能做的事
class SelectionActions {
  const SelectionActions({
    required this.onMark,
    required this.onTextNote,
    required this.onVoiceNote,
    required this.onExcerpt,
    required this.onCopy,
    required this.onMarkAd,
    this.onListen,
    this.onTranslate,
    this.onClear,
  });

  /// 划直线、波浪线、高亮（直接点某个颜色）
  final void Function(MarkStyle style, MarkColor color) onMark;
  final VoidCallback onTextNote;
  final VoidCallback onVoiceNote;

  /// 摘录：成为"摘录"类别的笔记
  final VoidCallback onExcerpt;
  final VoidCallback onCopy;

  /// 标为广告（直接加成净化规则，不用再编辑）
  final VoidCallback onMarkAd;

  /// 从这里听
  final VoidCallback? onListen;

  /// 翻译：交给手机里的翻译应用（不联网、不接 SDK）；不支持时为 null
  final VoidCallback? onTranslate;

  /// 清除选中处的划线（选中的地方有划线时才有）
  final VoidCallback? onClear;
}

/// 选文字：像截屏点选一样——
///
/// - 点一下没选中的字：选中整段；点已选中的字：取消那一句；可以选好几段
/// - 按住上下拖动：拖过的段落整段选上（左右铺满）
/// - 右边两个淡淡的小箭头翻上一页 / 下一页，可以跨页接着选
/// - 选中后底部拉出操作面板（和阅读设置面板一样的样式）：标记（划线、波浪线、高亮，直接点颜色）、笔记、操作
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
    this.dark = false,
  });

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
                    band: _dragging
                        ? Rect.fromLTRB(
                            TextSelectOverlay.bandInset,
                            min(_from!.dy, _to!.dy),
                            size.width - TextSelectOverlay.bandInset,
                            max(_from!.dy, _to!.dy),
                          )
                        : null,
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
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _ActionBar(actions: widget.actions),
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

/// 底部操作面板：两行五列、十个一样大的格子，用底色区分——
/// 听书 / 广告、复制 / 翻译（淡灰），文字笔记 / 语音笔记（和"跳到原文"一样的绿），
/// 下划线 / 波浪线、高亮（"划线"笔记的淡蓝；点一下用第一个颜色，按住用第二个颜色），
/// 摘录（和"摘录"笔记一样的明黄）。广告、摘录写字，其余是图标。选中处有划线时，顶上右边多一个"清除划线"。
class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.actions});

  final SelectionActions actions;

  @override
  Widget build(BuildContext context) {
    final a = actions;
    final p = context.palette;
    final neutral = p.raised;
    // 下划线、波浪线、高亮：笔记里"划线"类别的那种淡蓝
    final markBlue = noteTintOf(context, markNoteColor);
    // 笔记两格和"跳到原文"一样的绿；摘录和"摘录"笔记卡片一样的颜色（明黄）
    final green = p.accent;
    final onGreen = Theme.of(context).colorScheme.onPrimary;
    final excerpt = noteTintOf(context, NoteColor.ochre);
    void mark(MarkStyle style, int which) {
      final colors = MarkColor.choicesFor(style);
      a.onMark(style, colors[min(which, colors.length - 1)]);
    }

    Widget markCell(MarkStyle style, String label) => _Cell(
      label: label,
      hint: S.selectMarkHint,
      color: markBlue,
      onTap: () => mark(style, 0),
      onLongPress: () => mark(style, 1),
      child: SizedBox.square(
        dimension: 30,
        child: CustomPaint(
          painter: _StyleIconPainter(style: style, ink: p.ink),
        ),
      ),
    );

    // 两行五列：听书 / 广告、复制 / 翻译、文字笔记 / 语音笔记、下划线 / 波浪线、高亮 / 摘录
    final columns = <(Widget, Widget)>[
      (
        _Cell(
          label: S.selectListen,
          color: neutral,
          onTap: a.onListen,
          child: Icon(Icons.headphones_outlined, size: 21, color: p.ink),
        ),
        _Cell.text(S.selectAd, color: neutral, onTap: a.onMarkAd),
      ),
      (
        _Cell(
          label: S.copy,
          color: neutral,
          onTap: a.onCopy,
          child: Icon(Icons.copy_rounded, size: 20, color: p.ink),
        ),
        _Cell(
          label: S.selectTranslate,
          color: neutral,
          onTap: a.onTranslate,
          child: Icon(Icons.translate_rounded, size: 21, color: p.ink),
        ),
      ),
      (
        _Cell(
          label: S.selectNoteTextFull,
          color: green,
          onTap: a.onTextNote,
          child: Icon(Icons.edit_note_rounded, size: 24, color: onGreen),
        ),
        _Cell(
          label: S.selectNoteVoiceFull,
          color: green,
          onTap: a.onVoiceNote,
          child: Icon(Icons.mic_none_rounded, size: 22, color: onGreen),
        ),
      ),
      (
        markCell(MarkStyle.line, S.markLine),
        markCell(MarkStyle.wave, S.markWave),
      ),
      (
        markCell(MarkStyle.highlight, S.markHighlight),
        _Cell.text(S.selectExcerpt, color: excerpt, onTap: a.onExcerpt),
      ),
    ];
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) =>
          FractionalTranslation(translation: Offset(0, t), child: child),
      child: Container(
        decoration: sheetDecoration(context),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 13,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Positioned.fill(child: SheetHandle()),
                      if (a.onClear != null)
                        Positioned(
                          right: 0,
                          top: -6,
                          child: _ClearButton(onTap: a.onClear!),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final row in [0, 1]) ...[
                  if (row > 0) const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final (i, c) in columns.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: row == 0 ? c.$1 : c.$2),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 操作区的一格：大小都一样，底色区分用途；图标或者两个字
class _Cell extends StatelessWidget {
  const _Cell({
    required this.label,
    required this.color,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.hint,
  });

  /// 只有字的一格（广告、复制、翻译、摘录）
  _Cell.text(this.label, {required this.color, required this.onTap})
    : onLongPress = null,
      hint = null,
      child = _CellText(label);

  final String label;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      hint: hint,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            onLongPress: onLongPress,
            child: SizedBox(height: 50, child: Center(child: child)),
          ),
        ),
      ),
    );
  }
}

class _CellText extends StatelessWidget {
  const _CellText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 14.5,
          letterSpacing: 1,
          color: context.palette.ink,
        ),
      ),
    ),
  );
}

/// 画"A"和下面的标记
class _StyleIconPainter extends CustomPainter {
  _StyleIconPainter({required this.style, required this.ink});

  final MarkStyle style;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final tp = TextPainter(
      text: TextSpan(
        text: 'A',
        style: TextStyle(
          fontSize: h * 0.46,
          height: 1,
          color: ink,
          fontWeight: AppWeights.medium,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final top = h * 0.24;
    final left = (w - tp.width) / 2;
    if (style == MarkStyle.highlight) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.27, h * 0.2, w * 0.46, h * 0.56),
          const Radius.circular(3),
        ),
        Paint()..color = MarkColor.yellow.color,
      );
    }
    tp.paint(canvas, Offset(left, top));
    tp.dispose();
    if (style == MarkStyle.highlight) return;
    final y = h * 0.76;
    final line = Paint()
      ..color = style == MarkStyle.line
          ? MarkColor.red.color
          : MarkColor.blue.color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final l = w * 0.3, r = w * 0.7;
    if (style == MarkStyle.line) {
      canvas.drawLine(Offset(l, y), Offset(r, y), line);
    } else {
      final path = Path()..moveTo(l, y);
      const n = 3;
      final step = (r - l) / n;
      for (var i = 0; i < n; i++) {
        path.quadraticBezierTo(
          l + step * i + step / 2,
          y + (i.isEven ? -2.2 : 2.2),
          l + step * (i + 1),
          y,
        );
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_StyleIconPainter old) =>
      old.style != style || old.ink != ink;
}

/// 顶上右边的"清除划线"
class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: S.selectClear,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.format_clear_rounded, size: 15, color: p.inkSoft),
                const SizedBox(width: 3),
                Text(
                  S.selectClear,
                  style: TextStyle(fontSize: 12, color: p.inkSoft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 翻页的小箭头：淡淡的，不挡字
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
