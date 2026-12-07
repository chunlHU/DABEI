import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'notes_grouping.dart';

/// 全部笔记的两种视图：网格（每排三张小方卡）、列表。
enum NotesView { grid, list }

/// 全部笔记的视图和筛选，保存在本地设置里（不同步）。
class NotesViewState {
  const NotesViewState({
    this.view = NotesView.list,
    this.filter = NoteFilter.defaults,
  });

  final NotesView view;
  final NoteFilter filter;

  NotesViewState copyWith({NotesView? view, NoteFilter? filter}) =>
      NotesViewState(view: view ?? this.view, filter: filter ?? this.filter);
}

class NotesViewController extends Notifier<NotesViewState> {
  static const key = 'notes.view';

  @override
  NotesViewState build() {
    unawaited(_load());
    return const NotesViewState();
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      state = NotesViewState(
        view: NotesView.values.firstWhere(
          (v) => v.name == m['view'],
          orElse: () => NotesView.list,
        ),
        filter: NoteFilter(
          NoteGroupBy.values.firstWhere(
            (g) => g.name == m['by'],
            orElse: () => NoteGroupBy.book,
          ),
          only: m['only'] as String?,
          linked: m['linked'] == true,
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
          'by': state.filter.by.name,
          'only': state.filter.only,
          'linked': state.filter.linked,
        }),
      );

  Future<void> toggleView() {
    state = state.copyWith(
      view: state.view == NotesView.grid ? NotesView.list : NotesView.grid,
    );
    return _save();
  }

  Future<void> setFilter(NoteFilter f) {
    state = state.copyWith(filter: f);
    return _save();
  }

  /// 类别改名 / 删除后（平板侧栏里长按），"只看"这一类的筛选跟着改（删除时改回全部）
  Future<void> tagRenamed(String from, String? to) async {
    final f = state.filter;
    if (f.by != NoteGroupBy.tag || f.only != from) return;
    await setFilter(NoteFilter(f.by, only: to, linked: f.linked));
  }
}

final notesViewProvider = NotifierProvider<NotesViewController, NotesViewState>(
  NotesViewController.new,
);
