import 'dart:math';

import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/marks.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

/// 书签存在划线表里（style = bookmark）：划线的查询看不到它，书签单独取，颜色随机且不和上一个重复。
void main() {
  late AppDatabase db;
  late MarkRepository repo;

  setUp(() async {
    db = createTestDatabase();
    repo = MarkRepository(db);
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            fingerprint: 'fp1',
            format: 'txt',
            title: '青石镇旧事',
            fileSize: 1,
            addedAt: 1,
            updatedAt: 1,
            filePath: const Value('books/b1.txt'),
          ),
        );
  });

  tearDown(() => db.close());

  NoteAnchor at(int offset) => NoteAnchor(
    start: ParaPosition(offset),
    end: ParaPosition(offset),
    suffix: '这一页开头的一句',
    chapter: '第一章',
  );

  test('书签不混进划线；按加的先后列出；删掉就没了', () async {
    await repo.add('b1', [at(5)], MarkStyle.line, MarkColor.red);
    final a = await repo.addBookmark('b1', at(100));
    final b = await repo.addBookmark('b1', at(10));
    expect((await repo.listBook('b1')).map((m) => m.style), ['line']);
    expect((await repo.watchBook('b1').first).length, 1);
    final marks = await repo.watchBookmarks('b1').first;
    expect([for (final m in marks) m.id], [a, b]);
    expect(marks.first.anchor?.start.offset, 100);
    expect(marks.first.anchor?.suffix, '这一页开头的一句');
    expect(bookmarkColors.keys, contains(marks.first.color));

    await repo.delete([a]);
    expect([for (final m in await repo.watchBookmarks('b1').first) m.id], [b]);
  });

  test('颜色随机，不和上一个书签一样', () async {
    final rnd = Random(7);
    var last = bookmarkColors.keys.first;
    final seen = <String>{};
    for (var i = 0; i < 30; i++) {
      await repo.addBookmark('b1', at(i), avoidColor: last, random: rnd);
      final now = (await repo.watchBookmarks('b1').first).last.color;
      expect(now, isNot(last));
      seen.add(now);
      last = now;
    }
    expect(seen.length, greaterThan(3), reason: '颜色是随机挑的');
  });
}
