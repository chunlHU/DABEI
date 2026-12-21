import 'package:drift/drift.dart';

import 'database.dart';
import 'tags.dart';

// 隐藏书单："我的 → 书单"最上面那一张，进去要密码。里面的书不在书架、别的书单、笔记页、
// AI 书房助手里出现，只在这张书单里看得到。
//
// 它就是书单表里一条固定编号的记录（不改表）：跟着同步，几台手机上是同一张；
// 普通书单的编号是 UUID，不会撞上。密码不在这里，见 hidden_lock.dart（只存本机）。

/// 隐藏书单的编号
const hiddenBooklistId = 'hidden';

/// 查书、查笔记时要哪些书
enum HiddenScope {
  /// 不在隐藏书单里的（平时）
  visible,

  /// 只要隐藏书单里的
  hidden,

  /// 全部
  all,
}

/// 把隐藏书单接到查询上（drift 按 join 里的表判断要不要重查，书单一改，书架、笔记页马上跟着变）。
/// 只用来过滤，不取它的列。
Join<HasResultSet, dynamic> hiddenListJoin(AppDatabase db) => leftOuterJoin(
  db.booklists,
  db.booklists.id.equals(hiddenBooklistId) & db.booklists.deletedAt.isNull(),
  useColumns: false,
);

/// 和 [hiddenListJoin] 一起用：书（`books` 表这一行）在不在隐藏书单里。
/// 书单里存的是指纹（JSON 数组），用 SQLite 的 json_each 展开比对，不用把整张书单读出来
Expression<bool> inHiddenList(AppDatabase db) => CustomExpression<bool>(
  '(${db.books.actualTableName}.fingerprint IN '
  '(SELECT value FROM json_each(${db.booklists.actualTableName}.books)))',
);

/// [scope] 对应的过滤条件；[HiddenScope.all] 时为 null（不过滤）。
/// 笔记左连接书时书可能没有（书删掉了），那时算"不在隐藏书单里"
Expression<bool>? hiddenFilter(AppDatabase db, HiddenScope scope) =>
    switch (scope) {
      HiddenScope.all => null,
      HiddenScope.visible =>
        db.booklists.books.isNull() |
            db.books.fingerprint.isNull() |
            inHiddenList(db).not(),
      HiddenScope.hidden =>
        db.booklists.books.isNotNull() &
            db.books.fingerprint.isNotNull() &
            inHiddenList(db),
    };

/// 隐藏书单里书的指纹（没有这张书单时是空的）
Future<Set<String>> hiddenFingerprints(AppDatabase db) async {
  final l =
      await (db.select(
            db.booklists,
          )..where((x) => x.id.equals(hiddenBooklistId) & x.deletedAt.isNull()))
          .getSingleOrNull();
  return decodeFingerprints(l?.books);
}

/// 隐藏书单里书的指纹（实时）
Stream<Set<String>> watchHiddenFingerprints(AppDatabase db) =>
    (db.select(db.booklists)
          ..where((x) => x.id.equals(hiddenBooklistId) & x.deletedAt.isNull()))
        .watchSingleOrNull()
        .map((l) => decodeFingerprints(l?.books));

/// 书单里的指纹
Set<String> decodeFingerprints(String? raw) => decodeTags(raw).toSet();
