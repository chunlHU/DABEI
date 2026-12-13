import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_paths.dart';
import '../../data/book_repository.dart' show ReadingLocation;
import '../../data/database.dart';
import '../../data/device_id.dart';
import '../../data/providers.dart';
import '../../data/sync_triggers.dart';
import '../../data/tags.dart';
import 'sync_models.dart';

/// 其他设备的阅读进度（比本机新、位置不同）：打开这本书时提示"是否跳转"。
class RemoteProgress {
  const RemoteProgress({
    required this.location,
    required this.percent,
    required this.updatedAt,
  });

  final ReadingLocation location;
  final double percent;
  final int updatedAt;
}

/// 本机这一侧的同步：找出要上传的改动、把拉下来的改动按"新的覆盖旧的"合并进本机数据库。
///
/// 只同步元数据：书只传书名、作者、指纹、格式、大小、分组，不传文件、封面、正文；
/// 笔记传位置、框住的原文、文字内容和录音时长，不传录音文件；净化规则只传用户自己加的、
/// "这不是广告"和关掉的内置规则（自动识别的每台设备自己识别）。
class SyncStore {
  SyncStore(this.db, this.paths);

  final AppDatabase db;
  final AppPaths paths;

  static const _fullKey = 'sync.full';
  static const _remotePrefix = 'rp:';

  /// 同步的净化规则来源
  static const _syncedRuleSources = {'user', 'allow', 'builtin'};

  // ---------------- 同步状态 ----------------

