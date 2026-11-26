import 'package:drift/drift.dart';

import '../../data/database.dart';
import 'chapter_indexer.dart';
import 'chapter_rules.dart';
import 'txt_reader.dart';

/// TXT 目录在数据库里的存取（chapters 表，按原文件字节偏移量）。
///
/// 再次打开时只查"一共多少章"和"当前位置在哪一章"，都走索引，几毫秒；
/// 完整目录只在打开目录面板时才读出来（一次读出 13 万章要 0.8 秒左右，打开书时不需要）。
class TxtIndexStore {
  TxtIndexStore(this.db);

  final AppDatabase db;

  static String _metaKey(String bookId) => 'txtindex.$bookId';

  /// 目录在这些条件变化时失效，需要重建：分章规则版本、编码、文件大小。
  static String validityOf(TxtSource src) =>
      'v$chapterRulesVersion|${src.encoding.id}|${src.length}';

  Future<bool> isValid(String bookId, TxtSource src) async {
    final row = await (db.select(
      db.settings,
    )..where((s) => s.key.equals(_metaKey(bookId)))).getSingleOrNull();
    return row?.value == validityOf(src);
  }

  Future<int> count(String bookId) async {
    final maxIdx = db.chapters.idx.max();
    final v =
        await (db.selectOnly(db.chapters)
              ..addColumns([maxIdx])
              ..where(db.chapters.bookId.equals(bookId)))
            .map((r) => r.read(maxIdx))
            .getSingle();
    return v == null ? 0 : v + 1;
  }

  /// 包含 [offset] 的章节（序号, 章节）。
  Future<(int, TxtChapter)?> chapterAt(String bookId, int offset) async {
    final row =
        await (db.select(db.chapters)
              ..where(
                (c) =>
                    c.bookId.equals(bookId) &
                    c.startByte.isSmallerOrEqualValue(offset),
              )
              ..orderBy([(c) => OrderingTerm.desc(c.startByte)])
              ..limit(1))
            .getSingleOrNull();
    if (row != null) return (row.idx, _toChapter(row));
    final first =
        await (db.select(db.chapters)
              ..where((c) => c.bookId.equals(bookId) & c.idx.equals(0)))
            .getSingleOrNull();
    return first == null ? null : (0, _toChapter(first));
  }

  Future<TxtChapter?> chapter(String bookId, int idx) async {
    final row =
        await (db.select(db.chapters)
              ..where((c) => c.bookId.equals(bookId) & c.idx.equals(idx)))
            .getSingleOrNull();
    return row == null ? null : _toChapter(row);
  }

  Future<List<TxtChapter>> all(String bookId) async {
    final rows =
        await (db.select(db.chapters)
              ..where((c) => c.bookId.equals(bookId))
              ..orderBy([(c) => OrderingTerm(expression: c.idx)]))
            .get();
    return [for (final r in rows) _toChapter(r)];
  }

  /// 保存目录：每 5000 条一批写入，避免一次性构造十几万条记录占用大量内存。
  Future<void> save(String bookId, TxtSource src, TxtIndex index) async {
    await clear(bookId);
    final chapters = index.chapters;
    const batchSize = 5000;
    for (var start = 0; start < chapters.length; start += batchSize) {
      final end = start + batchSize < chapters.length
          ? start + batchSize
          : chapters.length;
      await db.batch((b) {
        b.insertAll(db.chapters, [
          for (var i = start; i < end; i++)
            ChaptersCompanion.insert(
              bookId: bookId,
              idx: i,
              title: chapters[i].title,
              level: chapters[i].level,
              startByte: chapters[i].start,
              endByte: chapters[i].end,
            ),
        ]);
      });
    }
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: _metaKey(bookId),
            value: validityOf(src),
          ),
        );
  }

  Future<void> clear(String bookId) async {
    await (db.delete(db.chapters)..where((c) => c.bookId.equals(bookId))).go();
    await (db.delete(
      db.settings,
    )..where((s) => s.key.equals(_metaKey(bookId)))).go();
  }

  /// 删除全部书的目录（技术验证页重测"首次打开"用）。返回删除的目录条数。
  Future<int> clearAll() async {
    final n = await db.delete(db.chapters).go();
    await (db.delete(
      db.settings,
    )..where((s) => s.key.like('${_metaKey('')}%'))).go();
    return n;
  }

  static TxtChapter _toChapter(ChapterEntry r) =>
      TxtChapter(r.title, r.level, r.startByte, r.endByte);
}
