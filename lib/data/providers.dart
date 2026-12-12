import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/settings/first_install.dart';
import 'app_paths.dart';
import 'book_repository.dart';
import 'database.dart';

/// 全局唯一的数据库实例。测试时用 `overrideWithValue` 换成内存数据库。
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open(firstInstall: firstInstallSettings());
  ref.onDispose(db.closeOnce);
  return db;
});

final bookRepositoryProvider = Provider<BookRepository>(
  (ref) => BookRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(appPathsProvider),
  ),
);

/// 书架上的书（实时更新）。
final shelfProvider = StreamProvider<List<ShelfItem>>(
  (ref) => ref.watch(bookRepositoryProvider).watchShelf(),
);

/// 单本书（实时更新）。
final bookProvider = StreamProvider.family<Book?, String>((ref, id) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(
    db.books,
  )..where((b) => b.id.equals(id))).watchSingleOrNull();
});
