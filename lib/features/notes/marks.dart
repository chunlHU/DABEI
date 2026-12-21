import 'dart:convert';
import 'dart:math';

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

/// 设置里存的"上一次划线"（样式:颜色）；认不出时用红色直线
(MarkStyle, MarkColor) lastMarkOf(String? v) {
  final parts = (v ?? '').split(':');
  final style = MarkStyle.values
      .where((s) => s.name == parts.first)
      .firstOrNull;
  if (style == null || parts.length != 2) {
    return (MarkStyle.line, MarkColor.red);
  }
  final color = MarkColor.of(parts[1]);
  final choices = MarkColor.choicesFor(style);
  return (style, choices.contains(color) ? color : choices.first);
}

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

  /// 这本书的划线、波浪线、高亮（PDF 还有涂鸦）；书签另外取（[watchBookmarks]）
  Stream<List<TextMark>> watchBook(String bookId) =>
      (db.select(db.marks)..where(
            (m) =>
                m.bookId.equals(bookId) &
                m.deletedAt.isNull() &
                m.style.equals(bookmarkStyle).not(),
          ))
          .watch();

  /// 这本书现在的划线（在事务里读，拿到刚写进去的）
  Future<List<TextMark>> listBook(String bookId) =>
      (db.select(db.marks)..where(
            (m) =>
                m.bookId.equals(bookId) &
                m.deletedAt.isNull() &
                m.style.equals(bookmarkStyle).not(),
          ))
          .get();

  /// 这本书的书签（按加的先后）
  Stream<List<TextMark>> watchBookmarks(String bookId) =>
      (db.select(db.marks)
            ..where(
              (m) =>
                  m.bookId.equals(bookId) &
                  m.deletedAt.isNull() &
                  m.style.equals(bookmarkStyle),
            )
            ..orderBy([
              (m) => OrderingTerm(expression: m.createdAt),
              (m) => OrderingTerm(expression: m.rowId),
            ]))
          .watch();

  /// 加一个书签：[anchor] 是这一页第一个字的位置（带这一页开头的一句、章节名），
  /// 颜色从 [bookmarkColors] 里随机挑一个，和上一个书签不同
  Future<String> addBookmark(
    String bookId,
    NoteAnchor anchor, {
    String? avoidColor,
    Random? random,
  }) async {
    final names = [
      for (final k in bookmarkColors.keys)
        if (k != avoidColor) k,
    ];
    final color = names[(random ?? Random()).nextInt(names.length)];
    final now = _now();
    final id = const Uuid().v4();
    await db
        .into(db.marks)
        .insert(
          MarksCompanion.insert(
            id: id,
            bookId: bookId,
            locator: jsonEncode(anchor.toJson()),
            style: bookmarkStyle,
            color: color,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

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

/// 书签存在划线表里，样式是 `bookmark`（不用改表结构；跟着备份、同步走；
/// 旧版 App 同步时不认识这种样式，会跳过这条，不影响别的）
const bookmarkStyle = 'bookmark';

/// 书签的颜色（加书签时随机挑一个）：几种沉稳的颜色，浅色、深色纸上都看得清
const bookmarkColors = <String, Color>{
  'cinnabar': Color(0xFFC2483A),
  'amber': Color(0xFFD08A2E),
  'jade': Color(0xFF3E8A6E),
  'indigo': Color(0xFF3F5A9A),
  'plum': Color(0xFF8A4A7E),
  'ochre': Color(0xFF9A6B3A),
};

Color bookmarkColorOf(TextMark m) =>
    bookmarkColors[m.color] ?? bookmarkColors.values.first;

final markRepositoryProvider = Provider<MarkRepository>(
  (ref) => MarkRepository(ref.watch(appDatabaseProvider)),
);

/// 一本书的划线（实时更新，阅读页画出来）
final bookMarksProvider = StreamProvider.family<List<TextMark>, String>(
  (ref, bookId) => ref.watch(markRepositoryProvider).watchBook(bookId),
);

/// 一本书的书签（实时更新：目录里列出来，有书签的页右上角画一条书签）
final bookBookmarksProvider = StreamProvider.family<List<TextMark>, String>(
  (ref, bookId) => ref.watch(markRepositoryProvider).watchBookmarks(bookId),
);
