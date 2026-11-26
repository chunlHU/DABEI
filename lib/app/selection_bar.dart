import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

// 多选时的底部操作栏：长按书或笔记进入多选，操作按键从底部拉出来，
// 占住底部导航的位置（底部导航先藏起来），页面上面的内容不动。

/// 底部导航要不要藏起来（书架、笔记多选时）
class ShellNavHidden extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool hidden) {
    // 页面关掉时（App 退出）这个 provider 可能已经释放了
    if (!ref.mounted) return;
    if (state != hidden) state = hidden;
  }
}

final shellNavHiddenProvider = NotifierProvider<ShellNavHidden, bool>(
  ShellNavHidden.new,
);

/// 操作栏上的一个按键
class PanelAction {
  const PanelAction(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;

  /// null = 现在不能用（灰色）
  final VoidCallback? onTap;
}

/// 底部操作栏：一排图标 + 小字
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.actions});

  final List<PanelAction> actions;

  /// 操作栏的高度（不含手势条）：页面底部留出这么多，最后几本书也能滑上来
  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) =>
          FractionalTranslation(translation: Offset(0, t), child: child),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border(
            top: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 16,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: height,
            child: Row(
              children: [
                for (final a in actions)
                  Expanded(
                    child: Semantics(
                      button: true,
                      enabled: a.onTap != null,
                      label: a.label,
                      child: InkWell(
                        onTap: a.onTap,
                        borderRadius: BorderRadius.circular(12),
                        child: ExcludeSemantics(
                          child: Opacity(
                            opacity: a.onTap == null ? 0.35 : 1,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(a.icon, size: 22, color: p.ink),
                                const SizedBox(height: 4),
                                Text(
                                  a.label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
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