  Future<String?> meta(String key) async => (await (db.select(
    db.syncMeta,
  )..where((m) => m.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setMeta(String key, String? value) => value == null
      ? (db.delete(db.syncMeta)..where((m) => m.key.equals(key))).go()
      : db
            .into(db.syncMeta)
            .insertOnConflictUpdate(
              SyncMetaCompanion.insert(key: key, value: value),
            );

  /// 这台设备的编号（App 自己生成的随机数，不是设备标识）
  Future<String> deviceId() => ensureDeviceId(db);

  /// 开始同步（打开同步时）：把本机已有的全部上传一次，之后只传改动。
  Future<void> start() => db.transaction(() async {
    await setMeta(syncTrackKey, '1');
    await setMeta(_fullKey, '1');
  });

  /// 停止同步：不再记录改动；本机的书和笔记都保留。
  Future<void> stop() => db.transaction(() async {
    await setMeta(syncTrackKey, null);
    await setMeta(_fullKey, null);
    await db.delete(db.outbox).go();
    await (db.delete(
      db.syncMeta,
    )..where((m) => m.key.like('$_remotePrefix%'))).go();
  });

  /// 待上传的条数（outbox 里的；第一次同步时是全部）
  Future<int> pendingCount() async {
    if (await meta(_fullKey) == '1') return -1;
    final c = db.outbox.seq.count();
    return (await (db.selectOnly(
          db.outbox,
        )..addColumns([c])).getSingle()).read(c) ??
        0;
  }

  // ---------------- 上传 ----------------

  /// 要上传的改动。上传成功后调用 [PendingPush.done] 清掉已上传的记录。
  Future<PendingPush> pending() async {
    final full = await meta(_fullKey) == '1';
    final maxSeq =
        await db
            .customSelect('SELECT max(seq) AS m FROM outbox')
            .map((r) => r.read<int?>('m'))
            .getSingle() ??
        0;
    final ids = <String, Set<String>>{};
    if (!full) {
      final rows = await (db.select(
        db.outbox,
      )..where((o) => o.seq.isSmallerOrEqualValue(maxSeq))).get();
      for (final r in rows) {
        (ids[r.entity] ??= {}).add(r.entityId);
      }
    }
    final out = await _collect(full ? null : ids);
    return PendingPush(out, () async {
      await (db.delete(
        db.outbox,
      )..where((o) => o.seq.isSmallerOrEqualValue(maxSeq))).go();
      if (full) await setMeta(_fullKey, null);
    });
  }

  /// 本机的全部数据（含删除记录），做云端快照用：别的设备读这一份就不用从第一批改动读起。
  Future<List<SyncChange>> snapshot() => _collect(null);

  /// [ids] 为 null 时取全部，否则只取列出的那些
  Future<List<SyncChange>> _collect(Map<String, Set<String>>? ids) async {
    final full = ids == null;
    bool want(String entity) => full || ids.containsKey(entity);
    Set<String>? only(String entity) => full ? null : ids[entity];

    final books = await db.select(db.books).get();
    final fp = {for (final b in books) b.id: b.fingerprint};
    final device = await deviceId();
    final out = <SyncChange>[];

    if (want(SyncEntity.shelfGroup)) {
      final q = db.select(db.shelfGroups);
      final o = only(SyncEntity.shelfGroup);
      if (o != null) q.where((g) => g.id.isIn(o));
      for (final g in await q.get()) {
        out.add(
          SyncChange(
            entity: SyncEntity.shelfGroup,
            key: g.id,
            updatedAt: g.updatedAt,
            deleted: g.deletedAt != null,
            data: {'name': g.name, 'sort': g.sort},
          ),
        );
      }
    }
    if (want(SyncEntity.book)) {
      final o = only(SyncEntity.book);
      for (final b in books) {
        if (o != null && !o.contains(b.id)) continue;
        final deleted = b.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.book,
            key: b.fingerprint,
            updatedAt: b.updatedAt,
            deleted: deleted,
            data: deleted
                ? {'fingerprint': b.fingerprint}
                : {
                    'fingerprint': b.fingerprint,
                    'format': b.format,
                    'title': b.title,
                    'author': b.author,
                    'fileSize': b.fileSize,
                    'groupId': b.groupId,
                    'addedAt': b.addedAt,
                    'tags': decodeTags(b.tags),
                    'readState': b.readState,
                    'paperMeta': b.paperMeta,
                    'kind': b.kind,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.progress)) {
      final q = db.select(db.progress);
      final o = only(SyncEntity.progress);
      if (o != null) q.where((p) => p.bookId.isIn(o));
      for (final p in await q.get()) {
        final key = fp[p.bookId];
        if (key == null) continue;
        out.add(
          SyncChange(
            entity: SyncEntity.progress,
            key: key,
            updatedAt: p.updatedAt,
            data: {
              'locator': p.locator,
              'percent': p.percent.clamp(0.0, 1.0),
              'device': device,
            },
          ),
        );
      }
    }
    if (want(SyncEntity.note)) {
      final q = db.select(db.notes);
      final o = only(SyncEntity.note);
      if (o != null) q.where((n) => n.id.isIn(o));
      for (final n in await q.get()) {
        final book = fp[n.bookId];
        if (book == null) continue;
        final deleted = n.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.note,
            key: n.id,
            updatedAt: n.updatedAt,
            deleted: deleted,
            data: deleted
                ? {'bookFingerprint': book}
                : {
                    'bookFingerprint': book,
                    'kind': n.kind,
                    'locator': n.locator,
                    'quote': n.quote,
                    'body': n.body,
                    'audioMs': n.audioMs,
                    'createdAt': n.createdAt,
                    'tags': decodeTags(n.tags),
                    'color': n.color,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.mark)) {
      final q = db.select(db.marks);
      final o = only(SyncEntity.mark);
      if (o != null) q.where((m) => m.id.isIn(o));
      for (final m in await q.get()) {
        final book = fp[m.bookId];
        if (book == null) continue;
        final deleted = m.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.mark,
            key: m.id,
            updatedAt: m.updatedAt,
            deleted: deleted,
            data: deleted
                ? {'bookFingerprint': book}
                : {
                    'bookFingerprint': book,
                    'locator': m.locator,
                    'style': m.style,
                    'color': m.color,
                    'createdAt': m.createdAt,
                    'noteId': m.noteId,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.noteLink)) {
      final q = db.select(db.noteLinks);
      final o = only(SyncEntity.noteLink);
      if (o != null) q.where((l) => l.id.isIn(o));
      for (final l in await q.get()) {
        final deleted = l.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.noteLink,
            key: l.id,
            updatedAt: l.updatedAt,
            deleted: deleted,
            data: deleted
                ? const {}
                : {
                    'fromNote': l.fromNote,
                    'toNote': l.toNote,
                    'createdAt': l.createdAt,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.booklist)) {
      final q = db.select(db.booklists);
      final o = only(SyncEntity.booklist);
      if (o != null) q.where((l) => l.id.isIn(o));
      for (final l in await q.get()) {
        final deleted = l.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.booklist,
            key: l.id,
            updatedAt: l.updatedAt,
            deleted: deleted,
            data: deleted
                ? const {}
                : {
                    'name': l.name,
                    'books': decodeTags(l.books),
                    'sort': l.sort,
                    'createdAt': l.createdAt,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.paperBook)) {
      final q = db.select(db.paperBooks);
      final o = only(SyncEntity.paperBook);
      if (o != null) q.where((p) => p.id.isIn(o));
      for (final p in await q.get()) {
        final deleted = p.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.paperBook,
            key: p.id,
            updatedAt: p.updatedAt,
            deleted: deleted,
            data: deleted
                ? const {}
                : {
                    'title': p.title,
                    'author': p.author,
                    'finishedAt': p.finishedAt,
                    'createdAt': p.createdAt,
                  },
          ),
        );
      }
    }
    if (want(SyncEntity.purifyRule)) {
      final q = db.select(db.purifyRules)
        ..where((r) => r.source.isIn(_syncedRuleSources));
      final o = only(SyncEntity.purifyRule);
      if (o != null) q.where((r) => r.id.isIn(o));
      for (final r in await q.get()) {
        final book = r.bookId == null ? null : fp[r.bookId];
        if (r.scope == 'book' && book == null) continue;
        final deleted = r.deletedAt != null;
        out.add(
          SyncChange(
            entity: SyncEntity.purifyRule,
            key: r.id,
            updatedAt: r.updatedAt,
            deleted: deleted,
            data: deleted
                ? const {}
                : {
                    'pattern': r.pattern,
                    'isRegex': r.isRegex,
                    'scope': r.scope,
                    'bookFingerprint': r.scope == 'book' ? book : null,
                    'enabled': r.enabled,
                    'source': r.source,
                  },
          ),
        );
      }
    }
    return out;
  }

  // ---------------- 合并拉下来的改动 ----------------

  /// 把其他设备的改动合并进本机（新的覆盖旧的），同一个事务里写入 [cursors]（各设备读到了哪一批）。
  /// 返回实际改了几条。
  Future<int> apply(
    List<SyncChange> changes, {
    Map<String, String> cursors = const {},
  }) async {
    final sorted = [...changes]
      ..sort(
        (a, b) => SyncEntity.order
            .indexOf(a.entity)
            .compareTo(SyncEntity.order.indexOf(b.entity)),
      );
    final filesToDelete = <String>[];
    final applied = await db.transaction(() async {
      final track = await meta(syncTrackKey);
      // 应用期间不记录改动（不再传回去）
      await setMeta(syncTrackKey, null);
      var n = 0;
      for (final c in sorted) {
        try {
          final changed = await switch (c.entity) {
            SyncEntity.shelfGroup => _group(c),
            SyncEntity.booklist => _booklist(c),
            SyncEntity.book => _book(c, filesToDelete),
            SyncEntity.progress => _progress(c),
            SyncEntity.note => _note(c, filesToDelete),
            SyncEntity.mark => _mark(c),
            SyncEntity.noteLink => _noteLink(c),
            SyncEntity.purifyRule => _rule(c),
            SyncEntity.paperBook => _paperBook(c),
            _ => Future.value(false),
          };
          if (changed) n++;
        } on _BadData {
          // 内容不完整的跳过（不影响其他的）
        }
      }
      for (final e in cursors.entries) {
        await setMeta(e.key, e.value);
      }
      await setMeta(syncTrackKey, track);
      return n;
    });
    // 事务提交后再删文件（回滚时文件还在）
    for (final rel in filesToDelete) {
      final f = File(paths.abs(rel));
      if (f.existsSync()) f.deleteSync();
    }
    return applied;
  }

  Future<Book?> _bookByFingerprint(Object? fp) => fp is! String
      ? Future.value()
      : (db.select(
          db.books,
        )..where((b) => b.fingerprint.equals(fp))).getSingleOrNull();

  Future<bool> _group(SyncChange c) async {
    final local = await (db.select(
      db.shelfGroups,
    )..where((g) => g.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (local == null && c.deleted) return false;
    await db
        .into(db.shelfGroups)
        .insertOnConflictUpdate(
          ShelfGroupsCompanion.insert(
            id: c.key,
            name: c.deleted ? local!.name : _str(c, 'name'),
            sort: c.deleted ? local!.sort : _int(c, 'sort'),
            updatedAt: c.updatedAt,
            deletedAt: Value(c.deleted ? c.updatedAt : null),
          ),
        );
    return true;
  }

  /// 书：按指纹找本机的书。本机没有的加到书架上（"本机未导入"）；
  /// 其他设备删掉的，本机也从书架删掉，导入的文件一起删（原来手机里那份不受影响）。
  Future<bool> _book(SyncChange c, List<String> filesToDelete) async {
    final local = await _bookByFingerprint(c.key);
    if (local == null) {
      if (c.deleted) return false;
      final format = _str(c, 'format');
      if (!const {'txt', 'epub', 'pdf'}.contains(format)) {
        throw const _BadData();
      }
      await db
          .into(db.books)
          .insert(
            BooksCompanion.insert(
              id: const Uuid().v4(),
              fingerprint: c.key,
              format: format,
              title: _str(c, 'title'),
              author: Value(_strOrNull(c, 'author')),
              fileSize: _int(c, 'fileSize'),
              groupId: Value(_strOrNull(c, 'groupId')),
              tags: Value(encodeTags(tagsFromSync(c.data['tags']) ?? const [])),
              readState: Value(_readState(c)),
              paperMeta: Value(_strOrNull(c, 'paperMeta')),
              kind: Value(_kind(c)),
              addedAt: _int(c, 'addedAt'),
              updatedAt: c.updatedAt,
            ),
          );
      return true;
    }
    if (local.updatedAt >= c.updatedAt) return false;
    final update = (db.update(db.books)..where((b) => b.id.equals(local.id)));
    if (c.deleted) {
      filesToDelete.addAll([?local.filePath, ?local.coverPath]);
      await update.write(
        BooksCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
          filePath: const Value(null),
          coverPath: const Value(null),
        ),
      );
    } else {
      await update.write(
        BooksCompanion(
          title: Value(_str(c, 'title')),
          author: Value(_strOrNull(c, 'author')),
          groupId: Value(_strOrNull(c, 'groupId')),
          // 旧版 App 传来的没有标签：本机的标签不动
          tags: switch (tagsFromSync(c.data['tags'])) {
            final t? => Value(encodeTags(t)),
            null => const Value.absent(),
          },
          // 旧版 App 传来的没有阅读状态：本机的不动
          readState: c.data.containsKey('readState')
              ? Value(_readState(c))
              : const Value.absent(),
          // 旧版 App 传来的没有文献信息：本机的不动
          paperMeta: c.data.containsKey('paperMeta')
              ? Value(_strOrNull(c, 'paperMeta'))
              : const Value.absent(),
          // 旧版 App 传来的没有资源类型、新版传来本机不认识的类型：本机的不动
          kind: !c.data.containsKey('kind')
              ? const Value.absent()
              : c.data['kind'] == null
              ? const Value(null)
              : switch (_kind(c)) {
                  final k? => Value(k),
                  null => const Value.absent(),
                },
          deletedAt: const Value(null),
          updatedAt: Value(c.updatedAt),
        ),
      );
    }
    return true;
  }

  /// 进度：本机没读过的直接用；本机读过、云端的更新并且位置不同的，先记下来，打开书时提示是否跳转。
  Future<bool> _progress(SyncChange c) async {
    final book = await _bookByFingerprint(c.key);
    if (book == null) return false;
    final locator = _str(c, 'locator');
    final percent = (c.data['percent'] as num?)?.toDouble() ?? 0;
    if (ReadingLocation.fromJson(_json(locator)) == null) {
      throw const _BadData();
    }
    final local = await (db.select(
      db.progress,
    )..where((p) => p.bookId.equals(book.id))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    // 书架上按最近阅读排序：其他设备读过也算
    if ((book.lastReadAt ?? 0) < c.updatedAt) {
      await (db.update(db.books)..where((b) => b.id.equals(book.id))).write(
        BooksCompanion(lastReadAt: Value(c.updatedAt)),
      );
    }
    if (local == null) {
      await db
          .into(db.progress)
          .insert(
            ProgressCompanion.insert(
              bookId: book.id,
              locator: locator,
              percent: percent,
              updatedAt: c.updatedAt,
              deviceId: Value(_strOrNull(c, 'device')),
            ),
          );
      return true;
    }
    if (local.locator == locator) return false;
    await setMeta(
      '$_remotePrefix${book.id}',
      jsonEncode({'l': locator, 'p': percent, 't': c.updatedAt}),
    );
    return true;
  }

  /// 笔记：按 uuid 对应；录音文件只在录音的手机上，本机已有的录音保留。
  Future<bool> _note(SyncChange c, List<String> filesToDelete) async {
    final local = await (db.select(
      db.notes,
    )..where((n) => n.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      if (local.audioPath != null) filesToDelete.add(local.audioPath!);
      await (db.update(db.notes)..where((n) => n.id.equals(c.key))).write(
        NotesCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
          audioPath: const Value(null),
        ),
      );
      return true;
    }
    final book = await _bookByFingerprint(c.data['bookFingerprint']);
    if (book == null) return false;
    final kind = _str(c, 'kind');
    if (kind != 'text' && kind != 'voice') throw const _BadData();
    await db
        .into(db.notes)
        .insertOnConflictUpdate(
          NotesCompanion.insert(
            id: c.key,
            bookId: book.id,
            kind: kind,
            locator: _str(c, 'locator'),
            quote: _str(c, 'quote'),
            body: Value(_strOrNull(c, 'body')),
            audioPath: Value(local?.audioPath),
            audioMs: Value(_intOrNull(c, 'audioMs')),
            tags: Value(switch (tagsFromSync(c.data['tags'])) {
              final t? => encodeTags(t),
              null => local?.tags ?? '[]',
            }),
            color: Value(
              c.data.containsKey('color')
                  ? _strOrNull(c, 'color')
                  : local?.color,
            ),
            createdAt: _int(c, 'createdAt'),
            updatedAt: c.updatedAt,
          ),
        );
    return true;
  }

  /// 划线、波浪线、高亮、PDF 的涂鸦和白板（都是 ink）：按 uuid 对应
  Future<bool> _mark(SyncChange c) async {
    final local = await (db.select(
      db.marks,
    )..where((m) => m.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      await (db.update(db.marks)..where((m) => m.id.equals(c.key))).write(
        MarksCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
        ),
      );
      return true;
    }
    final book = await _bookByFingerprint(c.data['bookFingerprint']);
    if (book == null) return false;
    final style = _str(c, 'style');
    if (!const {
      'line',
      'wave',
      'highlight',
      'ink',
      'bookmark',
    }.contains(style)) {
      throw const _BadData();
    }
    await db
        .into(db.marks)
        .insertOnConflictUpdate(
          MarksCompanion.insert(
            id: c.key,
            bookId: book.id,
            locator: _str(c, 'locator'),
            style: style,
            color: _str(c, 'color'),
            createdAt: _int(c, 'createdAt'),
            updatedAt: c.updatedAt,
            // 对应的"划线"笔记；旧版 App 不传
            noteId: Value(
              c.data['noteId'] is String ? c.data['noteId'] as String : null,
            ),
          ),
        );
    return true;
  }

  /// 笔记之间的关联：按 uuid 对应（两头的笔记也是 uuid，各台设备一样）
  Future<bool> _noteLink(SyncChange c) async {
    final local = await (db.select(
      db.noteLinks,
    )..where((l) => l.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      await (db.update(db.noteLinks)..where((l) => l.id.equals(c.key))).write(
        NoteLinksCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
        ),
      );
      return true;
    }
    await db
        .into(db.noteLinks)
        .insertOnConflictUpdate(
          NoteLinksCompanion.insert(
            id: c.key,
            fromNote: _str(c, 'fromNote'),
            toNote: _str(c, 'toNote'),
            createdAt: _int(c, 'createdAt'),
            updatedAt: c.updatedAt,
          ),
        );
    return true;
  }

  /// 自己设的阅读状态；认不出的当成没设
  static String? _readState(SyncChange c) => switch (c.data['readState']) {
    final String s when const {'reading', 'unread', 'done'}.contains(s) => s,
    _ => null,
  };

  /// 资源类型：只认识的几种，别的当成没设（按格式算）
  static String? _kind(SyncChange c) => switch (c.data['kind']) {
    final String s when const {'book', 'paper'}.contains(s) => s,
    _ => null,
  };

  /// 读完的纸质书：按 uuid 对应
  Future<bool> _paperBook(SyncChange c) async {
    final local = await (db.select(
      db.paperBooks,
    )..where((p) => p.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      await (db.update(db.paperBooks)..where((p) => p.id.equals(c.key))).write(
        PaperBooksCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
        ),
      );
      return true;
    }
    await db
        .into(db.paperBooks)
        .insertOnConflictUpdate(
          PaperBooksCompanion.insert(
            id: c.key,
            title: _str(c, 'title'),
            author: Value(_strOrNull(c, 'author')),
            finishedAt: _int(c, 'finishedAt'),
            createdAt: _int(c, 'createdAt'),
            updatedAt: c.updatedAt,
            deletedAt: const Value(null),
          ),
        );
    return true;
  }

  /// 书单：按 uuid 对应；里面的书是指纹，本机没有的书先记着（以后导入了自动出现在书单里）。
  Future<bool> _booklist(SyncChange c) async {
    final local = await (db.select(
      db.booklists,
    )..where((l) => l.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      await (db.update(db.booklists)..where((l) => l.id.equals(c.key))).write(
        BooklistsCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
        ),
      );
      return true;
    }
    await db
        .into(db.booklists)
        .insertOnConflictUpdate(
          BooklistsCompanion.insert(
            id: c.key,
            name: _str(c, 'name'),
            books: Value(encodeTags(tagsFromSync(c.data['books']) ?? const [])),
            sort: Value(_intOrNull(c, 'sort') ?? 0),
            createdAt: _int(c, 'createdAt'),
            updatedAt: c.updatedAt,
            deletedAt: const Value(null),
          ),
        );
    return true;
  }

  Future<bool> _rule(SyncChange c) async {
    final local = await (db.select(
      db.purifyRules,
    )..where((r) => r.id.equals(c.key))).getSingleOrNull();
    if (local != null && local.updatedAt >= c.updatedAt) return false;
    if (c.deleted) {
      if (local == null) return false;
      await (db.update(db.purifyRules)..where((r) => r.id.equals(c.key))).write(
        PurifyRulesCompanion(
          deletedAt: Value(local.deletedAt ?? c.updatedAt),
          updatedAt: Value(c.updatedAt),
        ),
      );
      return true;
    }
    final source = _str(c, 'source');
    final scope = _str(c, 'scope');
    if (!_syncedRuleSources.contains(source) ||
        (scope != 'global' && scope != 'book')) {
      throw const _BadData();
    }
    String? bookId;
    if (scope == 'book') {
      bookId = (await _bookByFingerprint(c.data['bookFingerprint']))?.id;
      if (bookId == null) return false;
    }
    await db
        .into(db.purifyRules)
        .insertOnConflictUpdate(
          PurifyRulesCompanion.insert(
            id: c.key,
            pattern: _str(c, 'pattern'),
            isRegex: c.data['isRegex'] == true,
            scope: scope,
            bookId: Value(bookId),
            enabled: Value(c.data['enabled'] != false),
            source: source,
            updatedAt: c.updatedAt,
            deletedAt: const Value(null),
          ),
        );
    return true;
  }

  // ---------------- 其他设备的进度 ----------------

  /// 这本书有没有待提示的其他设备进度（实时更新）
  Stream<RemoteProgress?> watchRemoteProgress(String bookId) =>
      (db.select(db.syncMeta)
            ..where((m) => m.key.equals('$_remotePrefix$bookId')))
          .watchSingleOrNull()
          .map((row) => row == null ? null : _remote(row.value));

  Future<void> clearRemoteProgress(String bookId) =>
      setMeta('$_remotePrefix$bookId', null);

  static RemoteProgress? _remote(String json) {
    final m = _json(json);
    final l = m['l'];
    final loc = l is String ? ReadingLocation.fromJson(_json(l)) : null;
    if (loc == null) return null;
    return RemoteProgress(
      location: loc,
      percent: (m['p'] as num?)?.toDouble() ?? 0,
      updatedAt: (m['t'] as num?)?.toInt() ?? 0,
    );
  }

  // ---------------- 工具 ----------------

  static Map<String, dynamic> _json(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : const {};
    } on FormatException {
      return const {};
    }
  }

  static String _str(SyncChange c, String k) {
    final v = c.data[k];
    if (v is! String) throw const _BadData();
    return v;
  }

  static String? _strOrNull(SyncChange c, String k) {
    final v = c.data[k];
    return v is String ? v : null;
  }

  static int _int(SyncChange c, String k) {
    final v = c.data[k];
    if (v is! num) throw const _BadData();
    return v.toInt();
  }

  static int? _intOrNull(SyncChange c, String k) {
    final v = c.data[k];
    return v is num ? v.toInt() : null;
  }
}

/// 要上传的改动
class PendingPush {
  PendingPush(this.changes, this.done);

  final List<SyncChange> changes;

  /// 全部上传成功后调用
  final Future<void> Function() done;
}

class _BadData implements Exception {
  const _BadData();
}

final syncStoreProvider = Provider<SyncStore>(
  (ref) =>
      SyncStore(ref.watch(appDatabaseProvider), ref.watch(appPathsProvider)),
);
