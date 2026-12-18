import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../features/bookshelf/import/title_parser.dart';
import '../features/reader/render/content.dart';
import 'app_paths.dart';
import 'database.dart';
import 'hidden_books.dart';

/// 书架上的一本书。
class ShelfItem {
  const ShelfItem({
    required this.book,
    required this.percent,
    required this.coverFile,
    required this.missingFile,
  });

  final Book book;

  /// 阅读进度 0–1；没读过为 null
  final double? percent;

  /// 封面图片（EPUB 自带）；没有时显示文字封面
  final String? coverFile;

  /// 本机没有这本书的文件（其他设备同步过来的书单）
  final bool missingFile;
}

/// 保存在数据库里的阅读位置：章节内的段落位置 [pos]；
/// EPUB 另外记录章节在 spine 中的序号 [spine]（TXT 的段落位置是全书字节偏移量，不需要）。
class ReadingLocation {
  const ReadingLocation(this.pos, {this.spine});

  final ParaPosition pos;
  final int? spine;

  bool get isEpub => spine != null;

  Map<String, dynamic> toJson() => {
    't': isEpub ? 'epub' : 'txt',
    's': ?spine,
    'o': pos.offset,
    'c': pos.char,
    'l': pos.len,
  };

  static ReadingLocation? fromJson(Map<String, dynamic> m) {
    final t = m['t'];
    final o = (m['o'] as num?)?.toInt();
    if (o == null || (t != 'txt' && t != 'epub')) return null;
    final pos = ParaPosition(
      o,
      (m['c'] as num?)?.toInt() ?? 0,
      (m['l'] as num?)?.toInt() ?? 0,
    );
    if (t == 'txt') return ReadingLocation(pos);
    final spine = (m['s'] as num?)?.toInt();
    return spine == null ? null : ReadingLocation(pos, spine: spine);
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingLocation && other.pos == pos && other.spine == spine;

  @override
  int get hashCode => Object.hash(pos, spine);
}

/// 书籍相关的数据库操作。
class BookRepository {
  BookRepository(this.db, this.paths);

  final AppDatabase db;
  final AppPaths paths;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  /// 书架：未删除的书，按导入时间倒序（新导入的在前）。打开读过的书不会挪位置；
  /// 本次读过的书另外放在"本次在读"区。
  ///
  /// 平时不含隐藏书单里的书（[scope]，见 hidden_books.dart）。
  Stream<List<ShelfItem>> watchShelf({
    HiddenScope scope = HiddenScope.visible,
  }) {
    final hidden = hiddenFilter(db, scope);
    final q =
        db.select(db.books).join([
            leftOuterJoin(
              db.progress,
              db.progress.bookId.equalsExp(db.books.id),
            ),
            if (hidden != null) hiddenListJoin(db),
          ])
          ..where(db.books.deletedAt.isNull())
          ..where(hidden ?? const Constant(true))
          ..orderBy([
            OrderingTerm(expression: db.books.addedAt, mode: OrderingMode.desc),
            OrderingTerm(expression: db.books.id),
          ]);
    return q.watch().map(
      (rows) => [
        for (final r in rows)
          _item(r.readTable(db.books), r.readTableOrNull(db.progress)),
      ],
    );
  }

  ShelfItem _item(Book b, ReadingProgress? pr) {
    final file = b.filePath == null ? null : paths.abs(b.filePath!);
    return ShelfItem(
      book: b,
      percent: pr?.percent,
      coverFile: b.coverPath == null ? null : paths.abs(b.coverPath!),
      missingFile: file == null || !File(file).existsSync(),
    );
  }

  Future<Book?> byId(String id) =>
      (db.select(db.books)..where((b) => b.id.equals(id))).getSingleOrNull();

  /// 按指纹查找（包括已删除的书，用于恢复）。
  Future<Book?> byFingerprint(String fingerprint) => (db.select(
    db.books,
  )..where((b) => b.fingerprint.equals(fingerprint))).getSingleOrNull();

  Future<void> insert(BooksCompanion book) => db.into(db.books).insert(book);

