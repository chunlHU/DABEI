import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/hidden_books.dart';
import '../../data/providers.dart';
import '../../data/tags.dart';

/// 预设的书籍标签。用户也可以自己加。
const presetBookTags = [
  '文学',
  '小说',
  '科幻',
  '悬疑',
  '历史',
  '哲学',
  '传记',
  '心理',
  '社科',
  '经济',
  '科普',
  '艺术',
  '诗词',
  '武侠',
  '玄幻',
  '言情',
  '成长',
  '工具书',
];

/// 没有标签的书归到这一组
const untaggedLabel = '未分类';

extension BookTagsX on Book {
  /// 标签（第一个是主标签）
  List<String> get tagList => decodeTags(tags);

  /// 主标签；没有标签时为 null
  String? get primaryTag => tagList.firstOrNull;
}

/// 标签、书单。标签和书单跟着账号同步（改了就更新 updatedAt）。
class LibraryRepository {
  LibraryRepository(this.db);

  final AppDatabase db;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  static const _customTagsKey = 'tags.custom';

  // ---------------- 标签 ----------------

  /// 整个换掉一本书的标签（第一个是主标签）
  Future<void> setTags(String bookId, List<String> tags) =>
      (db.update(db.books)..where((b) => b.id.equals(bookId))).write(
        BooksCompanion(tags: Value(encodeTags(tags)), updatedAt: Value(_now())),
      );

  /// 自己设阅读状态：reading / unread / done；null = 按进度自动算
  Future<void> setReadState(Iterable<String> bookIds, String? state) =>
      (db.update(db.books)..where((b) => b.id.isIn(bookIds))).write(
        BooksCompanion(readState: Value(state), updatedAt: Value(_now())),
      );

  /// 给几本书加上标签（已有的保留；原来没有标签的，加的第一个成为主标签）
  Future<void> addTags(Iterable<String> bookIds, List<String> tags) =>
      db.transaction(() async {
        final rows = await (db.select(
          db.books,
        )..where((b) => b.id.isIn(bookIds))).get();
        for (final b in rows) {
          await setTags(b.id, [...b.tagList, ...tags]);
        }
      });

  /// 用户自己加过的标签（标签面板里和预设的一起列出来）
  Future<List<String>> customTags() async {
    final raw = await (db.select(
      db.settings,
    )..where((s) => s.key.equals(_customTagsKey))).getSingleOrNull();
    return decodeTags(raw?.value);
  }

