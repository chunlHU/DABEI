import '../../app/strings.dart';
import 'marks.dart' show excerptNoteTag, markNoteTag;
import 'note_labels.dart';
import 'note_repository.dart';

/// 全部笔记怎么分组：默认按书，也可以按类别标签、颜色，或者不分组（最近的在前）。
enum NoteGroupBy { book, tag, color, none }

/// 分组方式 + 只看哪一组（[only] 是组的 key）
class NoteFilter {
  const NoteFilter(this.by, {this.only, this.linked = false});

  final NoteGroupBy by;
  final String? only;

  /// 只看有关联的笔记（双链）
  final bool linked;

  static const defaults = NoteFilter(NoteGroupBy.book);

  @override
  bool operator ==(Object other) =>
      other is NoteFilter &&
      other.by == by &&
      other.only == only &&
      other.linked == linked;

  @override
  int get hashCode => Object.hash(by, only, linked);
}

/// 一组笔记
class NoteSection {
  const NoteSection({
    required this.key,
    required this.label,
    required this.items,
    this.sub,
    this.gone = false,
  });

  /// 书的 id / 标签名 / 颜色名；不分组时为空串
  final String key;
  final String label;

  /// 组名后面的小字（按书分组时是作者）
  final String? sub;
  final List<NoteWithBook> items;

  /// 按书分组时：这本书已经从书架删除（笔记还在，书名照样显示，笔记页把它们收在最下面）
  final bool gone;
}

/// 没有类别 / 颜色的那一组
const _noneKey = '';

/// 分组。[items] 是按最近修改排好的（watchSearch 的顺序）：
/// - 按书：最近有改动的书在前；书里的笔记按在书里的先后顺序；
/// - 按类别：预设类别在前，然后自定义的（按名字），没类别的最后；一条笔记有几个类别就出现在几组里；
/// - 按颜色：按颜色表的顺序，没颜色的最后；
/// - 不分组：一组，最近的在前。
List<NoteSection> groupNotes(List<NoteWithBook> items, NoteGroupBy by) {
  switch (by) {
    case NoteGroupBy.none:
      return [
        if (items.isNotEmpty) NoteSection(key: '', label: '', items: items),
      ];
    case NoteGroupBy.book:
      final groups = <String, List<NoteWithBook>>{};
      for (final i in items) {
        (groups[i.note.bookId] ??= []).add(i);
      }
      final sections = [
        for (final MapEntry(key: id, value: list) in groups.entries)
          () {
            final b = list.first.book;
            final author = b?.author?.trim() ?? '';
            return NoteSection(
              key: id,
              label: b?.title ?? S.notesBookMissing,
              sub: author.isEmpty ? null : author,
              items: _inBookOrder(list),
              gone: b == null || b.deletedAt != null,
            );
          }(),
      ];
      // 删掉的书排在最后（各自的先后不变）
      return [
        for (final s in sections)
          if (!s.gone) s,
        for (final s in sections)
          if (s.gone) s,
      ];
    case NoteGroupBy.tag:
      // 按主类别（第一个类别）分组，一条笔记只出现一次（像书的主标签）
      final groups = <String, List<NoteWithBook>>{};
      for (final i in items) {
        final primary = i.note.tagList.firstOrNull;
        (groups[primary ?? _noneKey] ??= []).add(i);
      }
      final keys = groups.keys.toList()
        ..sort((a, b) {
          if (a == _noneKey) return 1;
          if (b == _noneKey) return -1;
          final pa = presetNoteTags.indexOf(a), pb = presetNoteTags.indexOf(b);
          if (pa >= 0 && pb >= 0) return pa.compareTo(pb);
          if (pa >= 0) return -1;
          if (pb >= 0) return 1;
          return a.compareTo(b);
        });
      return [
        for (final k in keys)
          NoteSection(
            key: k,
            label: k == _noneKey ? S.notesNoTag : k,
            items: groups[k]!,
          ),
      ];
    case NoteGroupBy.color:
      final groups = <String, List<NoteWithBook>>{};
      for (final i in items) {
        final c = NoteColor.of(i.note.color);
        (groups[c?.name ?? _noneKey] ??= []).add(i);
      }
      return [
        for (final c in NoteColor.values)
          if (groups[c.name] case final list?)
            NoteSection(key: c.name, label: c.label, items: list),
        if (groups[_noneKey] case final list?)
          NoteSection(key: _noneKey, label: S.notesNoColor, items: list),
      ];
  }
}

List<NoteWithBook> _inBookOrder(List<NoteWithBook> list) {
  final keyed =
      [
        for (final (i, n) in list.indexed)
          (n, n.note.anchor?.sortKey ?? (0, 0, 0), i),
      ]..sort((a, b) {
        final (x, y) = (a.$2, b.$2);
        if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
        if (x.$2 != y.$2) return x.$2.compareTo(y.$2);
        if (x.$3 != y.$3) return x.$3.compareTo(y.$3);
        return a.$3.compareTo(b.$3);
      });
  return [for (final (n, _, _) in keyed) n];
}

/// 一本书的笔记各有几条（笔记页按书分组时书卡上显示）：
/// 写了想法的（文字或语音）、只是划线的、只是摘录的。写了想法的划线、摘录算想法。
({int thoughts, int marks, int excerpts}) noteKindsOf(
  List<NoteWithBook> items,
) {
  var thoughts = 0, marks = 0, excerpts = 0;
  for (final i in items) {
    final n = i.note;
    if (n.hasText || n.hasAudio || n.audioElsewhere) {
      thoughts++;
    } else if (n.tagList.contains(markNoteTag)) {
      marks++;
    } else if (n.tagList.contains(excerptNoteTag)) {
      excerpts++;
    }
  }
  return (thoughts: thoughts, marks: marks, excerpts: excerpts);
}
