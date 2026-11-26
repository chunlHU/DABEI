import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  BooksCompanion book(
    String id, {
    required int addedAt,
    int? lastReadAt,
    int? deletedAt,
  }) => BooksCompanion.insert(
    id: id,
    fingerprint: 'fp-$id',
    format: 'txt',
    title: '书 $id',
    fileSize: 1024,
    addedAt: addedAt,
    lastReadAt: Value(lastReadAt),
    updatedAt: addedAt,
    deletedAt: Value(deletedAt),
  );

  test('书架按导入时间排序（新的在前），打开过也不挪位置；不显示已删除的书', () async {
    await db.batch((b) {
      b.insertAll(db.books, [
        book('a', addedAt: 100),
        book('b', addedAt: 200, lastReadAt: 900),
        book('c', addedAt: 300),
        book('d', addedAt: 400, deletedAt: 500),
      ]);
    });

    final shelf = await BookRepository(
      db,
      const AppPaths('/nonexistent'),
    ).watchShelf().first;
    expect(shelf.map((b) => b.book.id), ['c', 'b', 'a']);
    // 没有文件路径的书显示为"本机未导入"
    expect(shelf.every((b) => b.missingFile), isTrue);
  });

  test('从书架删除的书也从书单里去掉（单机版不显示"在别的手机上"）', () async {
    await db.into(db.books).insert(book('a', addedAt: 1));
    await db.into(db.books).insert(book('b', addedAt: 2));
    await db
        .into(db.booklists)
        .insert(
          BooklistsCompanion.insert(
            id: 'l1',
            name: '想读',
            books: const Value('["fp-a","fp-b"]'),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    final repo = BookRepository(db, const AppPaths('/tmp/none'));
    await repo.delete('a', deleteFile: false);
    final l = await db.select(db.booklists).getSingle();
    expect(l.books, '["fp-b"]');
    expect(l.updatedAt, greaterThan(1));
  });

  // 先写数据库、再删文件
  test('删书：数据库写失败时书和文件都还在；写成功后才删文件', () async {
    final dir = Directory.systemTemp.createTempSync('dabei_del_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = AppPaths(dir.path);
    final file = File(paths.abs('books/a.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('正文');
    final cover = File(paths.abs('covers/a.jpg'))
      ..createSync(recursive: true)
      ..writeAsStringSync('封面');
    await db
        .into(db.books)
        .insert(
          book('a', addedAt: 1).copyWith(
            filePath: const Value('books/a.txt'),
            coverPath: const Value('covers/a.jpg'),
          ),
        );
    final repo = BookRepository(db, paths);

    // 模拟数据库写失败（比如存储满了）
    await db.customStatement(
      'CREATE TRIGGER fail_books BEFORE UPDATE ON books '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await expectLater(repo.delete('a', deleteFile: true), throwsA(anything));
    expect(file.existsSync(), isTrue, reason: '数据库没写成，文件不能先删');
    expect(cover.existsSync(), isTrue);
    expect((await repo.byId('a'))!.deletedAt, isNull);

    await db.customStatement('DROP TRIGGER fail_books');
    await repo.delete('a', deleteFile: true);
    expect(file.existsSync(), isFalse);
    expect(cover.existsSync(), isFalse);
    expect((await repo.byId('a'))!.deletedAt, isNotNull);

    // 文件已经不在了（比如被系统清理）也照样能删
    await db
        .into(db.books)
        .insert(
          book('b', addedAt: 2).copyWith(filePath: const Value('books/b.txt')),
        );
    await repo.delete('b', deleteFile: true);
    expect((await repo.byId('b'))!.deletedAt, isNotNull);
  });

  test('早期导入的、书名带换行的书在启动时修正为第一行', () async {
    await db
        .into(db.books)
        .insert(
          book(
            'a',
            addedAt: 1,
          ).copyWith(title: const Value('民国印记（套装3本）\n民国风度\n民国印象')),
        );
    await db.into(db.books).insert(book('b', addedAt: 2));
    final repo = BookRepository(db, const AppPaths('/nonexistent'));
    expect(await repo.fixMultilineTitles(), 1);
    expect((await repo.byId('a'))!.title, '民国印记（套装3本）');
    expect(await repo.fixMultilineTitles(), 0, reason: '只修一次');
  });

  test('同一指纹的书只能存在一本', () async {
    await db.into(db.books).insert(book('a', addedAt: 1));
    final dup = book(
      'b',
      addedAt: 2,
    ).copyWith(fingerprint: const Value('fp-a'));
    expect(
      () => db.into(db.books).insert(dup),
      throwsA(isA<SqliteException>()),
    );
  });

  test('全部表都能建立并读写', () async {
    await db
        .into(db.settings)
        .insert(SettingsCompanion.insert(key: 'shelf.view', value: '"grid"'));
    await db
        .into(db.outbox)
        .insert(
          OutboxCompanion.insert(
            entity: 'book',
            entityId: 'a',
            op: 'upsert',
            payload: '{}',
            createdAt: 1,
          ),
        );
    expect(await db.select(db.settings).get(), hasLength(1));
    expect((await db.select(db.outbox).getSingle()).seq, 1);
  });

  test('笔记：文字笔记与语音笔记都能保存，并能按关键字查到', () async {
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            id: 'n1',
            bookId: 'a',
            kind: 'text',
            locator: '{"t":"txt","start":10,"end":40}',
            quote: '昏黄的灯火渐渐暗了下来',
            body: const Value('这一段写得很好'),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            id: 'n2',
            bookId: 'a',
            kind: 'voice',
            locator: '{"t":"txt","start":100,"end":120}',
            quote: '渡口的河水',
            audioPath: const Value('notes/n2.m4a'),
            audioMs: const Value(3200),
            createdAt: 2,
            updatedAt: 2,
          ),
        );

    final hits = await (db.select(
      db.notes,
    )..where((n) => n.body.like('%写得%') | n.quote.like('%写得%'))).get();
    expect(hits.map((n) => n.id), ['n1']);
    final voice = await (db.select(
      db.notes,
    )..where((n) => n.id.equals('n2'))).getSingle();
    expect(voice.body, isNull);
    expect(voice.audioMs, 3200);
  });
}
