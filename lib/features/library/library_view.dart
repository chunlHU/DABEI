import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'library_catalog.dart';

/// 书库的两种视图：封面网格、列表（小封面 + 简介）
enum LibraryView { grid, list }

/// 只看能读的 / 即将上架的
enum LibraryStatus { all, available, soon }

/// 书库的筛选：语言、上架状态、分类（书目里的标签）
class LibraryFilter {
  const LibraryFilter({this.lang, this.status = LibraryStatus.all, this.tag});

  static const none = LibraryFilter();

  /// zh / en；null 是全部
  final String? lang;
  final LibraryStatus status;
  final String? tag;

  bool get isNone => lang == null && status == LibraryStatus.all && tag == null;

  bool matches(LibraryBook b) =>
      (lang == null || b.lang == lang) &&
      switch (status) {
        LibraryStatus.all => true,
        LibraryStatus.available => b.available,
        LibraryStatus.soon => !b.available,
      } &&
      (tag == null || b.tags.contains(tag));

  @override
  bool operator ==(Object other) =>
      other is LibraryFilter &&
      other.lang == lang &&
      other.status == status &&
      other.tag == tag;

  @override
  int get hashCode => Object.hash(lang, status, tag);
}

/// 按书名、作者、分类、简介搜（英文不分大小写）；空的搜索词不筛
bool librarySearchMatches(LibraryBook b, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return [
    b.title,
    b.author,
    ?b.era,
    ...b.tags,
    b.intro,
  ].any((t) => t.toLowerCase().contains(q));
}

class LibraryViewState {
  const LibraryViewState({
    this.view = LibraryView.grid,
    this.filter = LibraryFilter.none,
  });

  final LibraryView view;
  final LibraryFilter filter;
}

/// 书库的视图和筛选，保存在本地设置里（不同步）
class LibraryViewController extends Notifier<LibraryViewState> {
  static const key = 'library.view';

  @override
  LibraryViewState build() {
    unawaited(_load());
    return const LibraryViewState();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      if (!ref.mounted) return;
      state = LibraryViewState(
        view: LibraryView.values.firstWhere(
          (v) => v.name == m['view'],
          orElse: () => LibraryView.grid,
        ),
        filter: LibraryFilter(
          lang: m['lang'] as String?,
          status: LibraryStatus.values.firstWhere(
            (s) => s.name == m['status'],
            orElse: () => LibraryStatus.all,
          ),
          tag: m['tag'] as String?,
        ),
      );
    } on Object {
      // 读不懂就用默认的
    }
  }

  Future<void> _save() => ref
      .read(bookRepositoryProvider)
      .setSetting(
        key,
        jsonEncode({
          'view': state.view.name,
          'lang': state.filter.lang,
          'status': state.filter.status.name,
          'tag': state.filter.tag,
        }),
      );

  Future<void> toggleView() {
    state = LibraryViewState(
      view: state.view == LibraryView.grid
          ? LibraryView.list
          : LibraryView.grid,
      filter: state.filter,
    );
    return _save();
  }

  Future<void> setFilter(LibraryFilter f) {
    state = LibraryViewState(view: state.view, filter: f);
    return _save();
  }
}

final libraryViewProvider =
    NotifierProvider<LibraryViewController, LibraryViewState>(
      LibraryViewController.new,
    );
