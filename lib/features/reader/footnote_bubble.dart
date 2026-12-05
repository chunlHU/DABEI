import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';

/// 注释气泡：点正文里的"注"字圆圈，在它旁边（下方放得下放下方，否则上方）浮出注释内容，
/// 长的可以滚动；点空白处、按返回键收起。不蒙暗页面，看注释时还看得见上下文。
Future<void> showFootnoteBubble(
  BuildContext context, {
  required Rect anchor,
  required String text,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: S.close,
  barrierColor: Colors.transparent,
  transitionDuration: const Duration(milliseconds: 140),
  pageBuilder: (context, _, _) => _FootnoteBubble(anchor: anchor, text: text),
  transitionBuilder: (context, a, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
    child: child,
  ),
);

class _FootnoteBubble extends StatelessWidget {
  const _FootnoteBubble({required this.anchor, required this.text});

  final Rect anchor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    return CustomSingleChildLayout(
      delegate: _BubbleLayout(
        anchor: anchor,
        padding: media.padding,
        maxHeight: media.size.height * 0.42,
      ),
      child: Material(
        color: p.surface,
        elevation: 8,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: footnoteColor(context), width: 3),
            ),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  S.footnoteTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: AppWeights.semibold,
                    color: footnoteColor(context),
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  text,
                  style: TextStyle(fontSize: 15, height: 1.65, color: p.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 注释标记的颜色（和页面里画的圆圈一样）
Color footnoteColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFFD08048)
    : const Color(0xFFD86F28);

class _BubbleLayout extends SingleChildLayoutDelegate {
  _BubbleLayout({
    required this.anchor,
    required this.padding,
    required this.maxHeight,
  });

  final Rect anchor;
  final EdgeInsets padding;
  final double maxHeight;

  static const side = 16.0;
  static const gap = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(
    minWidth: min(c.maxWidth - side * 2, 200),
    maxWidth: min(c.maxWidth - side * 2, 520),
    maxHeight: maxHeight,
  );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final double x = (anchor.center.dx - child.width / 2).clamp(
      side,
      max(side, size.width - side - child.width).toDouble(),
    );
    final below = anchor.bottom + gap;
    if (below + child.height <= size.height - padding.bottom - side) {
      return Offset(x, below);
    }
    final above = anchor.top - gap - child.height;
    if (above >= padding.top + side) return Offset(x, above);
    // 上下都放不下：贴着屏幕底部
    return Offset(x, size.height - padding.bottom - side - child.height);
  }

  @override
  bool shouldRelayout(_BubbleLayout old) =>
      old.anchor != anchor ||
      old.padding != padding ||
      old.maxHeight != maxHeight;
}
