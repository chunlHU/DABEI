import 'dart:io';

import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/book_repository.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/features/bookshelf/import/import_service.dart';
import 'package:dabeidushu/features/library/library_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

/// 直接从仓库里的 assets 目录读文件（测试里不经过打包的资源）
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(File(key).readAsBytesSync()));
}

void main() {
  final catalog = parseLibraryCatalog(
    File('$libraryAssets/catalog.json').readAsStringSync(),
  );

  test('书目：内置的书和封面都在安装包里，没上架的书不带文件', () {
    expect(catalog.map((b) => b.id), containsAll(['lunyu', 'nahan']));
    for (final b in catalog) {
      expect(File(b.coverAsset!).existsSync(), isTrue, reason: b.coverAsset);
      if (b.available) {
        expect(File(b.fileAsset!).existsSync(), isTrue, reason: b.fileAsset);
      }
    }
    final lunyu = catalog.firstWhere((b) => b.id == 'lunyu');
    expect(lunyu.available, isTrue);
    expect(lunyu.highlights, isNotEmpty);
    expect(catalog.firstWhere((b) => b.id == 'nahan').available, isFalse);
  });

  group('放进书架', () {
    late AppDatabase db;
    late Directory tmp;
    late AppPaths paths;
    late BookRepository repo;
    late ImportService service;

    setUp(() {
      db = createTestDatabase();
      tmp = Directory.systemTemp.createTempSync('dabei_library_');
      paths = AppPaths(tmp.path);
      repo = BookRepository(db, paths);
      service = ImportService(repo: repo, paths: paths);
    });

    tearDown(() async {
      await db.close();
      tmp.deleteSync(recursive: true);
    });

    test('和导入 EPUB 一样进书架；再放一次还是同一本，临时文件不留下', () async {
      final lunyu = catalog.firstWhere((b) => b.id == 'lunyu');
      final bundle = _DiskBundle();
      final id = await addLibraryBook(
        lunyu,
        paths: paths,
        service: service,
        bundle: bundle,
      );
      final book = (await repo.byId(id))!;
      expect(book.title, '论语');
      expect(book.format, 'epub');

      final again = await addLibraryBook(
        lunyu,
        paths: paths,
        service: service,
        bundle: bundle,
      );
      expect(again, id);
      final tmpDir = Directory('${paths.base}/import_tmp');
      expect(tmpDir.listSync(), isEmpty);
    });

    test('还没上架的书不能放进书架', () {
      final nahan = catalog.firstWhere((b) => b.id == 'nahan');
      expect(
        () => addLibraryBook(nahan, paths: paths, service: service),
        throwsStateError,
      );
    });
  });
}
