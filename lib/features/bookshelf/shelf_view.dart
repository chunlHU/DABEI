import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'shelf_grouping.dart';

/// 书架的两种视图：网格（封面）、列表。右上角一个按钮切换。
/// 书脊样式只用在"本次在读"和阅读统计里的"读完的书"。
enum ShelfView { grid, list }

/// 书架视图，保存在本地设置里，重启后保持。
class ShelfViewController extends Notifier<ShelfView> {
  static const key = 'shelf.view';

  @override
  ShelfView build() {
    unawaited(_load());
    return ShelfView.grid;
  }

  Future<void> _load() async {
    final v = await ref.read(bookRepositoryProvider).getSetting(key);
    for (final s in ShelfView.values) {
      if (v == '"${s.name}"') state = s;
    }
  }

  Future<void> set(ShelfView v) async {
    if (v == state) return;
    state = v;
    await ref.read(bookRepositoryProvider).setSetting(key, '"${v.name}"');
  }

  /// 网格 ⇄ 列表
  Future<void> cycle() =>
      set(ShelfView.values[(state.index + 1) % ShelfView.values.length]);
}

final shelfViewProvider = NotifierProvider<ShelfViewController, ShelfView>(
  ShelfViewController.new,
);

/// 每种视图各自的筛选（分类方式、只看哪一类、怎么排），默认不分类、按加入时间从新到旧。
class ShelfFilters extends Notifier<Map<ShelfView, ShelfFilter>> {
  static const key = 'shelf.filters';

  /// 存在哪个设置项里（"我的文献"的筛选另存一份）
  String get storageKey => key;

  static const defaults = {
    ShelfView.grid: ShelfFilter(ShelfGroupBy.none),
    ShelfView.list: ShelfFilter(ShelfGroupBy.none),
  };

  @override
  Map<ShelfView, ShelfFilter> build() {
    unawaited(_load());
    return defaults;
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(storageKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      state = {
        for (final v in ShelfView.values)
          v: switch (m[v.name]) {
            {'by': final String by, 'only': final String? only} && final f =>
              _read(f, by, only, defaults[v]!),
            _ => defaults[v]!,
          },
      };
    } on Object {
      // 读不懂就用默认的
    }
  }

  /// 0.9.7 以前没有排序：没存排序时用这种分类方式默认的排法
  static ShelfFilter _read(
    Map<dynamic, dynamic> f,
    String by,
    String? only,
    ShelfFilter fallback,
  ) {
    final group = ShelfGroupBy.values.firstWhere(
      (g) => g.name == by,
      orElse: () => fallback.by,
    );
    final def = ShelfFilter.defaultFor(group, only: only);
    return ShelfFilter(
      group,
      only: only,
      sort:
          ShelfSort.values.where((x) => x.name == f['sort']).firstOrNull ??
          def.sort,
      desc: f['desc'] is bool ? f['desc'] as bool : def.desc,
    );
  }

  /// 书单改名 / 删除后，"只看"这个书单的筛选跟着改（[to] 为 null 时改回"全部"）。
  /// 不然筛选还停在旧名字上，书架上什么都不显示。
  Future<void> booklistRenamed(String from, String? to) =>
      _onlyRenamed(ShelfGroupBy.booklist, from, to);

  /// 标签改名 / 删除后（平板侧栏里长按标签），"只看"这个标签的筛选跟着改
  Future<void> tagRenamed(String from, String? to) =>
      _onlyRenamed(ShelfGroupBy.tag, from, to);

  Future<void> _onlyRenamed(ShelfGroupBy by, String from, String? to) async {
    for (final e in state.entries) {
      if (e.value.by == by && e.value.only == from) {
        await set(
          e.key,
          to == null
              ? e.value.copyWith(clearOnly: true)
              : e.value.copyWith(only: to),
        );
      }
    }
  }

  Future<void> set(ShelfView view, ShelfFilter f) async {
    state = {...state, view: f};
    await ref
        .read(bookRepositoryProvider)
        .setSetting(
          storageKey,
          jsonEncode({
            for (final e in state.entries)
              e.key.name: {
                'by': e.value.by.name,
                'only': e.value.only,
                'sort': e.value.sort.name,
                'desc': e.value.desc,
              },
          }),
        );
  }
}

final shelfFiltersProvider =
    NotifierProvider<ShelfFilters, Map<ShelfView, ShelfFilter>>(
      ShelfFilters.new,
    );

/// 平板"我的文献"自己的筛选：和"我的书架"各管各的，一边换了分类方式另一边不跟着变
class PaperFilters extends ShelfFilters {
  @override
  String get storageKey => 'shelf.filters.paper';
}

final paperFiltersProvider =
    NotifierProvider<ShelfFilters, Map<ShelfView, ShelfFilter>>(
      PaperFilters.new,
    );
