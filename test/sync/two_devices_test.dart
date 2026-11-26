import 'dart:io';

import 'package:dabeidushu/app/feature_flags.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/sync/sync_api.dart';
import 'package:dabeidushu/features/sync/sync_engine.dart';
import 'package:dabeidushu/features/sync/sync_models.dart';
import 'package:dabeidushu/features/sync/sync_store.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_sync_server.dart';
import '../helpers/test_db.dart';

/// 一台手机：自己的数据库和目录，连着同一个服务器。
class Device {
  Device(this.server)
    : db = createTestDatabase(),
      dir = Directory.systemTemp.createTempSync('dabei_dev_') {
    paths = AppPaths(dir.path);
    store = SyncStore(db, paths);
    books = BookRepository(db, paths);
    notes = NoteRepository(db, paths);
  }

  final FakeSyncServer server;
  final AppDatabase db;
  final Directory dir;
  late final AppPaths paths;
  late final SyncStore store;
  late final BookRepository books;
  late final NoteRepository notes;

  Future<void> login() async {
    await store.resetCursor();
    await store.start();
  }

  Future<SyncReport> sync() => SyncEngine(store, server.client()).run();

  /// 导入一本书（不同手机上 id 不同，指纹相同）
  Future<String> import(String fp, {String title = '星海'}) async {
    final id = 'id-$fp-${dir.path.hashCode}';
    final rel = 'books/$id.txt';
    File(paths.abs(rel))
      ..createSync(recursive: true)
      ..writeAsStringSync('正文');
    final now = DateTime.now().millisecondsSinceEpoch;
    await books.insert(
      BooksCompanion.insert(
        id: id,
        fingerprint: fp,
        format: 'txt',
        title: title,
        filePath: Value(rel),
        fileSize: 6,
        addedAt: now,
        updatedAt: now,
      ),
    );
    return id;
  }

  Future<Book?> book(String fp) => books.byFingerprint(fp);

  Future<List<Note>> allNotes() async => [
    for (final n in await db.select(db.notes).get())
      if (n.deletedAt == null) n,
  ];

  Future<void> close() async {
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

const _anchor = NoteAnchor(
  start: ParaPosition(10, 0, 5),
  end: ParaPosition(10, 3, 5),
);

/// 让修改时间一定不同（同一毫秒内的两次修改分不出先后）
Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 3));

