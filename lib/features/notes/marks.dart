import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../data/database.dart';
import '../../data/providers.dart';
import 'note_labels.dart';
import 'note_repository.dart';

/// 划线的样式
enum MarkStyle { line, wave, highlight }

/// 划线、高亮的颜色（存名字）。直线和波浪线给红、蓝、绿，高亮给黄、浅绿、粉
enum MarkColor {
  red(Color(0xFFD9534F)),
  blue(Color(0xFF3D7FC6)),
  green(Color(0xFF2E9C8F)),
  yellow(Color(0xFFF2CF4A)),
  mint(Color(0xFF8FD18B)),
  pink(Color(0xFFF2A0B6));

  const MarkColor(this.color);

  final Color color;

  static MarkColor of(String name) =>
      MarkColor.values.where((c) => c.name == name).firstOrNull ?? red;

  /// 选文字菜单里每种标记可选的颜色
  static const lineColors = [red, blue, green];
  static const highlightColors = [yellow, mint, pink];

  static List<MarkColor> choicesFor(MarkStyle s) =>
      s == MarkStyle.highlight ? highlightColors : lineColors;
}

/// 划线自动进笔记时的类别和颜色
const markNoteTag = '划线';

/// 阅读页"摘录"存成的笔记的类别
const excerptNoteTag = '摘录';
const markNoteColor = NoteColor.slate;

extension TextMarkX on TextMark {
  NoteAnchor? get anchor => NoteAnchor.parse(locator);
  MarkStyle get markStyle =>
      MarkStyle.values.where((s) => s.name == style).firstOrNull ??
      MarkStyle.line;
  MarkColor get markColor => MarkColor.of(color);
}

/// 划线、波浪线、高亮的存取（软删除，跟着账号同步）。每一条的起止在同一段里。
class MarkRepository {
  MarkRepository(this.db);

  final AppDatabase db;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  Stream<List<TextMark>> watchBook(String bookId) => (db.select(
    db.marks,
  )..where((m) => m.bookId.equals(bookId) & m.deletedAt.isNull())).watch();

  /// 这本书现在的划线（在事务里读，拿到刚写进去的）
  Future<List<TextMark>> listBook(String bookId) => (db.select(
    db.marks,
  )..where((m) => m.bookId.equals(bookId) & m.deletedAt.isNull())).get();

  /// 加几条（每一截一条），返回 id。[noteId]：这次划线对应的"划线"笔记
  Future<List<String>> add(
    String bookId,
    List<NoteAnchor> anchors,
    MarkStyle style,
    MarkColor color, {
    String? noteId,
    int? createdAt,
  }) async {
    final now = _now();
    final ids = <String>[];
    await db.batch((b) {
      for (final a in anchors) {
        final id = const Uuid().v4();
        ids.add(id);
        b.insert(
          db.marks,
          MarksCompanion.insert(
            id: id,
            bookId: bookId,
            locator: jsonEncode(a.toJson()),
            style: style.name,
            color: color.name,
            createdAt: createdAt ?? now,
            updatedAt: now,
            noteId: Value(noteId),
          ),
        );
      }
    });
    return ids;
  }

  /// 把几条划线对应到一条"划线"笔记（以前划的线补上笔记时用）
  Future<void> attach(Iterable<String> ids, String noteId) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    await (db.update(db.marks)..where((m) => m.id.isIn(list))).write(
      MarksCompanion(noteId: Value(noteId), updatedAt: Value(_now())),
    );
  }

  /// 这本书里已经没有划线了的"划线"笔记（划线清除了、被新的划线盖掉了）：自己没写想法的删掉。
  /// 返回删掉的笔记
  Future<List<String>> dropEmptyMarkNotes(
    String bookId,
    NoteRepository notes,
  ) async {
    final rows =
        await (db.select(db.notes)..where(
              (n) =>
                  n.bookId.equals(bookId) &
                  n.deletedAt.isNull() &
                  n.tags.like('%"$markNoteTag"%'),
            ))
            .get();
    if (rows.isEmpty) return const [];
    final alive = {
      for (final m
          in await (db.select(db.marks)..where(
                (m) =>
                    m.bookId.equals(bookId) &
                    m.deletedAt.isNull() &
                    m.noteId.isNotNull(),
              ))
              .get())
        m.noteId!,
    };
    final gone = [
      for (final n in rows)
        if (!alive.contains(n.id) &&
            !n.hasText &&
            n.tagList.contains(markNoteTag))
          n.id,
    ];
    for (final id in gone) {
      await notes.delete(id);
    }
    return gone;
  }

  /// 删除（软删除）
  Future<void> delete(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final now = _now();
    await (db.update(db.marks)..where((m) => m.id.isIn(list))).write(
      MarksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }
}

/// 和选中的文字重叠的划线（同一段、字的范围有重叠）：[pieces] 是（章节序号 spine、段落位置、起、止、这段现在的字数）
List<TextMark> marksOverlapping(
  List<TextMark> marks,
  List<({int? spine, int offset, int start, int end, int len})> pieces,
) => [
  for (final m in marks)
    if (m.anchor case final a?)
      if (pieces.any((p) {
        if (p.spine != a.spine || p.offset != a.start.offset) return false;
        final (s, e) = markRange(a, p.len);
        return s < p.end && e > p.start;
      }))
        m,
];

/// 一条划线在这段（现在 [len] 个字）里的范围
(int, int) markRange(NoteAnchor a, int len) => (
  scaledChar(a.start.char, a.start.len, len),
  scaledChar(a.end.char, a.end.len, len),
);

/// 段落字数变了（换了编码、净化掉了几个字）时按比例换算
int scaledChar(int char, int len, int now) =>
    len > 0 && len != now ? (char * now / len).round().clamp(0, now) : char;

/// [r] 去掉 [cuts] 之后剩下的几截（换颜色、清除时，选中范围以外的划线留着）
List<(int, int)> subtractRanges((int, int) r, Iterable<(int, int)> cuts) {
  var out = [r];
  for (final (cs, ce) in cuts) {
    out = [
      for (final (a, b) in out) ...[
        if (a < cs) (a, b < cs ? b : cs),
        if (b > ce) (a > ce ? a : ce, b),
      ],
    ].where((x) => x.$2 > x.$1).toList();
  }
  return out;
}

final markRepositoryProvider = Provider<MarkRepository>(
  (ref) => MarkRepository(ref.watch(appDatabaseProvider)),
);

/// 一本书的划线（实时更新，阅读页画出来）
final bookMarksProvider = StreamProvider.family<List<TextMark>, String>(
  (ref, bookId) => ref.watch(markRepositoryProvider).watchBook(bookId),
);
