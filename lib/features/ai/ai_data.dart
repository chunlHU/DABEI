import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/book_repository.dart';
import '../../data/database.dart';
import '../../data/hidden_books.dart';
import '../../data/tags.dart';
import '../bookshelf/shelf_grouping.dart';
import 'ai_client.dart';
import 'ai_config.dart';
import 'ai_context.dart';

/// 一段对话的概要（切换对话时列出来）
class AiChatSession {
  const AiChatSession({
    required this.scope,
    required this.updated,
    required this.firstQuestion,
  });

  final String scope;
  final DateTime updated;

  /// 第一个问题（大备读书的对话用它当标题）
  final String firstQuestion;

  bool get isShelf => AiChatStore.isShelfScope(scope);
  String? get bookId => AiChatStore.bookIdOf(scope);
}

/// 聊天记录：每本书一份；大备读书（书房助手）可以有好几段对话，每段一份。
/// 存成 `ai/chats/<scope>.json`（不在数据库里，不进备份、不同步）。
class AiChatStore {
  AiChatStore(AppPaths paths) : dir = p.join(aiDir(paths), 'chats');

  final String dir;

  /// 每份记录最多留多少条（太多了也没用，还拖慢打开）
  static const maxMessages = 200;

  /// 书的记录：`book_<id>`；大备读书的对话：`shelf_<创建时间>`（0.9.4 之前只有一段，叫 `shelf`）
  static String bookScope(String bookId) => 'book_$bookId';
  static const shelfScope = 'shelf';

  /// 开始一段新的大备读书对话
  static String newShelfScope() =>
      'shelf_${DateTime.now().microsecondsSinceEpoch}';

  static bool isShelfScope(String scope) =>
      scope == shelfScope || scope.startsWith('shelf_');

  static String? bookIdOf(String scope) =>
      scope.startsWith('book_') ? scope.substring(5) : null;

  /// 存过的对话，最近聊过的在前（没有消息的不算）
  List<AiChatSession> sessions() {
    final d = Directory(dir);
    if (!d.existsSync()) return const [];
    final out = <AiChatSession>[];
    for (final f in d.listSync().whereType<File>()) {
      if (!f.path.endsWith('.json')) continue;
      final scope = p.basenameWithoutExtension(f.path);
      final messages = load(scope);
      if (messages.isEmpty) continue;
      out.add(
        AiChatSession(
          scope: scope,
          updated: f.lastModifiedSync(),
          firstQuestion:
              messages.where((m) => m.fromUser).firstOrNull?.content ?? '',
        ),
      );
    }
    return out..sort((a, b) => b.updated.compareTo(a.updated));
  }

  /// 上次聊的那段大备读书对话；还没有时开一段新的
  String latestShelfScope() =>
      sessions().where((s) => s.isShelf).firstOrNull?.scope ?? newShelfScope();

  File _file(String scope) => File(
    p.join(dir, '${scope.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_')}.json'),
  );

  List<AiMessage> load(String scope) {
    try {
      final f = _file(scope);
      if (!f.existsSync()) return const [];
      final list = jsonDecode(f.readAsStringSync()) as List;
      return [
        for (final m in list)
          if (m is Map) AiMessage.fromJson(m.cast<String, Object?>()),
      ];
    } catch (_) {
      return const [];
    }
  }

  void save(String scope, List<AiMessage> messages) {
    final keep = messages.length > maxMessages
        ? messages.sublist(messages.length - maxMessages)
        : messages;
    final f = _file(scope);
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp')
      ..writeAsStringSync(jsonEncode([for (final m in keep) m.toJson()]));
    tmp.renameSync(f.path);
  }

  void clear(String scope) {
    try {
      _file(scope).deleteSync();
    } on FileSystemException {
      // 本来就没有
    }
  }
}

