import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import 'note_entry.dart';

/// 平板上的随笔记入口：浮在书页上的小圆按钮（和书架上的 AI 小按钮一样大），点一下开始选文字。
/// 平板屏幕大，页脚角落里那支小笔太小、不好点；手机上还是画在页面上的小笔。
///
/// 按钮可以拖到别的位置，松手后贴到近的那一边；位置（左右、上下的比例）由阅读页记在阅读设置里。
class NotePenLayer extends StatefulWidget {
  const NotePenLayer({
    super.key,
    required this.onTap,
    required this.left,
    required this.y,
    required this.onMoved,
    this.dark = false,
  });

  final VoidCallback onTap;

  /// 贴在左边（否则右边）；上下位置（0 最上、1 最下）
  final bool left;
  final double y;
  final void Function(bool left, double y) onMoved;
  final bool dark;

  static const size = 46.0;
  static const margin = 16.0;

  /// 上下留出的地方（页眉、页脚）
  static const topGap = 56.0;
  static const bottomGap = 40.0;

  @override
  State<NotePenLayer> createState() => _NotePenLayerState();
}

class _NotePenLayerState extends State<NotePenLayer> {
  /// 正在拖：按钮左上角的位置；不在拖时为 null（按存下的位置放）
  Offset? _drag;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final pal = context.palette;
    return LayoutBuilder(
      builder: (context, c) {
        const size = NotePenLayer.size, m = NotePenLayer.margin;
        final minY = pad.top + NotePenLayer.topGap;
        final maxY = max(
          minY,
          c.maxHeight - pad.bottom - NotePenLayer.bottomGap - size,
        );
        final rest = Offset(
          widget.left ? m : c.maxWidth - size - m,
          minY + (maxY - minY) * widget.y.clamp(0, 1),
        );
        final at = _drag ?? rest;
        return Stack(
          children: [
            AnimatedPositioned(
              // 拖的时候跟手，松手后滑到贴边的位置
              duration: _drag == null
                  ? const Duration(milliseconds: 220)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: at.dx,
              top: at.dy,
              child: GestureDetector(
                onPanStart: (_) => setState(() => _drag = rest),
                onPanUpdate: (d) => setState(() {
                  final p = (_drag ?? rest) + d.delta;
                  _drag = Offset(
                    p.dx.clamp(0, c.maxWidth - size),
                    p.dy.clamp(minY, maxY),
                  );
                }),
                onPanEnd: (_) {
                  final p = _drag;
                  if (p == null) return;
                  final left = p.dx + size / 2 < c.maxWidth / 2;
                  final y = maxY > minY ? (p.dy - minY) / (maxY - minY) : 1.0;
                  widget.onMoved(left, y);
                  setState(() => _drag = null);
                },
                onPanCancel: () => setState(() => _drag = null),
                child: Tooltip(
                  message: S.noteEntry,
                  child: Material(
                    color: widget.dark ? NoteColors.darkPale : pal.surface,
                    elevation: 3,
                    shadowColor: Colors.black26,
                    shape: CircleBorder(side: BorderSide(color: pal.hairline)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onTap,
                      child: const SizedBox.square(
                        dimension: size,
                        child: Icon(
                          Icons.edit_outlined,
                          size: 22,
                          color: NoteColors.green,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
