import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/database.dart';
import '../../data/hidden_books.dart';
import '../../data/providers.dart';
import 'note_repository.dart';

/// 一条笔记的关联：[outgoing] 是它 @ 了的笔记（"链接到"），[incoming] 是 @ 了它的笔记（"被引用"）。
/// 两边互相 @ 的只算在"链接到"里。已删除的笔记不算。
typedef NoteRelations = ({
  List<NoteWithBook> outgoing,
  List<NoteWithBook> incoming,
});

/// 笔记之间的关联（双链）。
///
/// - 一条有方向的记录（在 A 里 @ 了 B），显示时两边都显示，所以是"双向"
/// - 同一个方向只存一条；自己不能关联自己
/// - 软删除；取消关联时两个方向一起取消；删笔记时它的关联一起删（[NoteRepository.delete]）
class NoteLinkRepository {
  NoteLinkRepository(this.db);

  final AppDatabase db;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  /// 在 [from] 里 @ 这几条笔记（已经关联的不重复；以前取消过的恢复）
  Future<void> link(String from, Iterable<String> tos) => db.transaction(
    () async {
      final now = _now();
      for (final to in tos.toSet()) {
        if (to == from) continue;
        final existing =
            await (db.select(db.noteLinks)
                  ..where((l) => l.fromNote.equals(from) & l.toNote.equals(to))
                  ..limit(1))
                .getSingleOrNull();
        if (existing == null) {
          await db
              .into(db.noteLinks)
              .insert(
                NoteLinksCompanion.insert(
                  id: const Uuid().v4(),
                  fromNote: from,
                  toNote: to,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        } else if (existing.deletedAt != null) {
          await (db.update(
            db.noteLinks,
          )..where((l) => l.id.equals(existing.id))).write(
            NoteLinksCompanion(
              deletedAt: const Value(null),
              updatedAt: Value(now),
            ),
          );
        }
      }
    },
  );

  /// 取消 [a] 和 [b] 之间的关联（两个方向都取消）
  Future<void> unlink(String a, String b) {
    final now = _now();
    return (db.update(db.noteLinks)..where(
          (l) =>
              l.deletedAt.isNull() &
              ((l.fromNote.equals(a) & l.toNote.equals(b)) |
                  (l.fromNote.equals(b) & l.toNote.equals(a))),
        ))
        .write(
          NoteLinksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
  }

  /// 全部有效的关联（两头的笔记都还在）
  Future<List<NoteLink>> activeLinks() => _activeQuery().get();

  /// 有关联的笔记的编号（"只看有关联的"筛选用，实时更新）
  Stream<Set<String>> watchLinkedIds() => _activeQuery().watch().map(
    (links) => {
      for (final l in links) ...[l.fromNote, l.toNote],
    },
  );

  SimpleSelectStatement<$NoteLinksTable, NoteLink> _activeQuery() =>
      db.select(db.noteLinks)..where(
        (l) =>
            l.deletedAt.isNull() &
            existsQuery(
              db.select(db.notes)..where(
                (n) => n.id.equalsExp(l.fromNote) & n.deletedAt.isNull(),
              ),
            ) &
            existsQuery(
              db.select(db.notes)
                ..where((n) => n.id.equalsExp(l.toNote) & n.deletedAt.isNull()),
            ),
      );

  /// 一条笔记的关联（实时更新）。
  ///
  /// 隐藏书单里的书的笔记只在同样隐藏的笔记旁边列出：从平时看得到的笔记点进去，
  /// 不该看出隐藏的书里记过什么。[all] 为 true 时不管（删除前提醒要列全）。
  Stream<NoteRelations> watchRelations(String noteId, {bool all = false}) {
    final links = db.select(db.noteLinks)
      ..where(
        (l) =>
            l.deletedAt.isNull() &
            (l.fromNote.equals(noteId) | l.toNote.equals(noteId)),
      );
    return links.watch().asyncMap((rows) async {
      final out = <String>{}, inc = <String>{};
      for (final l in rows) {
        if (l.fromNote == noteId) out.add(l.toNote);
        if (l.toNote == noteId) inc.add(l.fromNote);
      }
      inc.removeAll(out);
      var notes = await _notesWithBooks({...out, ...inc});
      if (!all && notes.isNotEmpty) {
        final hidden = await hiddenFingerprints(db);
        bool isHidden(Book? b) => b != null && hidden.contains(b.fingerprint);
        final self = await _notesWithBooks({noteId});
        if (hidden.isNotEmpty && !isHidden(self.firstOrNull?.book)) {
          notes = [
            for (final n in notes)
              if (!isHidden(n.book)) n,
          ];
        }
      }
      return (
        outgoing: [
          for (final n in notes)
            if (out.contains(n.note.id)) n,
        ],
        incoming: [
          for (final n in notes)
            if (inc.contains(n.note.id)) n,
        ],
      );
    });
  }

  /// 和这条笔记有关联的全部笔记（两个方向，删除前提醒用）
  Future<List<NoteWithBook>> relatedOf(String noteId) async {
    final rel = await watchRelations(noteId, all: true).first;
    return [...rel.outgoing, ...rel.incoming];
  }

  /// 这几条笔记（没删的）和它们的书，按最近修改排
  Future<List<NoteWithBook>> _notesWithBooks(Set<String> ids) async {
    if (ids.isEmpty) return const [];
    final sel =
        db.select(db.notes).join([
            leftOuterJoin(db.books, db.books.id.equalsExp(db.notes.bookId)),
          ])
          ..where(db.notes.id.isIn(ids) & db.notes.deletedAt.isNull())
          ..orderBy([OrderingTerm.desc(db.notes.updatedAt)]);
    return [
      for (final r in await sel.get())
        (note: r.readTable(db.notes), book: r.readTableOrNull(db.books)),
    ];
  }
}

final noteLinkRepositoryProvider = Provider<NoteLinkRepository>(
  (ref) => NoteLinkRepository(ref.watch(appDatabaseProvider)),
);

/// 一条笔记的关联（详情页用，实时更新）
final noteRelationsProvider = StreamProvider.family<NoteRelations, String>(
  (ref, id) => ref.watch(noteLinkRepositoryProvider).watchRelations(id),
);

/// 有关联的笔记（筛选用）
final linkedNoteIdsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(noteLinkRepositoryProvider).watchLinkedIds(),
);
