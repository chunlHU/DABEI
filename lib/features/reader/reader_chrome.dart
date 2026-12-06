import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../ai/ai_entries.dart' show AiMark;

// 阅读页的菜单（左上角返回键、底部面板）、目录、计时标签（TXT 和 EPUB 共用）。

/// 点屏幕中间呼出菜单时，左上角浮出的返回键：淡淡的小圆钮（和右下角的随手记一样不抢眼）。
/// 不再有顶部菜单栏，也不显示手机的状态栏。
class ReaderBackButton extends StatelessWidget {
  const ReaderBackButton({super.key, required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: S.readerBack,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.maybePop(context),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.surface.withValues(alpha: dark ? 0.55 : 0.75),
              border: Border.all(color: p.hairline, width: hairlineWidth),
            ),
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 16,
              color: p.inkSoft.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部菜单：和编辑笔记时一样，从底部拉出一张圆角面板——
/// 当前章节和进度、进度条，上一章 / 目录 / 笔记 / 听书 / 设置 / 下一章。
class ReaderBottomBar extends StatefulWidget {
  const ReaderBottomBar({
    super.key,
    required this.label,
    required this.percent,
    required this.onJump,
    required this.onToc,
    this.onNotes,
    this.onSettings,
    this.onListen,
    this.listening = false,
    this.onAutoRead,
    this.autoReading = false,
    this.onAsk,
    this.extra,
    this.dragLabel,
    this.onPrevChapter,
    this.onNextChapter,
  });

  /// 当前章节名
  final String label;

  /// 全书进度 0–1
  final double percent;

  /// 拖动进度条时显示的章节名；返回 null 时不显示
  final String? Function(double percent)? dragLabel;
  final ValueChanged<double>? onJump;
  final VoidCallback onToc;

  /// 本书笔记
  final VoidCallback? onNotes;

  /// 阅读设置（字号、主题、翻页方式等）
  final VoidCallback? onSettings;

  /// 听书（在听时按钮是实心的耳机）
  final VoidCallback? onListen;
  final bool listening;

  /// 自动阅读（面板右上角的小按钮；听书时不能点）
  final VoidCallback? onAutoRead;
  final bool autoReading;

  /// AI 问答（自动阅读小按钮左边）
  final VoidCallback? onAsk;

  /// 再加的按钮（TXT 的"编码"）
  final Widget? extra;
  final VoidCallback? onPrevChapter;
  final VoidCallback? onNextChapter;

  @override
  State<ReaderBottomBar> createState() => _ReaderBottomBarState();
}

class _ReaderBottomBarState extends State<ReaderBottomBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final percent = _drag ?? widget.percent;
    final title = _drag == null
        ? widget.label
        : (widget.dragLabel?.call(_drag!) ?? '');
    final label = '$title  ${(percent * 100).toStringAsFixed(1)}%'.trim();
    final p = context.palette;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) =>
          FractionalTranslation(translation: Offset(0, t), child: child),
      child: Container(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 18,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 和底部面板一样的小把手
                Container(
                  width: 32,
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: p.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                // 右上角留出自动阅读小按钮的位置，章节名左右对称地让开
                Row(
                  children: [
                    SizedBox(width: widget.onAsk == null ? 40 : 80),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          letterSpacing: 0.5,
                          color: p.inkSoft,
                        ),
                      ),
                    ),
                    if (widget.onAsk != null)
                      SizedBox(
                        width: 40,
                        child: _AskChip(onTap: widget.onAsk!),
                      ),
                    SizedBox(
                      width: 40,
                      child: _AutoReadChip(
                        onTap: widget.onAutoRead,
                        active: widget.autoReading,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: widget.onPrevChapter,
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.readerPrevChapter),
                    ),
                    Expanded(
                      child: Slider(
                        value: percent.clamp(0, 1),
                        onChanged: widget.onJump == null
                            ? null
                            : (v) => setState(() => _drag = v),
                        onChangeEnd: (v) {
                          setState(() => _drag = null);
                          widget.onJump?.call(v);
                        },
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onNextChapter,
                      style: TextButton.styleFrom(
                        foregroundColor: p.inkSoft,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(S.readerNextChapter),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    ReaderToolButton(
                      onPressed: widget.onToc,
                      icon: Icons.format_list_bulleted_rounded,
                      label: S.readerToc,
                    ),
                    // 听书在前、笔记在后
                    if (widget.onListen != null || widget.listening)
                      ReaderToolButton(
                        onPressed: widget.onListen,
                        icon: widget.listening
                            ? Icons.headphones_rounded
                            : Icons.headphones_outlined,
                        label: S.listen,
                      ),
                    if (widget.onNotes != null)
                      ReaderToolButton(
                        onPressed: widget.onNotes!,
                        icon: Icons.edit_note_rounded,
                        label: S.readerNotes,
                      ),
                    if (widget.onSettings != null)
                      ReaderToolButton(
                        onPressed: widget.onSettings!,
                        icon: Icons.tune_rounded,
                        label: S.readerSettings,
                      ),
                    ?widget.extra,
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部面板右上角的 AI 问答小按钮（和自动阅读的小按钮一个样子）
class _AskChip extends StatelessWidget {
  const _AskChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        tooltip: S.aiAskBook,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(
          side: BorderSide(color: p.hairline, width: hairlineWidth * 2),
        ),
        icon: AiMark(color: p.inkSoft, fontSize: 15),
      ),
    );
  }
}

/// 底部面板右上角的自动阅读小按钮（在自动阅读时是实心的绿色）
class _AutoReadChip extends StatelessWidget {
  const _AutoReadChip({required this.onTap, required this.active});

  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        tooltip: S.autoRead,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(
          backgroundColor: active ? p.accentWash : null,
          side: BorderSide(
            color: active ? p.accentSoft : p.hairline,
            width: hairlineWidth * 2,
          ),
        ),
        icon: Icon(
          Icons.motion_photos_auto_outlined,
          color: onTap == null
              ? p.inkFaint.withValues(alpha: 0.5)
              : (active ? p.accent : p.inkSoft),
        ),
      ),
    );
  }
}

