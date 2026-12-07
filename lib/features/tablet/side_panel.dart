import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tablet.dart';
import '../../app/theme.dart';

// 平板上的分栏：页面这一栏再分成"列表 | 内容"两栏（书单、笔记、"我的"），
// 点开一项的详情时从右边盖上一块面板（不整页打开），点露出来的地方关掉。

/// 页面这一栏至少这么宽（平板横屏，侧栏展开）才分成两栏；竖屏、开着 AI 对话框时照旧一栏。
/// "我的"右边一栏里打开书单时也不再分（不会分成四栏）
const splitMinWidth = 860.0;

/// 中间那一栏（列表）多宽
const splitListWidth = 240.0;

/// 列表 | 内容：中间一栏是列表，右边是选中那一项的内容；中间一道细线
class SplitPane extends StatelessWidget {
  const SplitPane({super.key, required this.list, required this.content});

  final Widget list;
  final Widget content;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: splitListWidth, child: list),
        Container(width: hairlineWidth, color: p.hairline),
        Expanded(child: ColumnSize(child: content)),
      ],
    );
  }
}

/// 中间一栏的一项：选中的有淡淡的底色
class SplitListTile extends StatelessWidget {
  const SplitListTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final String? subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: selected ? p.accentWash : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 10)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: context.titleFont,
                          fontSize: 14.5,
                          color: selected ? p.accent : p.ink,
                        ),
                      ),
                      if (subtitle case final s?)
                        Text(
                          s,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: p.inkFaint),
                        ),
                    ],
                  ),
                ),
                if (trailing case final t?)
                  Text(
                    t,
                    style: TextStyle(
                      fontSize: 12,
                      color: p.inkFaint,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 从右边盖上来的面板：盖住 [child] 右边一大半，左边露出来的一条蒙一层淡灰，点一下关掉。
/// 面板里自己带一个 Navigator：面板里再打开的东西（生成卡片等）也在面板里，不盖满整个屏幕。
class SidePanelHost extends StatelessWidget {
  const SidePanelHost({
    super.key,
    required this.child,
    required this.panel,
    required this.onClose,
  });

  final Widget child;

  /// 面板里的页面（null = 没打开）；换一个 key 就是换了一页
  final Widget? panel;
  final VoidCallback onClose;

  /// 面板占多宽
  static double widthFor(double w) => (w * 0.58).clamp(min(380.0, w), w);

  @override
  Widget build(BuildContext context) {
    final page = panel;
    return LayoutBuilder(
      builder: (context, c) {
        final w = widthFor(c.maxWidth);
        return Stack(
          children: [
            Positioned.fill(child: child),
            if (page != null) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: const ColoredBox(color: Color(0x1F000000)),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: w,
                child: TweenAnimationBuilder<double>(
                  key: page.key,
                  tween: Tween(begin: 1, end: 0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset(w * 0.25 * t, 0),
                    child: Opacity(opacity: 1 - t, child: child),
                  ),
                  child: Material(
                    elevation: 8,
                    shadowColor: Colors.black38,
                    color: context.palette.paper,
                    clipBehavior: Clip.hardEdge,
                    // App 的页面导航已经用着 MaterialApp 的 HeroController，一个不能给两个 Navigator 共用
                    child: ColumnSize(
                      child: HeroControllerScope.none(
                        child: Navigator(
                          pages: [
                            MaterialPage<void>(
                              key: page.key as LocalKey?,
                              child: page,
                            ),
                          ],
                          onDidRemovePage: (_) {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 有没有从右边盖上来的面板开着：开着时书库、书架、笔记页的 AI 小按钮让开（不挡住面板里的按键）
class SidePanelOpen extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool open) {
    if (ref.mounted && state != open) state = open;
  }
}

final sidePanelOpenProvider = NotifierProvider<SidePanelOpen, bool>(
  SidePanelOpen.new,
);
