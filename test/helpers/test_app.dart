import 'dart:io';

import 'package:dabeidushu/app/app.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/providers.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'test_db.dart';

/// 组件测试用的 App：内存数据库 + 临时目录。
class TestApp {
  TestApp()
    : db = createTestDatabase(),
      dir = Directory.systemTemp.createTempSync('dabei_app_');

  final AppDatabase db;
  final Directory dir;
  AppPaths get paths => AppPaths(dir.path);

  List<Override> get overrides => [
    appDatabaseProvider.overrideWithValue(db),
    appPathsProvider.overrideWithValue(paths),
  ];

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const DabeiApp()),
    );
    await tester.pumpAndSettle();
  }

  /// 先卸载界面，让 drift 的查询流在测试结束前关闭。
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> close() async {
    await db.close();
    dir.deleteSync(recursive: true);
  }

  /// 往书架加一本书；[withFile] 为 true 时同时创建书籍文件。
  Future<void> addBook(
    String id,
    String title, {
    String? author,
    bool withFile = true,
    int addedAt = 1,
    double? percent,
    String format = 'txt',
    List<int>? content,
  }) async {
    String? rel;
    if (withFile) {
      rel = p.join(AppPaths.booksDir, '$id.$format');
      final f = File(paths.abs(rel))..createSync(recursive: true);
      if (content != null) {
        f.writeAsBytesSync(content);
      } else {
        f.writeAsStringSync('第一章 开始\n正文');
      }
    }
    await db
        .into(db.books)
        .insert(
          BooksCompanion.insert(
            id: id,
            fingerprint: 'fp-$id',
            format: format,
            title: title,
            author: Value(author),
            filePath: Value(rel),
            fileSize: 1024,
            addedAt: addedAt,
            updatedAt: addedAt,
          ),
        );
    if (percent != null) {
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: id,
              locator: '{}',
              percent: percent,
              updatedAt: 1,
            ),
          );
    }
  }
}
