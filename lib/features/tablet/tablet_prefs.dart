import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// 平板侧栏里的一项
enum SidebarItem {
  library(SidebarGroup.pages),
  shelf(SidebarGroup.pages),

  /// 我的文献：书架上资源类型是文献的（"我的书架"只列书籍）
  papers(SidebarGroup.pages),
  notes(SidebarGroup.pages),
  all(SidebarGroup.states),
  reading(SidebarGroup.states),
  unread(SidebarGroup.states),
  done(SidebarGroup.states),
  bookTags(SidebarGroup.tags),
  noteTags(SidebarGroup.tags);

  const SidebarItem(this.group);

  final SidebarGroup group;
}

/// 侧栏的三组：页面、书籍状态、标签。组的先后固定，组里的先后和显示哪几项可以在设置里改
enum SidebarGroup { pages, states, tags }

/// 平板上 AI 对话框放在哪：两栏中间（侧栏和页面之间）或最右边
enum AiDockSide { middle, right }

/// 平板布局的设置，只在这台设备上（存在本地设置里，不同步：手机和平板各用各的）
class TabletPrefs {
  const TabletPrefs({
    this.sidebarOpen = true,
    this.order = SidebarItem.values,
    this.hidden = const {},
    this.aiDock = AiDockSide.middle,
  });

  /// 侧栏展开（false 时收成一窄条，只剩图标）
  final bool sidebarOpen;

  /// 全部项目的先后（含隐藏的）
  final List<SidebarItem> order;

  /// 不显示的项目
  final Set<SidebarItem> hidden;
  final AiDockSide aiDock;

  /// 这一组里显示的项目，按设置的先后
  List<SidebarItem> shown(SidebarGroup g) => [
    for (final i in order)
      if (i.group == g && !hidden.contains(i)) i,
  ];

  /// 这一组的全部项目（含隐藏的），按设置的先后（设置页列出来勾选、拖动用）
  List<SidebarItem> inGroup(SidebarGroup g) => [
    for (final i in order)
      if (i.group == g) i,
  ];

  TabletPrefs copyWith({
    bool? sidebarOpen,
    List<SidebarItem>? order,
    Set<SidebarItem>? hidden,
    AiDockSide? aiDock,
  }) => TabletPrefs(
    sidebarOpen: sidebarOpen ?? this.sidebarOpen,
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    aiDock: aiDock ?? this.aiDock,
  );

  /// 把 [g] 组里第 [from] 项挪到第 [to] 项的位置（[to] 按挪走之后的位置算）
  TabletPrefs move(SidebarGroup g, int from, int to) {
    final list = inGroup(g);
    if (from < 0 || from >= list.length) return this;
    final item = list.removeAt(from);
    list.insert(to.clamp(0, list.length), item);
    // 别的组不动，这一组按新顺序放回原来那些位置
    var k = 0;
    return copyWith(
      order: [for (final i in order) i.group == g ? list[k++] : i],
    );
  }

  TabletPrefs toggle(SidebarItem item) => copyWith(
    hidden: hidden.contains(item)
        ? ({...hidden}..remove(item))
        : {...hidden, item},
  );

  Map<String, Object?> toJson() => {
    'sidebarOpen': sidebarOpen,
    'order': [for (final i in order) i.name],
    'hidden': [for (final i in hidden) i.name],
    'aiDock': aiDock.name,
  };

  /// 读不懂的字段用默认值；存的顺序里没有的项目（以后的版本新加的）插在默认顺序里它前面那一项的后面
  /// （"我的文献"跟在"我的书架"后面），前面没有时放在这一组最前
  factory TabletPrefs.fromJson(Map<String, Object?> j) {
    SidebarItem? item(Object? name) =>
        SidebarItem.values.where((i) => i.name == name).firstOrNull;
    final saved = <SidebarItem>[
      if (j['order'] case final List<Object?> list)
        for (final n in list) ?item(n),
    ];
    final known = saved.toSet().toList();
    final order = <SidebarItem>[
      for (final g in SidebarGroup.values) ..._withMissing(known, g),
    ];
    return TabletPrefs(
      sidebarOpen: j['sidebarOpen'] is bool ? j['sidebarOpen']! as bool : true,
      order: order,
      hidden: {
        if (j['hidden'] case final List<Object?> list)
          for (final n in list) ?item(n),
      },
      aiDock:
          AiDockSide.values.where((s) => s.name == j['aiDock']).firstOrNull ??
          AiDockSide.middle,
    );
  }
}

/// [known] 里 [g] 组的项目，按存的顺序；没存的项目插在默认顺序里它前一项的后面
List<SidebarItem> _withMissing(List<SidebarItem> known, SidebarGroup g) {
  final list = [
    for (final i in known)
      if (i.group == g) i,
  ];
  final all = [
    for (final i in SidebarItem.values)
      if (i.group == g) i,
  ];
  for (final (k, i) in all.indexed) {
    if (list.contains(i)) continue;
    final before = all
        .take(k)
        .toList()
        .reversed
        .where(list.contains)
        .firstOrNull;
    list.insert(before == null ? 0 : list.indexOf(before) + 1, i);
  }
  return list;
}

class TabletPrefsController extends Notifier<TabletPrefs> {
  static const key = 'tablet.layout';

  @override
  TabletPrefs build() {
    unawaited(_load());
    return const TabletPrefs();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null || !ref.mounted) return;
    try {
      state = TabletPrefs.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> set(TabletPrefs p) async {
    state = p;
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(p.toJson()));
  }

  Future<void> setSidebarOpen(bool open) =>
      set(state.copyWith(sidebarOpen: open));

  Future<void> toggle(SidebarItem item) => set(state.toggle(item));

  Future<void> move(SidebarGroup g, int from, int to) =>
      set(state.move(g, from, to));

  Future<void> setAiDock(AiDockSide side) => set(state.copyWith(aiDock: side));
}

final tabletPrefsProvider =
    NotifierProvider<TabletPrefsController, TabletPrefs>(
      TabletPrefsController.new,
    );
