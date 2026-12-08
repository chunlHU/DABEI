import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/notes/note_repository.dart';
import 'package:dabeidushu/features/purify/purify_repository.dart';
import 'package:dabeidushu/features/reader/render/content.dart';
import 'package:dabeidushu/features/sync/sync_models.dart';
import 'package:dabeidushu/features/sync/sync_store.dart';
import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late Directory dir;
  late AppPaths paths;
  late SyncStore store;
  late BookRepository books;
  late NoteRepository notes;
  late PurifyRepository rules;

  setUp(() {
    db = createTestDatabase();
    dir = Directory.systemTemp.createTempSync('dabei_sync_');
    paths = AppPaths(dir.path);
    store = SyncStore(db, paths);
    books = BookRepository(db, paths);
    notes = NoteRepository(db, paths);
    rules = PurifyRepository(db);
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> addBook(
    String id,
    String fp, {
    int at = 1000,
    bool withFile = true,
  }) async {
    String? rel;
    if (withFile) {
      rel = 'books/$id.txt';
      File(paths.abs(rel))
        ..createSync(recursive: true)
        ..writeAsStringSync('第一章 正文');
    }
    await books.insert(
      BooksCompanion.insert(
        id: id,
        fingerprint: fp,
        format: 'txt',
        title: '书$id',
        author: const Value('作者'),
        filePath: Value(rel),
        coverPath: const Value('covers/x.jpg'),
        fileSize: 100,
        encoding: const Value('utf-8'),
        addedAt: at,
        updatedAt: at,
      ),
    );
  }

  Future<List<String>> outbox() async => [
    for (final r in await db.select(db.outbox).get())
      '${r.entity}:${r.entityId}',
  ];

  const anchor = NoteAnchor(
    start: ParaPosition(10, 0, 5),
    end: ParaPosition(10, 3, 5),
  );

  SyncChange remoteBook(String fp, int at, {bool deleted = false}) =>
      SyncChange(
        entity: SyncEntity.book,
        key: fp,
        updatedAt: at,
        deleted: deleted,
        data: deleted
            ? {'fingerprint': fp}
            : {
                'fingerprint': fp,
                'format': 'txt',
                'title': '云端的书',
                'author': '某人',
                'fileSize': 300,
                'groupId': null,
                'addedAt': 5,
              },
      );

  String loc(int offset) =>
      jsonEncode(ReadingLocation(ParaPosition(offset)).toJson());

  group('记录本机改动（outbox）', () {
    test('没开同步时什么都不记', () async {
      await addBook('b1', 'fp1');
      await notes.add(
        bookId: 'b1',
        kind: NoteKind.text,
        anchor: anchor,
        quote: '原文',
      );
      expect(await outbox(), isEmpty);
    });

    test('开着同步：新增、修改、软删除都记；同一条只记一行', () async {
      await store.start();
      await addBook('b1', 'fp1');
      final id = await notes.add(
        bookId: 'b1',
        kind: NoteKind.text,
        anchor: anchor,
        quote: '原文',
        body: '想法',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await notes.setBody(id, '改过的想法');
      await books.saveTxtProgress('b1', const ParaPosition(10), 0.1);
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await books.saveTxtProgress('b1', const ParaPosition(20), 0.2);
      expect(
        await outbox(),
        unorderedEquals(['book:b1', 'note:$id', 'progress:b1']),
      );
    });

    test('只改本机用的字段（打开时间）不算改动', () async {
      await addBook('b1', 'fp1');
      await store.start();
      await books.markOpened('b1');
      expect(await outbox(), isEmpty);
    });
  });

  group('要上传的改动', () {
    test('第一次同步：全部上传；只有元数据，没有文件、封面、正文', () async {
      await addBook('b1', 'fp1');
      await books.saveTxtProgress('b1', const ParaPosition(10), 0.1);
      final noteId = await notes.add(
        bookId: 'b1',
        kind: NoteKind.voice,
        anchor: anchor,
        quote: '原文',
        audioPath: 'notes/x.m4a',
        audioMs: 3000,
      );
      await rules.addText('广告词', bookId: 'b1');
      await rules.replaceAutoRules('b1', ['自动识别的广告行']);
      await store.start();
      final p = await store.pending();
      final byEntity = {for (final c in p.changes) '${c.entity}:${c.key}': c};
      expect(byEntity.keys, contains('book:fp1'));
      expect(byEntity.keys, contains('progress:fp1'));
      expect(byEntity.keys, contains('note:$noteId'));
      // 自动识别的规则不同步
      final ruleChanges = p.changes.where(
        (c) => c.entity == SyncEntity.purifyRule,
      );
      expect(ruleChanges, hasLength(1));
      expect(ruleChanges.single.data['pattern'], '广告词');
      expect(ruleChanges.single.data['bookFingerprint'], 'fp1');

      final book = byEntity['book:fp1']!;
      expect(book.data.keys, isNot(contains('filePath')));
      expect(book.data.keys, isNot(contains('coverPath')));
      expect(book.data.keys, isNot(contains('encoding')));
      final note = byEntity['note:$noteId']!;
      expect(note.data['bookFingerprint'], 'fp1');
      expect(note.data['audioMs'], 3000);
      expect(note.data.keys, isNot(contains('audioPath')));
      final json = jsonEncode([for (final c in p.changes) c.toJson()]);
      expect(json, isNot(contains('第一章 正文')));
      expect(json, isNot(contains('books/')));

      await p.done();
      expect((await store.pending()).changes, isEmpty);
    });

    test('之后只上传改过的；上传期间又改的留到下一次', () async {
      await addBook('b1', 'fp1');
      await addBook('b2', 'fp2');
      await store.start();
      await (await store.pending()).done();
      await books.delete('b2', deleteFile: true);
      final p = await store.pending();
      expect(p.changes.map((c) => '${c.key}${c.deleted ? '已删' : ''}'), [
        'fp2已删',
      ]);
      expect(p.changes.single.data, {'fingerprint': 'fp2'});
      // 上传过程中又看了一页
      await books.saveTxtProgress('b1', const ParaPosition(10), 0.1);
      await p.done();
      expect((await store.pending()).changes.map((c) => c.entity), [
        SyncEntity.progress,
      ]);
    });

    test('删除的笔记只传删除标记，不带内容', () async {
      await addBook('b1', 'fp1');
      final id = await notes.add(
        bookId: 'b1',
        kind: NoteKind.text,
        anchor: anchor,
        quote: '原文',
        body: '秘密',
      );
      await store.start();
      await (await store.pending()).done();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await notes.delete(id);
      final c = (await store.pending()).changes.single;
      expect(c.deleted, isTrue);
      expect(c.data, {'bookFingerprint': 'fp1'});
    });
  });

  group('合并拉下来的改动', () {
    test('本机没有的书加到书架上，显示"本机未导入"；合并时不记成本机改动', () async {
      await store.start();
      final n = await store.apply([remoteBook('fpX', 50)], cursors: {'k': '7'});
      expect(n, 1);
      final b = (await books.byFingerprint('fpX'))!;
      expect(b.title, '云端的书');
      expect(b.filePath, isNull);
      expect(b.updatedAt, 50);
      final shelf = await books.watchShelf().first;
      expect(shelf.single.missingFile, isTrue);
      expect(await store.meta('k'), '7');
      expect(await outbox(), isEmpty);
    });

    test('新的覆盖旧的；旧的不改', () async {
      await addBook('b1', 'fp1', at: 1000);
      await store.apply([remoteBook('fp1', 900)]);
      expect((await books.byId('b1'))!.title, '书b1');
      await store.apply([remoteBook('fp1', 2000)]);
      final b = (await books.byId('b1'))!;
      expect(b.title, '云端的书');
      // 本机的文件、编码不受影响
      expect(b.filePath, 'books/b1.txt');
      expect(b.encoding, 'utf-8');
    });

    test('其他设备删掉的书：本机也删掉，导入的文件一起删', () async {
      await addBook('b1', 'fp1', at: 1000);
      final file = File(paths.abs('books/b1.txt'));
      expect(file.existsSync(), isTrue);
      await store.apply([remoteBook('fp1', 2000, deleted: true)]);
      final b = (await books.byId('b1'))!;
      expect(b.deletedAt, isNotNull);
      expect(b.filePath, isNull);
      expect(file.existsSync(), isFalse);
      expect(await books.watchShelf().first, isEmpty);
      // 再导入同一个文件会恢复（导入时按指纹找到这本书）
      expect((await books.byFingerprint('fp1'))!.id, 'b1');
    });

    test('进度：本机没读过的直接用；书架按最近阅读排序', () async {
      await addBook('b1', 'fp1');
      await store.apply([
        SyncChange(
          entity: SyncEntity.progress,
          key: 'fp1',
          updatedAt: 5000,
          data: {'locator': loc(300), 'percent': 0.3, 'device': 'A'},
        ),
      ]);
      expect(await books.loadTxtPosition('b1'), const ParaPosition(300));
      expect((await books.byId('b1'))!.lastReadAt, 5000);
      expect(await store.watchRemoteProgress('b1').first, isNull);
    });

    test('进度：本机读过、云端更新并且位置不同：不直接改，等打开书时提示', () async {
      await addBook('b1', 'fp1');
      await books.saveTxtProgress('b1', const ParaPosition(10), 0.01);
      final local = (await (db.select(db.progress)).getSingle()).updatedAt;
      await store.apply([
        SyncChange(
          entity: SyncEntity.progress,
          key: 'fp1',
          updatedAt: local + 1000,
          data: {'locator': loc(900), 'percent': 0.9},
        ),
      ]);
      expect(await books.loadTxtPosition('b1'), const ParaPosition(10));
      final r = (await store.watchRemoteProgress('b1').first)!;
      expect(r.location.pos, const ParaPosition(900));
      expect(r.percent, 0.9);
      await store.clearRemoteProgress('b1');
      expect(await store.watchRemoteProgress('b1').first, isNull);

      // 本机更新的、位置一样的都不提示
      await store.apply([
        SyncChange(
          entity: SyncEntity.progress,
          key: 'fp1',
          updatedAt: local - 1,
          data: {'locator': loc(500), 'percent': 0.5},
        ),
        SyncChange(
          entity: SyncEntity.progress,
          key: 'fp1',
          updatedAt: local + 5000,
          data: {'locator': loc(10), 'percent': 0.01},
        ),
      ]);
      expect(await store.watchRemoteProgress('b1').first, isNull);
    });

    test('笔记：按指纹找到本机的书；本机的录音保留；删除时删掉录音', () async {
      await addBook('local-id', 'fp1');
      final id = await notes.add(
        bookId: 'local-id',
        kind: NoteKind.voice,
        anchor: anchor,
        quote: '原文',
        audioPath: 'notes/n.m4a',
        audioMs: 2000,
      );
      final audio = File(paths.abs('notes/n.m4a'))
        ..createSync(recursive: true)
        ..writeAsStringSync('音频');
      final created = (await notes.byId(id))!;
      SyncChange note(int at, {bool deleted = false, String body = '补的文字'}) =>
          SyncChange(
            entity: SyncEntity.note,
            key: id,
            updatedAt: at,
            deleted: deleted,
            data: {
              'bookFingerprint': 'fp1',
              'kind': 'voice',
              'locator': created.locator,
              'quote': '原文',
              'body': body,
              'audioMs': 2000,
              'createdAt': created.createdAt,
            },
          );
      await store.apply([note(created.updatedAt + 10)]);
      var n = (await notes.byId(id))!;
      expect(n.body, '补的文字');
      expect(n.audioPath, 'notes/n.m4a');
      await store.apply([note(created.updatedAt + 20, deleted: true)]);
      n = (await notes.byId(id))!;
      expect(n.deletedAt, isNotNull);
      expect(n.audioPath, isNull);
      expect(audio.existsSync(), isFalse);
    });

    test('其他设备的语音笔记：本机没有录音，显示"录音在另一台手机上"', () async {
      await addBook('b1', 'fp1');
      await store.apply([
        SyncChange(
          entity: SyncEntity.note,
          key: 'n-remote',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'fp1',
            'kind': 'voice',
            'locator': jsonEncode(anchor.toJson()),
            'quote': '原文',
            'body': null,
            'audioMs': 4000,
            'createdAt': 9,
          },
        ),
      ]);
      final n = (await notes.byId('n-remote'))!;
      expect(n.bookId, 'b1');
      expect(n.audioElsewhere, isTrue);
      expect(n.anchor, anchor);
    });

    test('笔记的书本机没有（被删掉了）：跳过', () async {
      final n = await store.apply([
        const SyncChange(
          entity: SyncEntity.note,
          key: 'n1',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'nope',
            'kind': 'text',
            'locator': '{}',
            'quote': 'q',
            'body': 'b',
            'audioMs': null,
            'createdAt': 1,
          },
        ),
      ]);
      expect(n, 0);
    });

    test('同一批里书在笔记后面也能对上（先合并书）', () async {
      final n = await store.apply([
        SyncChange(
          entity: SyncEntity.note,
          key: 'n1',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'fpX',
            'kind': 'text',
            'locator': jsonEncode(anchor.toJson()),
            'quote': 'q',
            'body': 'b',
            'audioMs': null,
            'createdAt': 1,
          },
        ),
        remoteBook('fpX', 5),
      ]);
      expect(n, 2);
      final book = (await books.byFingerprint('fpX'))!;
      expect((await notes.byId('n1'))!.bookId, book.id);
    });

    test('净化规则：用户加的、关掉的内置规则', () async {
      await addBook('b1', 'fp1');
      await store.apply([
        const SyncChange(
          entity: SyncEntity.purifyRule,
          key: 'r1',
          updatedAt: 10,
          data: {
            'pattern': '本章未完',
            'isRegex': false,
            'scope': 'book',
            'bookFingerprint': 'fp1',
            'enabled': true,
            'source': 'user',
          },
        ),
      ]);
      final loaded = await rules.load('b1');
      expect(loaded.rules.map((r) => r.pattern), contains('本章未完'));
    });

    test('划线、高亮：按指纹找到本机的书；样式不认识的跳过；删除标记照收', () async {
      await addBook('b1', 'fp1');
      final n = await store.apply([
        SyncChange(
          entity: SyncEntity.mark,
          key: 'm1',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'fp1',
            'locator': jsonEncode(anchor.toJson()),
            'style': 'wave',
            'color': 'blue',
            'createdAt': 1,
          },
        ),
        const SyncChange(
          entity: SyncEntity.mark,
          key: 'm2',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'fp1',
            'locator': '{}',
            'style': 'zigzag',
            'color': 'blue',
            'createdAt': 1,
          },
        ),
      ]);
      expect(n, 1);
      final m = await (db.select(
        db.marks,
      )..where((m) => m.id.equals('m1'))).getSingle();
      expect((m.bookId, m.style, m.color), ('b1', 'wave', 'blue'));
      await store.apply([
        const SyncChange(
          entity: SyncEntity.mark,
          key: 'm1',
          updatedAt: 20,
          deleted: true,
          data: {},
        ),
      ]);
      final gone = await (db.select(
        db.marks,
      )..where((m) => m.id.equals('m1'))).getSingle();
      expect(gone.deletedAt, isNotNull);
    });

    test('PDF 的涂鸦（样式 ink）照收，连着它的涂鸦笔记', () async {
      await addBook('b1', 'fp1');
      final n = await store.apply([
        const SyncChange(
          entity: SyncEntity.mark,
          key: 'k1',
          updatedAt: 10,
          data: {
            'bookFingerprint': 'fp1',
            'locator': '{"t":"pdf","pg":2,"rc":[0,0,10000,10000],"ink":[]}',
            'style': 'ink',
            'color': 'plum',
            'createdAt': 1,
            'noteId': 'n-doodle',
          },
        ),
      ]);
      expect(n, 1);
      final m = await db.select(db.marks).getSingle();
      expect((m.style, m.noteId), ('ink', 'n-doodle'));
    });

    test('笔记关联：按 uuid 收下、删除标记照收', () async {
      final n = await store.apply([
        const SyncChange(
          entity: SyncEntity.noteLink,
          key: 'l1',
          updatedAt: 10,
          data: {'fromNote': 'n1', 'toNote': 'n2', 'createdAt': 1},
        ),
      ]);
      expect(n, 1);
      final l = await db.select(db.noteLinks).getSingle();
      expect((l.fromNote, l.toNote, l.deletedAt), ('n1', 'n2', null));
      await store.apply([
        const SyncChange(
          entity: SyncEntity.noteLink,
          key: 'l1',
          updatedAt: 20,
          deleted: true,
          data: {},
        ),
      ]);
      expect((await db.select(db.noteLinks).getSingle()).deletedAt, isNotNull);
    });

    test('纸质书、自己设的阅读状态：上传和合并', () async {
      await addBook('b1', 'fp1');
      await store.start();
      await (db.update(db.books)..where((b) => b.id.equals('b1'))).write(
        const BooksCompanion(readState: Value('done'), updatedAt: Value(5000)),
      );
      await db
          .into(db.paperBooks)
          .insert(
            PaperBooksCompanion.insert(
              id: 'p1',
              title: '麦田',
              finishedAt: 10,
              createdAt: 10,
              updatedAt: 10,
            ),
          );
      final p = await store.pending();
      final byEntity = {for (final c in p.changes) '${c.entity}:${c.key}': c};
      expect(byEntity['book:fp1']!.data['readState'], 'done');
      expect(byEntity['paper_book:p1']!.data, {
        'title': '麦田',
        'author': null,
        'finishedAt': 10,
        'createdAt': 10,
      });
      await p.done();

      // 其他设备：补了作者、把书设回在读
      final n = await store.apply([
        const SyncChange(
          entity: SyncEntity.paperBook,
          key: 'p1',
          updatedAt: 20,
          data: {
            'title': '麦田',
            'author': '周禾',
            'finishedAt': 10,
            'createdAt': 10,
          },
        ),
        const SyncChange(
          entity: SyncEntity.paperBook,
          key: 'p2',
          updatedAt: 20,
          data: {'title': '旧城', 'finishedAt': 15, 'createdAt': 15},
        ),
        SyncChange(
          entity: SyncEntity.book,
          key: 'fp1',
          updatedAt: 6000,
          data: {
            ...remoteBook('fp1', 6000).data,
            'title': '书b1',
            'readState': 'reading',
          },
        ),
      ]);
      expect(n, 3);
      final paper = await (db.select(
        db.paperBooks,
      )..orderBy([(p) => OrderingTerm.asc(p.id)])).get();
      expect(paper.map((p) => (p.title, p.author)), [
        ('麦田', '周禾'),
        ('旧城', null),
      ]);
      expect((await books.byFingerprint('fp1'))!.readState, 'reading');
      // 旧版 App 传来的书没有阅读状态：本机的不动
      await store.apply([remoteBook('fp1', 7000)]);
      expect((await books.byFingerprint('fp1'))!.readState, 'reading');
      // 删除标记照收
      await store.apply([
        const SyncChange(
          entity: SyncEntity.paperBook,
          key: 'p2',
          updatedAt: 30,
          deleted: true,
          data: {},
        ),
      ]);
      expect(
        (await (db.select(
          db.paperBooks,
        )..where((p) => p.id.equals('p2'))).getSingle()).deletedAt,
        isNotNull,
      );
    });

    test('资源类型：上传、合并；不认识的值、旧版传来的没有这一项时本机的不动', () async {
      await addBook('b1', 'fp1');
      await store.start();
      await books.setKind(['b1'], 'paper');
      final p = await store.pending();
      expect(p.changes.firstWhere((c) => c.key == 'fp1').data['kind'], 'paper');
      await p.done();

      await store.apply([
        SyncChange(
          entity: SyncEntity.book,
          key: 'fp1',
          updatedAt: 1 << 50,
          data: {...remoteBook('fp1', 1 << 50).data, 'kind': 'book'},
        ),
      ]);
      expect((await books.byFingerprint('fp1'))!.kind, 'book');
      await store.apply([
        SyncChange(
          entity: SyncEntity.book,
          key: 'fp1',
          updatedAt: (1 << 50) + 1,
          data: {...remoteBook('fp1', (1 << 50) + 1).data, 'kind': 'web'},
        ),
      ]);
      expect((await books.byFingerprint('fp1'))!.kind, 'book');
      await books.setKind(['b1'], 'paper');
      await store.apply([remoteBook('fp1', 1 << 51)]);
      expect((await books.byFingerprint('fp1'))!.kind, 'paper');
    });

    test('内容不完整的跳过，不影响其他的', () async {
      final n = await store.apply([
        const SyncChange(
          entity: SyncEntity.book,
          key: 'bad',
          updatedAt: 1,
          data: {'title': '缺字段'},
        ),
        remoteBook('good', 1),
      ]);
      expect(n, 1);
      expect(await books.byFingerprint('bad'), isNull);
    });
  });

  test('停止同步：不再记录，清掉待上传的和待提示的进度', () async {
    await store.start();
    await addBook('b1', 'fp1');
    await store.setMeta('rp:b1', '{}');
    await store.stop();
    expect(await outbox(), isEmpty);
    await addBook('b2', 'fp2');
    expect(await outbox(), isEmpty);
    expect(await store.meta('rp:b1'), isNull);
  });
}