  /// 重新关联文件 / 恢复已删除的书。
  Future<void> restore(
    String id, {
    required String filePath,
    String? coverPath,
  }) => (db.update(db.books)..where((b) => b.id.equals(id))).write(
    BooksCompanion(
      filePath: Value(filePath),
      coverPath: coverPath == null ? const Value.absent() : Value(coverPath),
      deletedAt: const Value(null),
      updatedAt: Value(_now()),
    ),
  );

  /// 补上本机的文件（网盘同步下载的）：只改本机用的字段，不改修改时间
  Future<void> attachFile(
    String id, {
    required String filePath,
    String? coverPath,
  }) => (db.update(db.books)..where((b) => b.id.equals(id))).write(
    BooksCompanion(
      filePath: Value(filePath),
      coverPath: coverPath == null ? const Value.absent() : Value(coverPath),
    ),
  );

  /// 打开阅读时调用：记下打开时间（"今日在读""本周在读"按它算；书架顺序不变）。
  Future<void> markOpened(String id) =>
      (db.update(db.books)..where((b) => b.id.equals(id))).write(
        BooksCompanion(lastReadAt: Value(_now())),
      );

  /// 改书名、作者（改了会同步给其他设备）。[author] 为空时去掉作者。
  Future<void> rename(String id, {required String title, String? author}) {
    final t = title.trim();
    if (t.isEmpty) return Future.value();
    final a = author?.trim();
    return (db.update(db.books)..where((b) => b.id.equals(id))).write(
      BooksCompanion(
        title: Value(t),
        author: Value(a == null || a.isEmpty ? null : a),
        updatedAt: Value(_now()),
      ),
    );
  }

  /// 改文献信息（JSON，见 PaperMeta；null 表示清空）。会同步给其他设备
  Future<void> setPaperMeta(String id, String? json) =>
      (db.update(db.books)..where((b) => b.id.equals(id))).write(
        BooksCompanion(paperMeta: Value(json), updatedAt: Value(_now())),
      );

  /// 改资源类型（书籍 / 文献，见 `ResourceKind`）
  Future<void> setKind(Iterable<String> ids, String kind) =>
      (db.update(db.books)..where((b) => b.id.isIn(ids.toList()))).write(
        BooksCompanion(kind: Value(kind), updatedAt: Value(_now())),
      );

  /// 从书架删除（软删除，以后同步给其他设备）。[deleteFile] 为 true 时同时删除导入的书籍文件。
  Future<void> delete(String id, {required bool deleteFile}) async {
    final book = await byId(id);
    if (book == null) return;
    final now = _now();
    await db.transaction(() async {
      await (db.update(db.books)..where((b) => b.id.equals(id))).write(
        BooksCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          filePath: deleteFile ? const Value(null) : const Value.absent(),
          coverPath: deleteFile ? const Value(null) : const Value.absent(),
        ),
      );
      // 书单里也去掉这本书（不然书单里会剩下看不到的书）
      final fp = jsonEncode(book.fingerprint);
      final lists = await (db.select(
        db.booklists,
      )..where((l) => l.deletedAt.isNull() & l.books.contains(fp))).get();
      for (final l in lists) {
        final left = [
          for (final f in (jsonDecode(l.books) as List).cast<String>())
            if (f != book.fingerprint) f,
        ];
        await (db.update(db.booklists)..where((x) => x.id.equals(l.id))).write(
          BooklistsCompanion(
            books: Value(jsonEncode(left)),
            updatedAt: Value(now),
          ),
        );
      }
    });
    // 数据库写好以后再删文件：写失败时书和文件都还在；
    // 删文件失败最多留下一个没用的文件，不会出现"书架上有、文件没了"
    if (deleteFile) {
      // PDF 卡片阅读的缓存（切分结果、卡片图片）也不要了
      try {
        final cache = Directory(
          paths.abs(p.join(AppPaths.cacheDir, 'pdf', id)),
        );
        if (cache.existsSync()) cache.deleteSync(recursive: true);
      } on FileSystemException {
        // 忽略
      }
      for (final rel in [book.filePath, book.coverPath]) {
        if (rel == null) continue;
        try {
          final f = File(paths.abs(rel));
          if (f.existsSync()) f.deleteSync();
        } on FileSystemException {
          // 忽略
        }
      }
    }
  }