/// 底栏中间的按钮：图标在上、字在下（放得下 5 个）。
class ReaderToolButton extends StatelessWidget {
  const ReaderToolButton({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
  });

  /// null：自己不响应点击（放在弹出菜单按钮里时由外面处理）
  final VoidCallback? onPressed;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onPressed,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 21, color: context.palette.ink),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.5,
              color: context.palette.inkSoft,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 目录里的一项。
class TocItem<T> {
  const TocItem(this.title, this.level, this.target);

  final String title;

  /// 1 = 卷 / 部，2 = 章，3 及以上 = 更深的小节
  final int level;

  /// 点击后跳转的目标（由阅读页解释）
  final T target;
}

/// 目录列表：高亮当前章节、自动滚到当前章节。点击后返回该项的 [TocItem.target]。
class TocList<T> extends StatelessWidget {
  const TocList({
    super.key,
    required this.items,
    required this.current,
    required this.height,
  });

  final List<TocItem<T>> items;

  /// 当前所在的那一项（下标）
  final int current;
  final double height;

  static const _itemExtent = 48.0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          '${S.readerToc}（${items.where((e) => e.level >= 2).length}）',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: items.length,
          itemExtent: _itemExtent,
          controller: ScrollController(
            initialScrollOffset: max(0, current * _itemExtent - height * 0.3),
          ),
          itemBuilder: (context, k) {
            final item = items[k];
            final volume = item.level == 1;
            return ListTile(
              dense: true,
              selected: k == current,
              contentPadding: EdgeInsets.only(
                left: 16.0 * min(item.level, 4),
                right: 16,
              ),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: volume
                    ? TextStyle(fontWeight: AppWeights.semibold)
                    : null,
              ),
              onTap: () => Navigator.pop(context, item.target),
            );
          },
        ),
      ),
    ],
  );
}

/// 弹出目录面板；[child] 通常是 [TocList]，也可以是"目录生成中"的进度。
Future<T?> showTocSheet<T>(
  BuildContext context,
  Widget Function(BuildContext, double height) child,
) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  builder: (ctx) {
    final height = MediaQuery.sizeOf(ctx).height * 0.75;
    return SizedBox(height: height, child: child(ctx, height));
  },
);