/// 阅读外提问时的资料：书架上的书、书单、读完的纸质书、阅读记录、笔记。
Future<ShelfAskInfo> loadShelfAskInfo(
  AppDatabase db,
  List<ShelfItem> shelf, {
  required bool includeNotes,
  List<LibraryBookInfo> library = const [],
  DateTime? now,
}) async {
  final today = now ?? DateTime.now();
  final sessions = await db.select(db.readingSessions).get();
  final minutesByBook = <String, int>{};
  var totalMs = 0;
  final day0 = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(const Duration(days: 29));
  final byDay = <DateTime, int>{};
  for (final s in sessions) {
    totalMs += s.durationMs;
    minutesByBook.update(
      s.bookId,
      (v) => v + s.durationMs,
      ifAbsent: () => s.durationMs,
    );
    final t = DateTime.fromMillisecondsSinceEpoch(s.startedAt);
    final d = DateTime(t.year, t.month, t.day);
    if (!d.isBefore(day0)) {
      byDay.update(d, (v) => v + s.durationMs, ifAbsent: () => s.durationMs);
    }
  }

  // 隐藏书单里的书（不在 shelf 里）的笔记、隐藏书单本身都不给 AI
  final hidden = await hiddenFingerprints(db);
  final hiddenIds = hidden.isEmpty
      ? const <String>{}
      : {
          for (final b in await (db.select(
            db.books,
          )..where((b) => b.fingerprint.isIn(hidden))).get())
            b.id,
        };
  final notes = [
    for (final n
        in await (db.select(db.notes)
              ..where((n) => n.deletedAt.isNull())
              ..orderBy([(n) => OrderingTerm.desc(n.createdAt)]))
            .get())
      if (!hiddenIds.contains(n.bookId)) n,
  ];
  final titles = {for (final i in shelf) i.book.id: i.book.title};
  final noteCount = <String, int>{};
  for (final n in notes) {
    noteCount.update(n.bookId, (v) => v + 1, ifAbsent: () => 1);
  }

  final lists =
      await (db.select(db.booklists)
            ..where(
              (l) => l.deletedAt.isNull() & l.id.equals(hiddenBooklistId).not(),
            )
            ..orderBy([(l) => OrderingTerm.asc(l.sort)]))
          .get();
  final byFingerprint = {for (final i in shelf) i.book.fingerprint: i.book};
  final paper =
      await (db.select(db.paperBooks)
            ..where((b) => b.deletedAt.isNull())
            ..orderBy([(b) => OrderingTerm.desc(b.finishedAt)]))
          .get();

  return ShelfAskInfo(
    books: [
      for (final i in shelf)
        ShelfBookInfo(
          title: i.book.title,
          author: i.book.author,
          format: i.book.format,
          tags: decodeTags(i.book.tags),
          state: ReadState.of(i),
          percent: i.percent,
          lastRead: i.book.lastReadAt == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(i.book.lastReadAt!),
          added: DateTime.fromMillisecondsSinceEpoch(i.book.addedAt),
          minutes: (minutesByBook[i.book.id] ?? 0) ~/ 60000,
          notes: noteCount[i.book.id] ?? 0,
        ),
    ],
    booklists: {
      for (final l in lists)
        l.name: [
          for (final fp in decodeTags(l.books))
            if (byFingerprint[fp] case final b?) b.title,
        ],
    },
    paperBooks: [
      for (final b in paper)
        b.author == null || b.author!.isEmpty
            ? b.title
            : '${b.title}（${b.author}）',
    ],
    totalMinutes: totalMs ~/ 60000,
    recentDays: [
      for (final e
          in byDay.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
        if (e.value >= 60000) (e.key, e.value ~/ 60000),
    ],
    includeNotes: includeNotes,
    library: library,
    notes: [
      for (final n in notes)
        ShelfNoteInfo(
          book: titles[n.bookId],
          quote: includeNotes ? n.quote : null,
          body: includeNotes ? n.body : null,
          tags: includeNotes ? decodeTags(n.tags) : const [],
          created: DateTime.fromMillisecondsSinceEpoch(n.createdAt),
        ),
    ],
  );
}
