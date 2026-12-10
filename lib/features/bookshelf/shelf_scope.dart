import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/resource_kind.dart';
import 'shelf_grouping.dart';
import 'shelf_view.dart';

/// 平板上书架页只看哪一类：侧栏"我的书架"只看书籍，"我的文献"只看文献；
/// 从侧栏的书籍状态、标签过来时是 null（书籍、文献都列出来，和侧栏上的数量一致）。
/// 手机上没有侧栏，书架页不看它。只在这次打开 App 里记着，一打开是"我的书架"。
final shelfKindScopeProvider = NotifierProvider<ShelfKindScope, ResourceKind?>(
  ShelfKindScope.new,
);

class ShelfKindScope extends Notifier<ResourceKind?> {
  @override
  ResourceKind? build() => ResourceKind.book;

  void set(ResourceKind? kind) => state = kind;
}

/// 书架页用哪一份筛选：只看文献时用"我的文献"自己的，其余（我的书架、书籍状态、标签）用书架的
NotifierProvider<ShelfFilters, Map<ShelfView, ShelfFilter>> filtersFor(
  ResourceKind? scope,
) => scope == ResourceKind.paper ? paperFiltersProvider : shelfFiltersProvider;
