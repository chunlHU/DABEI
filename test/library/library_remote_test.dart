import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dabeidushu/app/app_info.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/library/library_catalog.dart';
import 'package:dabeidushu/features/library/library_remote.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

/// 用仓库里自带的《论语》当在线书库里的书
final _epub = File('$libraryAssets/lunyu.epub').readAsBytesSync();
final _sha = sha256.convert(_epub).toString();
final _jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

Map<String, Object?> _entry(String id, {int updatedAt = 1}) => {
  'id': id,
  'title': '论语',
  'author': '孔子',
  'lang': 'zh',
  'intro': '简介',
  'tags': ['国学', '', 3],
  'file': 'books/$id.epub',
  'size': _epub.length,
  'sha256': _sha,
  'cover': 'covers/$id.jpg',
  'updatedAt': updatedAt,
};

String _catalog(List<Map<String, Object?>> books) =>
    jsonEncode({'version': 1, 'books': books});

void main() {
  group('解析在线书目', () {
    test('合规矩的书都认，书和封面按编号拼路径', () {
      final books = parseRemoteCatalog(
        _catalog([
          _entry('lunyu-online'),
          {'id': 'nahan', 'title': '呐喊', 'author': '鲁迅'},
        ]),
      )!;
      expect(books.map((b) => b.id), ['lunyu-online', 'nahan']);
      final a = books.first;
      expect(a.remote, isTrue);
      expect(a.available, isTrue);
      expect(a.file, 'books/lunyu-online.epub');
      expect(a.cover, 'covers/lunyu-online.jpg');
      expect(a.size, _epub.length);
      expect(a.tags, ['国学']);
      expect(a.coverAsset, isNull);
      expect(a.fileAsset, isNull);
      final b = books.last;
      expect(b.available, isFalse, reason: '没有文件就是即将上架');
      expect(b.cover, isNull);
      expect(b.lang, 'zh');
    });

    test('编号、路径、校验值不合规矩的不认', () {
      final books = parseRemoteCatalog(
        _catalog([
          {..._entry('Bad'), 'id': '../x'},
          {..._entry('a'), 'file': 'https://evil.example/a.epub'},
          {..._entry('b'), 'sha256': 'abc'},
          {..._entry('c'), 'size': 0},
          {..._entry('d'), 'cover': '../../x.jpg'},
          {..._entry('e'), 'title': ' '},
          _entry('f'),
          _entry('f'),
        ]),
      )!;
      expect(books.map((b) => b.id), ['a', 'b', 'c', 'd', 'f']);
      expect(books.where((b) => b.available).map((b) => b.id), ['d', 'f']);
      expect(books.firstWhere((b) => b.id == 'd').cover, isNull);
    });

    test('不是书目时返回 null', () {
      expect(parseRemoteCatalog('<html>'), isNull);
      expect(parseRemoteCatalog('[]'), isNull);
      expect(parseRemoteCatalog('{"books": 1}'), isNull);
      expect(parseRemoteCatalog('{"books": []}'), isEmpty);
    });
  });

  test('合并书目：自带的优先，在线的补上没上架的和新书', () {
    const builtIn = [
      LibraryBook(
        id: 'lunyu',
        title: '论语',
        author: '孔子',
        cover: 'c.jpg',
        intro: '',
        file: 'lunyu.epub',
      ),
      LibraryBook(
        id: 'nahan',
        title: '呐喊',
        author: '鲁迅',
        cover: 'n.jpg',
        intro: '',
      ),
    ];
    final remote = parseRemoteCatalog(
      _catalog([_entry('lunyu'), _entry('nahan'), _entry('gatsby')]),
    )!;
    final merged = mergeLibrary(builtIn, remote);
    expect(merged.map((b) => b.id), ['lunyu', 'nahan', 'gatsby']);
    expect(merged[0].remote, isFalse);
    expect(merged[1].remote, isTrue);
    expect(merged[2].remote, isTrue);
  });

  group('读在线书目', () {
    late AppDatabase db;
    late Directory tmp;
    late Map<String, Uint8List?> served;
    late List<String> asked;
    late DateTime now;

    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(AppPaths(tmp.path)),
          libraryClockProvider.overrideWithValue(() => now),
          libraryFetcherProvider.overrideWithValue((url, max) async {
            asked.add(url);
            final b = served[url];
            return b == null || b.length > max ? null : b;
          }),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    void serve(List<Map<String, Object?>> books) {
      served[libraryUrl('catalog.json')] = utf8.encode(_catalog(books));
    }

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_remote_');
      served = {};
      asked = [];
      now = DateTime(2026, 12, 12, 9);
    });

    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    test('读到书目和封面存在手机上；下次没网也能看', () async {
      serve([_entry('lunyu-x')]);
      served[libraryUrl('covers/lunyu-x.jpg')] = _jpg;
      final c = container();
      expect(await c.read(remoteLibraryProvider.future), isEmpty);
      expect(await c.read(remoteLibraryProvider.notifier).refresh(), isTrue);
      final books = c.read(remoteLibraryProvider).value!;
      expect(books.single.localCover, isNotNull);
      expect(File(books.single.localCover!).readAsBytesSync(), _jpg);
      expect(asked, everyElement(startsWith(libraryBaseUrl)));

      served.clear();
      final again = container();
      final cached = await again.read(remoteLibraryProvider.future);
      expect(cached.single.id, 'lunyu-x');
      expect(cached.single.localCover, isNotNull);
      expect(
        await again.read(remoteLibraryProvider.notifier).refresh(),
        isFalse,
      );
      expect(again.read(remoteLibraryProvider).value!.single.id, 'lunyu-x');
    });

    test('6 小时内打开书库不再联网；换了封面删掉旧的', () async {
      serve([_entry('a')]);
      served[libraryUrl('covers/a.jpg')] = _jpg;
      final c = container();
      await c.read(remoteLibraryProvider.future);
      final ctl = c.read(remoteLibraryProvider.notifier);
      await ctl.refreshIfStale();
      expect(asked.length, 2);
      final oldCover = c.read(remoteLibraryProvider).value!.single.localCover!;

      now = now.add(const Duration(hours: 5));
      await ctl.refreshIfStale();
      expect(asked.length, 2);

      serve([_entry('a', updatedAt: 2)]);
      now = now.add(const Duration(hours: 2));
      await ctl.refreshIfStale();
      expect(asked.length, 4);
      final newCover = c.read(remoteLibraryProvider).value!.single.localCover!;
      expect(newCover, isNot(oldCover));
      expect(File(oldCover).existsSync(), isFalse);
    });

    test('封面不是图片时不存', () async {
      serve([_entry('a')]);
      served[libraryUrl('covers/a.jpg')] = utf8.encode('<html>404</html>');
      final c = container();
      await c.read(remoteLibraryProvider.future);
      await c.read(remoteLibraryProvider.notifier).refresh();
      expect(c.read(remoteLibraryProvider).value!.single.localCover, isNull);
    });
  });

  group('下载在线的书', () {
    late AppDatabase db;
    late Directory tmp;
    late AppPaths paths;
    late ImportService service;

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_download_');
      paths = AppPaths(tmp.path);
      service = ImportService(repo: BookRepository(db, paths), paths: paths);
    });

    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    final book = parseRemoteCatalog(_catalog([_entry('lunyu-x')]))!.single;

    test('下完核对校验值，放进书架，临时文件不留下', () async {
      String? url;
      final (id, fp) = await downloadLibraryBook(
        book,
        paths: paths,
        service: service,
        download: (u, part, size, onProgress) async {
          url = u;
          await part.writeAsBytes(_epub);
          onProgress(size);
        },
      );
      expect(url, '${libraryBaseUrl}books/lunyu-x.epub');
      expect(fp, startsWith('v1:'));
      final repo = BookRepository(db, paths);
      expect((await repo.byId(id))!.title, '论语');
      expect(Directory('${paths.base}/import_tmp/library').listSync(), isEmpty);
    });

    test('文件被改过：不进书架，坏文件删掉', () async {
      final bad = Uint8List.fromList(_epub)..[100] ^= 0xFF;
      await expectLater(
        downloadLibraryBook(
          book,
          paths: paths,
          service: service,
          download: (u, part, size, onProgress) => part.writeAsBytes(bad),
        ),
        throwsA(isA<LibraryChecksumError>()),
      );
      expect(Directory('${paths.base}/import_tmp/library').listSync(), isEmpty);
      expect(await BookRepository(db, paths).watchShelf().first, isEmpty);
    });

    test('下载完记下指纹：书库认得书架上已经有这本书', () async {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(paths),
          libraryDownloadProvider.overrideWithValue(
            (u, part, size, onProgress) => part.writeAsBytes(_epub),
          ),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(libraryShelfIdProvider(book), (_, _) {});
      addTearDown(sub.close);
      await c.read(libraryDownloadedProvider.future);
      expect(sub.read(), isNull);
      final id = await c.read(libraryDownloadsProvider.notifier).start(book);
      expect(id, isNotNull);
      expect(c.read(libraryDownloadsProvider), isEmpty);
      // 书库按全部的书（含隐藏书单里的）认
      await c.read(allShelfProvider.future);
      await pumpEventQueue();
      expect(sub.read(), id);
    });
  });
}