  Future<void> addCustomTag(String tag) async {
    final t = tag.trim();
    if (t.isEmpty || presetBookTags.contains(t)) return;
    final list = await customTags();
    if (list.contains(t)) return;
    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: _customTagsKey,
            value: encodeTags([...list, t]),
          ),
        );
  }

  /// 把所有书上的标签 [from] 改名成 [to]（[to] 为 null 时从所有书上去掉）；
  /// 自己加过的标签列表跟着改。改到的书更新 updatedAt，跟着同步到别的设备。返回改了几本书
  Future<int> renameTag(String from, String? to) => db.transaction(() async {
    final target = to?.trim();
    final next = target == null || target.isEmpty ? null : target;
    // 书再多也只有几千本，全读出来在这里挑，不用 LIKE（标签里可能有 % _ 这些字符）
    final rows = await (db.select(
      db.books,
    )..where((b) => b.deletedAt.isNull())).get();
    var n = 0;
    for (final b in rows) {
      final tags = renameTagIn(b.tagList, from, next);
      if (tags == null) continue;
      await setTags(b.id, tags);
      n++;
    }
    // 自己加的标签列表：改名的跟着改、删掉的去掉；预设标签改了名，新名字记成自己加的
    final custom = await customTags();
    var list = renameTagIn(custom, from, next) ?? custom;
    if (next != null &&
        !presetBookTags.contains(next) &&
        !list.contains(next)) {
      list = [...list, next];
    }
    if (encodeTags(list) != encodeTags(custom)) {
      await db
          .into(db.settings)
          .insertOnConflictUpdate(
            SettingsCompanion.insert(
              key: _customTagsKey,
              value: encodeTags(list),
            ),
          );
    }
    return n;
  });

  // ---------------- 书单 ----------------

  /// 书单（不含隐藏书单：它固定在"我的 → 书单"最上面，单独处理）
  Stream<List<Booklist>> watchBooklists() =>
      (db.select(db.booklists)
            ..where(
              (l) => l.deletedAt.isNull() & l.id.equals(hiddenBooklistId).not(),
            )
            ..orderBy([
              (l) => OrderingTerm.asc(l.sort),
              (l) => OrderingTerm.asc(l.createdAt),
            ]))
          .watch();

  /// 隐藏书单（还没建时为 null）
  Stream<Booklist?> watchHiddenBooklist() =>
      (db.select(db.booklists)..where((l) => l.id.equals(hiddenBooklistId)))
          .watchSingleOrNull()
          .map((l) => l == null || l.deletedAt != null ? null : l);

  /// 第一次设密码时建好隐藏书单；别的手机同步过来的、以前删掉过的（旧版 App 上当普通书单删的）都接着用
  Future<void> ensureHiddenBooklist() async {
    final now = _now();
    await db
        .into(db.booklists)
        .insert(
          BooklistsCompanion.insert(
            id: hiddenBooklistId,
            // 界面上不显示这个名字（显示的是"隐藏书单"的译文）；旧版 App 同步过去时看到的是它
            name: '隐藏书单',
            sort: const Value(-1),
            createdAt: now,
            updatedAt: now,
          ),
          onConflict: DoUpdate(
            (_) => BooklistsCompanion(
              deletedAt: const Value(null),
              updatedAt: Value(now),
            ),
            where: (old) => old.deletedAt.isNotNull(),
          ),
        );
  }

  /// 新建书单，返回 id
  Future<String> createBooklist(
    String name, {
    List<String> books = const [],
  }) async {
    final id = const Uuid().v4();
    final now = _now();
    await db
        .into(db.booklists)
        .insert(
          BooklistsCompanion.insert(
            id: id,
            name: name.trim(),
            books: Value(encodeTags(books)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> renameBooklist(String id, String name) =>
      (db.update(db.booklists)..where((l) => l.id.equals(id))).write(
        BooklistsCompanion(name: Value(name.trim()), updatedAt: Value(_now())),
      );

  Future<void> deleteBooklist(String id) {
    final now = _now();
    return (db.update(db.booklists)..where((l) => l.id.equals(id))).write(
      BooklistsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  /// 把书（指纹）加进书单（已经在里面的不重复）
  Future<void> addToBooklist(String id, Iterable<String> fingerprints) =>
      _editBooklist(id, (list) => [...list, ...fingerprints]);

  Future<void> removeFromBooklist(String id, Iterable<String> fingerprints) {
    final drop = fingerprints.toSet();
    return _editBooklist(
      id,
      (list) => list.where((f) => !drop.contains(f)).toList(),
    );
  }

  Future<void> _editBooklist(
    String id,
    List<String> Function(List<String>) edit,
  ) => db.transaction(() async {
    final l = await (db.select(
      db.booklists,
    )..where((x) => x.id.equals(id))).getSingleOrNull();
    if (l == null) return;
    // 书单里可能有几千本书，不用 encodeTags（它限制 20 个）
    final next = <String>{...edit(decodeTags(l.books))}.toList();
    await (db.update(db.booklists)..where((x) => x.id.equals(id))).write(
      BooklistsCompanion(
        books: Value(jsonEncode(next)),
        updatedAt: Value(_now()),
      ),
    );
  });
}

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(ref.watch(appDatabaseProvider)),
);

final booklistsProvider = StreamProvider<List<Booklist>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchBooklists(),
);

/// 隐藏书单（还没设密码、没建时为 null）
final hiddenBooklistProvider = StreamProvider<Booklist?>(
  (ref) => ref.watch(libraryRepositoryProvider).watchHiddenBooklist(),
);

/// 隐藏书单里的书（书架上看不到的那些）
final hiddenShelfProvider = StreamProvider<List<ShelfItem>>(
  (ref) =>
      ref.watch(bookRepositoryProvider).watchShelf(scope: HiddenScope.hidden),
);

/// 本次在读：这次打开 App 以后打开过的书，按打开的先后从左往右排，
/// 最近打开的在最右边（再打开一次也挪到最右边）。只在内存里，App 彻底退出后清空。
class SessionReads extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void opened(String bookId) =>
      state = [...state.where((id) => id != bookId), bookId];
}

final sessionReadsProvider = NotifierProvider<SessionReads, List<String>>(
  SessionReads.new,
);

/// EPUB 自带的分类（dc:subject）换成标签：按 / ; , 拆开，去掉太长的，最多 5 个
List<String> tagsFromSubjects(List<String> subjects) {
  final out = <String>[];
  for (final s in subjects) {
    for (final part in s.split(RegExp(r'[/;,，；、|]'))) {
      final t = part.trim();
      if (t.isEmpty || t.length > 12) continue;
      if (!out.contains(t)) out.add(t);
    }
  }
  return out.take(5).toList();
}
