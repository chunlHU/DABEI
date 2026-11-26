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

/// 每种视图各自的筛选（分类方式、只看哪一类），默认不分类。
class ShelfFilters extends Notifier<Map<ShelfView, ShelfFilter>> {
  static const key = 'shelf.filters';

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
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      state = {
        for (final v in ShelfView.values)
          v: switch (m[v.name]) {
            {'by': final String by, 'only': final String? only} => ShelfFilter(
              ShelfGroupBy.values.firstWhere(
                (g) => g.name == by,
                orElse: () => defaults[v]!.by,
              ),
              only: only,
            ),
            _ => defaults[v]!,
          },
      };
    } on Object {
      // 读不懂就用默认的
    }
  }

  /// 书单改名 / 删除后，"只看"这个书单的筛选跟着改（[to] 为 null 时改回"全部"）。
  /// 不然筛选还停在旧名字上，书架上什么都不显示。
  Future<void> booklistRenamed(String from, String? to) async {
    for (final e in state.entries) {
      if (e.value.by == ShelfGroupBy.booklist && e.value.only == from) {
        await set(e.key, ShelfFilter(ShelfGroupBy.booklist, only: to));
      }
    }
  }

  Future<void> set(ShelfView view, ShelfFilter f) async {
    state = {...state, view: f};
    await ref
        .read(bookRepositoryProvider)
        .setSetting(
          key,
          jsonEncode({
            for (final e in state.entries)
              e.key.name: {'by': e.value.by.name, 'only': e.value.only},
          }),
        );
  }
}

final shelfFiltersProvider =
    NotifierProvider<ShelfFilters, Map<ShelfView, ShelfFilter>>(
      ShelfFilters.new,
    );
