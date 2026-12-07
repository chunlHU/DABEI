import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/pills.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import 'tablet_prefs.dart';
import 'tablet_sidebar.dart';

/// 设置里"平板布局"这一类（只在平板上出现）：侧栏展开、AI 对话框的位置、侧栏显示哪些项和先后
class TabletSettingsRows extends ConsumerWidget {
  const TabletSettingsRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(tabletPrefsProvider);
    final ctl = ref.read(tabletPrefsProvider.notifier);
    final pal = context.palette;
    Widget hint(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Text(
        t,
        style: TextStyle(fontSize: 12, height: 1.5, color: pal.inkFaint),
      ),
    );
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: Text(t, style: TextStyle(fontSize: 15, color: pal.ink)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(S.setSidebarOpen),
          value: prefs.sidebarOpen,
          onChanged: (v) => unawaited(ctl.setSidebarOpen(v)),
        ),
        hint(S.setSidebarOpenHint),
        label(S.setAiDock),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final side in AiDockSide.values)
                SelectPill(
                  label: S.aiDockNames[side.index],
                  selected: prefs.aiDock == side,
                  onTap: () => unawaited(ctl.setAiDock(side)),
                ),
            ],
          ),
        ),
        hint(S.setAiDockHint),
        label(S.setSidebarItems),
        hint(S.setSidebarItemsHint),
        for (final g in SidebarGroup.values) _GroupItems(group: g),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// 一组侧栏项目：勾选显示哪些，按住把手拖动排先后
class _GroupItems extends ConsumerWidget {
  const _GroupItems({required this.group});

  final SidebarGroup group;

  static String nameOf(SidebarGroup g) => switch (g) {
    SidebarGroup.pages => S.sideGroupPages,
    SidebarGroup.states => S.sideStates,
    SidebarGroup.tags => S.sideTags,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(tabletPrefsProvider);
    final ctl = ref.read(tabletPrefsProvider.notifier);
    final pal = context.palette;
    final items = prefs.inGroup(group);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.hairline, width: hairlineWidth * 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
              child: Text(
                nameOf(group),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: AppWeights.semibold,
                  color: pal.inkFaint,
                ),
              ),
            ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => unawaited(ctl.move(group, from, to)),
              children: [
                for (final (k, i) in items.indexed)
                  Material(
                    key: ValueKey(i),
                    color: Colors.transparent,
                    child: CheckboxListTile(
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: !prefs.hidden.contains(i),
                      onChanged: (_) => unawaited(ctl.toggle(i)),
                      title: Text(sidebarItemLabel(i)),
                      secondary: ReorderableDragStartListener(
                        index: k,
                        child: Icon(
                          Icons.drag_handle_rounded,
                          color: pal.inkFaint,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
