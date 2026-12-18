import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 可以折叠的一类：图标、名字、一句话说明里面有什么，点一下展开（设置页、阅读统计共用）
class CategoryCard extends StatelessWidget {
  const CategoryCard({
    super.key,
    required this.title,
    required this.icon,
    this.summary,
    required this.open,
    required this.onToggle,
    required this.children,
    this.margin = const EdgeInsets.fromLTRB(16, 5, 16, 5),
    this.mark,
    this.trailing,
  });

  final String title;
  final IconData icon;

  /// 放在图标位置上的自己画的标志（比如 AI 助手的"Ai"）；有它时不画 [icon]
  final Widget? mark;

  /// 标题下面一行灰字；null 不显示（阅读统计不要）
  final String? summary;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  /// 换掉右边展开的箭头（点了进另一页、不在这里展开的，比如隐藏书单）
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: margin,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: open ? p.accentSoft : p.hairline,
            width: open ? 1 : hairlineWidth * 1.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: p.accentWash,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        // 自己画的标志不一定是方的：放在正中（不然会贴在左上角）
                        alignment: Alignment.center,
                        child: mark ?? Icon(icon, size: 18, color: p.accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: AppWeights.semibold,
                                color: p.ink,
                              ),
                            ),
                            if (summary != null) ...[
                              const SizedBox(height: 1),
                              Text(
                                summary!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.inkFaint,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      trailing ??
                          AnimatedRotation(
                            turns: open ? 0.5 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              Icons.expand_more_rounded,
                              color: p.inkFaint,
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: open
                  ? Column(
                      children: [
                        Divider(height: hairlineWidth, color: p.hairline),
                        const SizedBox(height: 4),
                        ...children,
                        const SizedBox(height: 6),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
