import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/library.dart';
import 'package:dabeidushu/features/bookshelf/shelf_grouping.dart';
import 'package:dabeidushu/features/stats/paper_books.dart';
import 'package:dabeidushu/features/stats/reading_stats.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late PaperBookRepository repo;
  var now = 1000;

  setUp(() {
    db = createTestDatabase();
    now = 1000;
    repo = PaperBookRepository(db, now: () => now);
  });
  tearDown(() => db.close());

  test('纸质书：书名必填、作者可以以后补；录入即读完，按读完的先后排；删掉是软删除', () async {
    expect(() => repo.add('  '), throwsArgumentError);
    final a = await repo.add('  麦田\n', author: ' ');
    now = 2000;
    final b = await repo.add('旧城', author: '许知秋');
    var list = await repo.watchAll().first;
    expect(list.map((p) => (p.title, p.author)), [('麦田', null), ('旧城', '许知秋')]);
    expect(list.first.finishedAt, 1000);
    // 补上作者
    now = 3000;
    await repo.update(a, '麦田', author: '周禾');
    list = await repo.watchAll().first;
    expect(list.first.author, '周禾');
    expect(list.first.updatedAt, 3000);
    expect(() => repo.update(a, ''), throwsArgumentError);
    // 删掉
    await repo.delete(b);
    list = await repo.watchAll().first;
    expect(list.map((p) => p.title), ['麦田']);
    final row = await (db.select(
      db.paperBooks,
    )..where((p) => p.id.equals(b))).getSingle();
    expect(row.deletedAt, isNotNull, reason: '软删除，以后同步时其他设备也删');
    expect(row.deviceId, isNotNull, reason: '设备编号自动填');
  });

  test('自己设的阅读状态：为准（没打开过也能设成读完，读完的也能设回在读）；取消后按进度算', () async {
    Book book(String? state) => Book(
      id: 'b',
      fingerprint: 'fp',
      format: 'txt',
      title: '书',
      fileSize: 100,
      tags: '[]',
      readState: state,
      addedAt: 1,
      updatedAt: 1,
    );
    ShelfItem item(String? state, double? percent) => ShelfItem(
      book: book(state),
      percent: percent,
      coverFile: null,
      missingFile: false,
    );
    expect(ReadState.of(item(null, null)), ReadState.unread);
    expect(ReadState.of(item(null, 0.99)), ReadState.done);
    expect(ReadState.of(item('done', null)), ReadState.done);
    expect(ReadState.of(item('reading', 0.99)), ReadState.reading);
    expect(ReadState.of(item('unread', 0.5)), ReadState.unread);
    expect(ReadState.of(item('乱写', 0.5)), ReadState.reading);
    // 读完的书里也算上
    expect(finishedBooks([item('done', null), item(null, 0.3)]), hasLength(1));
  });

  test('设阅读状态存进数据库，改了更新时间（以后同步）', () async {
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            fingerprint: 'fp1',
            format: 'txt',
            title: '书',
            fileSize: 10,
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    final lib = LibraryRepository(db);
    await lib.setReadState(['b1'], 'done');
    var b = await db.select(db.books).getSingle();
    expect(b.readState, 'done');
    expect(b.updatedAt, greaterThan(1));
    await lib.setReadState(['b1'], null);
    b = await db.select(db.books).getSingle();
    expect(b.readState, isNull);
  });
}
