import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/sync/cloud_sync.dart';
import 'package:dabeidushu/features/sync/sync_backend.dart';
import 'package:dabeidushu/features/sync/sync_store.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/memory_backend.dart';
import '../helpers/test_db.dart';

/// 一台测试设备：自己的数据库、文件夹，共用一个"网盘"
class Phone {
  Phone(this.cloud) {
    db = createTestDatabase();
    dir = Directory.systemTemp.createTempSync('dabei_cloud_');
    paths = AppPaths(dir.path);
    store = SyncStore(db, paths);
    books = BookRepository(db, paths);
    notes = NoteRepository(db, paths);
    sync = CloudSync(store, cloud);
  }

  final MemoryBackend cloud;
  late final AppDatabase db;
  late final Directory dir;
  late final AppPaths paths;
  late final SyncStore store;
  late final BookRepository books;
  late final NoteRepository notes;
  late final CloudSync sync;

  Future<void> start() => store.start();

  Future<CloudReport> run() => sync.run();

  Future<void> addBook(String id, String fp, {String text = '第一章 正文'}) async {
    final rel = 'books/$id.txt';
    File(paths.abs(rel))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    final now = DateTime.now().millisecondsSinceEpoch;
    await books.insert(
      BooksCompanion.insert(
        id: id,
        fingerprint: fp,
        format: 'txt',
        title: '书$id',
        filePath: Value(rel),
        fileSize: utf8.encode(text).length,
        addedAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<Book?> book(String fp) => books.byFingerprint(fp);

  Future<List<Note>> liveNotes() async => [
    for (final n in await db.select(db.notes).get())
      if (n.deletedAt == null) n,
  ];

  Future<void> close() async {
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

const anchor = NoteAnchor(
  start: ParaPosition(10, 0, 5),
  end: ParaPosition(10, 3, 5),
);

Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 3));

void main() {
  late MemoryBackend cloud;
  late Phone a, b;

  setUp(() async {
    cloud = MemoryBackend();
    a = Phone(cloud);
    b = Phone(cloud);
    await a.start();
    await b.start();
  });

  tearDown(() async {
    await a.close();
    await b.close();
  });

  test('一台加的书、笔记、进度，另一台同步后都有；书在另一台是"本机未导入"', () async {
    await a.addBook('a1', 'v1:aaa');
    final id = await a.notes.add(
      bookId: 'a1',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '想法',
    );
    await a.books.saveTxtProgress('a1', const ParaPosition(20), 0.3);
    final r = await a.run();
    expect(r.pushed, 3);

    final rb = await b.run();
    expect(rb.applied, 3);
    final got = await b.book('v1:aaa');
    expect(got, isNotNull);
    expect(got!.filePath, isNull);
    final n = await b.liveNotes();
    expect(n.single.id, id);
    expect(n.single.body, '想法');
    final p = await (b.db.select(b.db.progress)).getSingle();
    expect(p.percent, 0.3);

    // 云端的文件：根目录格式、各设备自己的文件夹
    expect(cloud.files.keys, contains('sync.json'));
    final me = await a.sync.deviceId();
    expect(cloud.files.keys, contains('devices/$me/info.json'));
    expect(cloud.files.keys, contains('devices/$me/changes/00000001.json.gz'));
  });

  test('两台来回改：新的覆盖旧的；删除也同步过去', () async {
    await a.addBook('a1', 'v1:aaa');
    final id = await a.notes.add(
      bookId: 'a1',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '一',
    );
    await a.run();
    await b.run();
    await tick();
    await b.notes.setBody(id, '二（手机 B 改的）');
    await b.run();
    await a.run();
    expect((await a.liveNotes()).single.body, '二（手机 B 改的）');

    await tick();
    await a.notes.delete(id);
    await a.run();
    await b.run();
    expect(await b.liveNotes(), isEmpty);
  });

  test('同一条两台都改了：按修改时间，后改的赢（不看谁先同步）', () async {
    await a.addBook('a1', 'v1:aaa');
    final id = await a.notes.add(
      bookId: 'a1',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '原来',
    );
    await a.run();
    await b.run();
    await tick();
    await a.notes.setBody(id, 'A 先改');
    await tick();
    await b.notes.setBody(id, 'B 后改');
    // B 先同步，A 后同步：A 的改动更早，不能盖掉 B 的
    await b.run();
    await a.run();
    await b.run();
    expect((await a.liveNotes()).single.body, 'B 后改');
    expect((await b.liveNotes()).single.body, 'B 后改');
  });

  test('没有改动时再同步：不重复合并，不再上传', () async {
    await a.addBook('a1', 'v1:aaa');
    await a.run();
    await b.run();
    cloud.calls.clear();
    final r = await b.run();
    expect(r.pushed, 0);
    expect(r.applied, 0);
    expect(cloud.calls.where((c) => c.startsWith('PUT')), isEmpty);
    // 读根目录、列设备、读另一台的 info：请求很少
    expect(cloud.calls.length, lessThanOrEqualTo(4));
  });

  test('上传中途断网：下次同步补上，不丢改动', () async {
    await a.addBook('a1', 'v1:aaa');
    await a.run();
    await tick();
    await a.books.rename('a1', title: '改名后');
    cloud.failNextPut = const SyncFailure(SyncProblem.network);
    await expectLater(a.run(), throwsA(isA<SyncFailure>()));
    await a.run();
    await b.run();
    expect((await b.book('v1:aaa'))!.title, '改名后');
  });

  test('云端格式比本机新：停下来提示升级，不合并', () async {
    cloud.files['sync.json'] = utf8.encode(jsonEncode({'format': 99}));
    await a.addBook('a1', 'v1:aaa');
    await expectLater(
      a.run(),
      throwsA(
        isA<SyncFailure>().having(
          (f) => f.problem,
          'problem',
          SyncProblem.tooNew,
        ),
      ),
    );
  });

  test('别的设备的一批改动格式更新：也停下来', () async {
    await a.addBook('a1', 'v1:aaa');
    await a.run();
    final me = await a.sync.deviceId();
    cloud.files['devices/$me/changes/00000001.json.gz'] = encodeBatch({
      'format': 2,
      'changes': <Object>[],
    });
    await expectLater(b.run(), throwsA(isA<SyncFailure>()));
    // 没读成：位置不前进，升级后还能读到
    expect(await b.sync.cursors(), isEmpty);
  });

  test('批次多了做快照、删旧批次；新设备从快照读到全部', () async {
    await a.addBook('a1', 'v1:aaa');
    final id = await a.notes.add(
      bookId: 'a1',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
      body: '0',
    );
    for (var i = 1; i <= CloudSync.compactEvery + 1; i++) {
      await tick();
      await a.notes.setBody(id, '$i');
      await a.run();
    }
    // 再同步几次把旧批次删完（一次最多删 maxDeletes 个）
    for (var i = 0; i < 3; i++) {
      await a.run();
    }
    final me = await a.sync.deviceId();
    final mine = cloud.files.keys.where((k) => k.startsWith('devices/$me/'));
    expect(mine.where((k) => k.contains('snapshot-')), hasLength(1));
    expect(
      mine.where((k) => k.contains('/changes/')).length,
      lessThan(CloudSync.compactEvery ~/ 2),
    );

    // 新设备：从快照读，再读快照之后的批次
    final c = Phone(cloud);
    addTearDown(c.close);
    await c.start();
    await c.run();
    expect((await c.liveNotes()).single.body, '${CloudSync.compactEvery + 1}');
    expect(await c.book('v1:aaa'), isNotNull);
  });

  test('删掉的笔记做快照后也不会在老设备上复活', () async {
    await a.addBook('a1', 'v1:aaa');
    final id = await a.notes.add(
      bookId: 'a1',
      kind: NoteKind.text,
      anchor: anchor,
      quote: '原文',
    );
    await a.run();
    await b.run();
    await tick();
    await a.notes.delete(id);
    await a.run();
    for (var i = 0; i < CloudSync.compactEvery + 2; i++) {
      await tick();
      await a.books.rename('a1', title: '名$i');
      await a.run();
    }
    // B 很久没同步，旧批次已经删了：从快照读，删除记录还在
    await b.run();
    expect(await b.liveNotes(), isEmpty);
  });

  test('别的设备的文件夹被删了重来：从头读', () async {
    await a.addBook('a1', 'v1:aaa');
    await a.run();
    await b.run();
    final me = await a.sync.deviceId();
    cloud.files.removeWhere((k, _) => k.startsWith('devices/$me/'));
    // A 换了同步位置后重新上传全部
    await CloudSync.resetPosition(a.store);
    await a.store.start();
    await a.addBook('a2', 'v1:bbb');
    await a.run();
    await b.run();
    expect(await b.book('v1:bbb'), isNotNull);
  });

  test('书籍文件：本机有的上传，另一台下载后放进书架；删掉的书云端文件也删', () async {
    await a.addBook('a1', 'v1:aaa', text: '正文内容');
    await a.run();
    await b.run();
    final up = await a.sync.syncFiles(
      attach: (_, _) async {},
      abs: a.paths.abs,
      temp: Directory(a.paths.abs('.tmp')),
    );
    expect(up.uploaded, 1);
    expect(cloud.files.keys, contains('files/v1-aaa.txt'));

    final attached = <String>[];
    final down = await b.sync.syncFiles(
      attach: (book, f) async {
        attached.add('${book.fingerprint}:${f.readAsStringSync()}');
      },
      abs: b.paths.abs,
      temp: Directory(b.paths.abs('.tmp')),
    );
    expect(down.downloaded, 1);
    expect(attached, ['v1:aaa:正文内容']);

    await tick();
    await a.books.delete('a1', deleteFile: true);
    await a.sync.syncFiles(
      attach: (_, _) async {},
      abs: a.paths.abs,
      temp: Directory(a.paths.abs('.tmp')),
    );
    expect(cloud.files.keys, isNot(contains('files/v1-aaa.txt')));
  });
}