  /// 保存阅读进度，精确到字。
  Future<void> saveProgress(
    String bookId,
    ReadingLocation loc,
    double percent,
  ) => db
      .into(db.progress)
      .insertOnConflictUpdate(
        ProgressCompanion.insert(
          bookId: bookId,
          locator: jsonEncode(loc.toJson()),
          percent: percent,
          updatedAt: _now(),
        ),
      );

  /// 上次读到的位置；没读过（或记录无法识别）返回 null。
  Future<ReadingLocation?> loadLocation(String bookId) async {
    final row = await (db.select(
      db.progress,
    )..where((p) => p.bookId.equals(bookId))).getSingleOrNull();
    if (row == null) return null;
    try {
      return ReadingLocation.fromJson(
        jsonDecode(row.locator) as Map<String, dynamic>,
      );
    } on FormatException {
      return null;
    }
  }

  /// 保存 PDF 读到的页：位置记成 {"t":"pdf","p":页码}，进度 = 第几页 / 总页数。
  Future<void> savePdfPage(String bookId, int page, int pageCount) => db
      .into(db.progress)
      .insertOnConflictUpdate(
        ProgressCompanion.insert(
          bookId: bookId,
          locator: jsonEncode({'t': 'pdf', 'p': page}),
          percent: pageCount <= 1 ? 1 : (page + 1) / pageCount,
          updatedAt: _now(),
        ),
      );

  /// 上次读到的 PDF 页（从 0 起）；没读过返回 null。
  Future<int?> loadPdfPage(String bookId) async {
    final row = await (db.select(
      db.progress,
    )..where((p) => p.bookId.equals(bookId))).getSingleOrNull();
    if (row == null) return null;
    try {
      final m = jsonDecode(row.locator);
      return m is Map && m['t'] == 'pdf' ? (m['p'] as num?)?.toInt() : null;
    } on FormatException {
      return null;
    }
  }

  /// 保存 TXT 阅读进度。
  Future<void> saveTxtProgress(
    String bookId,
    ParaPosition pos,
    double percent,
  ) => saveProgress(bookId, ReadingLocation(pos), percent);

  /// 上次读到的 TXT 位置；没读过返回 null。
  Future<ParaPosition?> loadTxtPosition(String bookId) async {
    final loc = await loadLocation(bookId);
    return loc == null || loc.isEpub ? null : loc.pos;
  }

  /// 修正早期导入的、书名或作者里带换行的书（只取第一行）。返回修正的本数。
  Future<int> fixMultilineTitles() async {
    final rows = await (db.select(
      db.books,
    )..where((b) => b.title.like('%\n%') | b.author.like('%\n%'))).get();
    for (final r in rows) {
      await (db.update(db.books)..where((b) => b.id.equals(r.id))).write(
        BooksCompanion(
          title: Value(cleanMetaText(r.title) ?? r.title),
          author: Value(cleanMetaText(r.author)),
          updatedAt: Value(_now()),
        ),
      );
    }
    return rows.length;
  }

  /// 更新书籍的编码（手动切换编码）。
  Future<void> setEncoding(String bookId, String encoding) =>
      (db.update(db.books)..where((b) => b.id.equals(bookId))).write(
        BooksCompanion(encoding: Value(encoding), updatedAt: Value(_now())),
      );

  Future<String?> getSetting(String key) async => (await (db.select(
    db.settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setSetting(String key, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  Future<void> deleteSetting(String key) =>
      (db.delete(db.settings)..where((s) => s.key.equals(key))).go();

  /// 键以 [prefix] 开头的全部设置（键 → 值），例如每本书单独选的封面。
  /// LIKE 里的 `_` 是通配符，所以先粗筛、再按前缀精确地挑一遍
  Future<Map<String, String>> settingsWithPrefix(String prefix) async {
    final rows = await (db.select(
      db.settings,
    )..where((s) => s.key.like('$prefix%'))).get();
    return {
      for (final s in rows)
        if (s.key.startsWith(prefix)) s.key: s.value,
    };
  }
}