void main() {
  // 同步在单机版里关着；这些测试验证留着的同步引擎，打开开关
  setUpAll(() => FeatureFlags.sync = true);
  tearDownAll(() => FeatureFlags.sync = false);
  late FakeSyncServer server;
  late Device a, b;

  setUp(() async {
    server = FakeSyncServer();
    a = Device(server);
    b = Device(server);
    await a.login();
    await b.login();
  });

  tearDown(() async {
    await a.close();
    await b.close();
  });

  test('书单、进度、笔记双向同步', () async {
    final idA = await a.import('fp1');
    await a.books.saveTxtProgress(idA, const ParaPosition(500), 0.5);
    await a.notes.add(
      bookId: idA,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: 'A 的想法',
    );
    await a.sync();
    await b.sync();

    final onB = (await b.book('fp1'))!;
    expect(onB.title, '星海');
    expect(onB.filePath, isNull, reason: 'B 没有文件：显示"本机未导入"');
    expect(await b.books.loadTxtPosition(onB.id), const ParaPosition(500));
    final notesB = await b.allNotes();
    expect(notesB.single.body, 'A 的想法');
    expect(notesB.single.bookId, onB.id);

    // 反过来：B 写的笔记 A 也能看到
    await b.notes.add(
      bookId: onB.id,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: 'B 的想法',
    );
    await b.sync();
    await a.sync();
    expect(
      (await a.allNotes()).map((n) => n.body),
      unorderedEquals(['A 的想法', 'B 的想法']),
    );
  });

  test('两台都断网时各写笔记，联网后两边都能看到全部笔记', () async {
    final idA = await a.import('fp1');
    await a.sync();
    await b.sync();
    final idB = (await b.book('fp1'))!.id;

    server.offline = true;
    await a.notes.add(
      bookId: idA,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: '断网时 A 写的',
    );
    await b.notes.add(
      bookId: idB,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: '断网时 B 写的',
    );
    await expectLater(a.sync(), throwsA(isA<ApiException>()));
    await expectLater(b.sync(), throwsA(isA<ApiException>()));

    server.offline = false;
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(
        (await d.allNotes()).map((n) => n.body),
        unorderedEquals(['断网时 A 写的', '断网时 B 写的']),
      );
    }
  });

  test('同一条笔记两台都改：后改的为准（LWW）', () async {
    final idA = await a.import('fp1');
    final noteId = await a.notes.add(
      bookId: idA,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: '原来的',
    );
    await a.sync();
    await b.sync();

    await tick();
    await b.notes.setBody(noteId, 'B 先改的');
    await tick();
    await a.notes.setBody(noteId, 'A 后改的');
    // B 先上传，A 后上传：A 的更新
    await b.sync();
    await a.sync();
    await b.sync();
    expect((await a.notes.byId(noteId))!.body, 'A 后改的');
    expect((await b.notes.byId(noteId))!.body, 'A 后改的');
  });

  test('先改的后上传：服务器退回，本机照着服务器上更新的改', () async {
    final idA = await a.import('fp1');
    final noteId = await a.notes.add(
      bookId: idA,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: '原来的',
    );
    await a.sync();
    await b.sync();

    await tick();
    await a.notes.setBody(noteId, 'A 先改的');
    await tick();
    await b.notes.setBody(noteId, 'B 后改的');
    await b.sync();
    // A 上传时服务器上的（B 的）更新：A 的被退回，A 改成 B 的
    final r = await a.sync();
    expect(r.applied, greaterThan(0));
    expect((await a.notes.byId(noteId))!.body, 'B 后改的');
  });

  test('删除笔记、删除书都同步到另一台', () async {
    final idA = await a.import('fp1');
    final noteId = await a.notes.add(
      bookId: idA,
      kind: NoteKind.text,
      anchor: _anchor,
      quote: '原文',
      body: '要删的',
    );
    await a.sync();
    await b.sync();
    expect(await b.allNotes(), hasLength(1));

    await tick();
    await a.notes.delete(noteId);
    await a.books.delete(idA, deleteFile: true);
    await a.sync();
    await b.sync();
    expect(await b.allNotes(), isEmpty);
    expect(await b.books.watchShelf().first, isEmpty);
    // 服务器上删除的笔记不留内容
    expect(server.record(SyncEntity.note, noteId)!.data, {
      'bookFingerprint': 'fp1',
    });
  });

  test('两台手机导入过同一本书：按指纹对上，不会出现两本', () async {
    final idA = await a.import('fp1', title: 'A 导入的');
    await tick();
    final idB = await b.import('fp1', title: 'B 导入的');
    expect(idA, isNot(idB));
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await a.books.watchShelf().first, hasLength(1));
    expect(await b.books.watchShelf().first, hasLength(1));
    // 后导入的书名为准，各自的文件都还在
    expect((await a.book('fp1'))!.title, 'B 导入的');
    expect((await a.book('fp1'))!.filePath, isNotNull);
    expect((await b.book('fp1'))!.filePath, isNotNull);
  });

  test('A 读到后面了：B 打开这本书时提示"其他设备读到了…"', () async {
    final idA = await a.import('fp1');
    await a.sync();
    await b.sync();
    final idB = (await b.book('fp1'))!.id;
    await b.books.saveTxtProgress(idB, const ParaPosition(100), 0.1);
    await b.sync();

    await tick();
    await a.books.saveTxtProgress(idA, const ParaPosition(9000), 0.9);
    await a.sync();
    await b.sync();
    // 不直接改 B 的进度
    expect(await b.books.loadTxtPosition(idB), const ParaPosition(100));
    final r = (await b.store.watchRemoteProgress(idB).first)!;
    expect(r.location.pos.offset, 9000);
    expect(r.percent, 0.9);
  });

  test('同步不会把拉下来的改动再传回去', () async {
    await a.import('fp1');
    await a.sync();
    await b.sync();
    final v = server.version;
    final r = await b.sync();
    expect(r.pushed, 0);
    expect(server.version, v);
  });

  test('第一次同步：本机已有的全部上传；数据多时分批', () async {
    for (var i = 0; i < 520; i++) {
      await a.import('fp$i');
    }
    final r = await a.sync();
    expect(r.pushed, 520);
    expect(
      server.records.where((c) => c.entity == SyncEntity.book),
      hasLength(520),
    );
    await b.sync();
    expect(await b.books.watchShelf().first, hasLength(520));
  });
}
