import 'dart:io';

import 'package:dabeidushu/data/database.dart';
import 'package:dabeidushu/data/device_id.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// 已经装过旧版的手机升级后：书、进度、笔记都在，新列有默认值，新表能用。
void main() {
  test('数据库从版本 1 升级到 3，原有数据保留', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('dabei_mig_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    // 版本 1 的表（只建用得到的几张，和当时的结构一样）：打开数据库时先建好，drift 看到版本 1 就会升级
    const v1 = '$_v1Schema$_v1Data\n      PRAGMA user_version = 1;';
    final db = AppDatabase(
      NativeDatabase(file, setup: (raw) => raw.execute(v1)),
    );
    addTearDown(db.close);
    final book = await db.select(db.books).getSingle();
    expect(book.title, '星海');
    expect(book.tags, '[]');
    final note = await db.select(db.notes).getSingle();
    expect(note.body, '想法');
    expect(note.tags, '[]');
    expect(note.color, isNull);
    await db
        .into(db.booklists)
        .insert(
          BooklistsCompanion.insert(
            id: 'l1',
            name: '想读',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.readingSessions)
        .insert(
          ReadingSessionsCompanion.insert(
            bookId: 'b1',
            startedAt: 1,
            durationMs: 60000,
          ),
        );
    expect(await db.select(db.booklists).get(), hasLength(1));
    expect(await db.select(db.readingSessions).get(), hasLength(1));
  });

  test('数据库从版本 2 升级到 3：阅读记录加上进度列（默认 0），书架摆放表删掉', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('dabei_mig2_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    const v2 =
        '$_v1Schema$_v1Data'
        """
      ALTER TABLE books ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN color TEXT;
      CREATE TABLE booklists (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
        books TEXT NOT NULL DEFAULT '[]', sort INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE shelf_slots (book_id TEXT NOT NULL, group_key TEXT NOT NULL,
        slot INTEGER NOT NULL, PRIMARY KEY (book_id, group_key));
      CREATE TABLE reading_sessions (id INTEGER PRIMARY KEY AUTOINCREMENT,
        book_id TEXT NOT NULL, started_at INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
        listening INTEGER NOT NULL DEFAULT 0 CHECK (listening IN (0, 1)));
      CREATE INDEX reading_sessions_started ON reading_sessions (started_at);
      INSERT INTO reading_sessions (book_id, started_at, duration_ms) VALUES ('b1', 1, 60000);
      INSERT INTO shelf_slots VALUES ('b1', 'tag:科幻', 2);
      PRAGMA user_version = 2;
    """;
    final db = AppDatabase(
      NativeDatabase(file, setup: (raw) => raw.execute(v2)),
    );
    addTearDown(db.close);
    final session = await db.select(db.readingSessions).getSingle();
    expect(session.durationMs, 60000);
    expect(session.progressDelta, 0);
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'shelf_slots'",
        )
        .get();
    expect(tables, isEmpty);
    expect((await db.select(db.books).getSingle()).title, '星海');
    // 一路升到最新：划线表也建好了
    expect(await db.select(db.marks).get(), isEmpty);
  });

  test('数据库从版本 3 升级到 4：新建划线表，能存能查', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('dabei_mig3_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    const v3 =
        '$_v1Schema$_v1Data'
        """
      ALTER TABLE books ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN color TEXT;
      CREATE TABLE booklists (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
        books TEXT NOT NULL DEFAULT '[]', sort INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE reading_sessions (id INTEGER PRIMARY KEY AUTOINCREMENT,
        book_id TEXT NOT NULL, started_at INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
        listening INTEGER NOT NULL DEFAULT 0 CHECK (listening IN (0, 1)),
        progress_delta REAL NOT NULL DEFAULT 0);
      CREATE INDEX reading_sessions_started ON reading_sessions (started_at);
      PRAGMA user_version = 3;
    """;
    final db = AppDatabase(
      NativeDatabase(file, setup: (raw) => raw.execute(v3)),
    );
    addTearDown(db.close);
    await db
        .into(db.marks)
        .insert(
          MarksCompanion.insert(
            id: 'm1',
            bookId: 'b1',
            locator: '{}',
            style: 'highlight',
            color: 'yellow',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    final m = await db.select(db.marks).getSingle();
    expect((m.style, m.color, m.deletedAt), ('highlight', 'yellow', null));
    expect((await db.select(db.notes).getSingle()).body, '想法');
  });

  test('数据库从版本 4 升级到 5：阅读记录换成 UUID 编号、记录不丢；原有数据都标上这台设备；之后的改动自动标上', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('dabei_mig4_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');
    const v4 =
        '$_v1Schema$_v1Data'
        """
      ALTER TABLE books ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN tags TEXT NOT NULL DEFAULT '[]';
      ALTER TABLE notes ADD COLUMN color TEXT;
      CREATE TABLE booklists (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL,
        books TEXT NOT NULL DEFAULT '[]', sort INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE reading_sessions (id INTEGER PRIMARY KEY AUTOINCREMENT,
        book_id TEXT NOT NULL, started_at INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
        listening INTEGER NOT NULL DEFAULT 0 CHECK (listening IN (0, 1)),
        progress_delta REAL NOT NULL DEFAULT 0);
      CREATE INDEX reading_sessions_started ON reading_sessions (started_at);
      CREATE TABLE marks (id TEXT NOT NULL PRIMARY KEY, book_id TEXT NOT NULL, locator TEXT NOT NULL,
        style TEXT NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE INDEX marks_book ON marks (book_id);
      INSERT INTO reading_sessions (book_id, started_at, duration_ms, progress_delta)
        VALUES ('b1', 1, 60000, 0.01), ('b1', 2, 30000, 0.02);
      INSERT INTO marks VALUES ('m1', 'b1', '{}', 'line', 'red', 1, 1, NULL);
      PRAGMA user_version = 4;
    """;
    final db = AppDatabase(
      NativeDatabase(file, setup: (raw) => raw.execute(v4)),
    );
    addTearDown(db.close);
    final sessions = await db.select(db.readingSessions).get();
    expect(sessions, hasLength(2));
    expect(sessions.map((x) => x.durationMs).toSet(), {60000, 30000});
    for (final x in sessions) {
      expect(
        x.id,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
    }
    expect(sessions[0].id, isNot(sessions[1].id));
    // 原有的书、笔记、划线、阅读记录都标上了这台设备
    final device = await ensureDeviceId(db);
    expect((await db.select(db.books).getSingle()).deviceId, device);
    expect((await db.select(db.notes).getSingle()).deviceId, device);
    expect((await db.select(db.marks).getSingle()).deviceId, device);
    expect(sessions.every((x) => x.deviceId == device), isTrue);
    // 新增的阅读记录自动有 UUID 和设备编号
    await db
        .into(db.readingSessions)
        .insert(
          ReadingSessionsCompanion.insert(
            bookId: 'b1',
            startedAt: 3,
            durationMs: 1000,
          ),
        );
    final added = await (db.select(
      db.readingSessions,
    )..where((x) => x.startedAt.equals(3))).getSingle();
    expect(added.id, hasLength(36));
    expect(added.deviceId, device);
    // 一路升到 6：笔记关联表也建好了
    expect(await db.select(db.noteLinks).get(), isEmpty);
    // 升到 7：划线多了对应笔记一列，原来的划线是空的
    expect((await db.select(db.marks).getSingle()).noteId, isNull);
    // 升到 8：书多了自己设的阅读状态（原来的都是空，按进度算），纸质书表建好了
    expect(
      (await db.select(db.books).get()).every((b) => b.readState == null),
      isTrue,
    );
    expect(await db.select(db.paperBooks).get(), isEmpty);
    // 升到 9：书多了文献信息一列（原来的都是空）
    expect(
      (await db.select(db.books).get()).every((b) => b.paperMeta == null),
      isTrue,
    );
    // 升到 10：书多了资源类型一列（原来的都是空，按格式推断）
    expect(
      (await db.select(db.books).get()).every((b) => b.kind == null),
      isTrue,
    );
    // 升级后索引还在
    final idx = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'reading_sessions_started'",
        )
        .get();
    expect(idx, hasLength(1));
  });

  test('设备编号：新增、修改时自动填；同步写入别的设备的改动时保留那台设备', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final me = await ensureDeviceId(db);
    expect(await ensureDeviceId(db), me, reason: '只生成一次');
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            id: 'n1',
            bookId: 'b1',
            kind: 'text',
            locator: '{}',
            quote: 'q',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    Future<String?> deviceOfNote() async =>
        (await db.select(db.notes).getSingle()).deviceId;
    expect(await deviceOfNote(), me);
    // 别的设备的改动（同步写入时带上那台设备的编号）
    await (db.update(db.notes)..where((n) => n.id.equals('n1'))).write(
      const NotesCompanion(
        body: Value('远端'),
        deviceId: Value('other'),
        updatedAt: Value(2),
      ),
    );
    expect(await deviceOfNote(), 'other');
    // 本机再改：换回这台设备
    await (db.update(db.notes)..where((n) => n.id.equals('n1'))).write(
      const NotesCompanion(body: Value('本机'), updatedAt: Value(3)),
    );
    expect(await deviceOfNote(), me);
  });
}

/// 版本 1 的表（只建用得到的几张，和当时的结构一样）
const _v1Schema = '''
      CREATE TABLE books (id TEXT NOT NULL PRIMARY KEY, fingerprint TEXT NOT NULL UNIQUE,
        format TEXT NOT NULL, title TEXT NOT NULL, author TEXT, cover_path TEXT, file_path TEXT,
        file_size INTEGER NOT NULL, encoding TEXT, chapter_rule TEXT, group_id TEXT,
        added_at INTEGER NOT NULL, last_read_at INTEGER, updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE chapters (book_id TEXT NOT NULL, idx INTEGER NOT NULL, title TEXT NOT NULL,
        level INTEGER NOT NULL, start_byte INTEGER NOT NULL, end_byte INTEGER NOT NULL, PRIMARY KEY (book_id, idx));
      CREATE TABLE toc_cache (book_id TEXT NOT NULL PRIMARY KEY, json TEXT NOT NULL);
      CREATE TABLE progress (book_id TEXT NOT NULL PRIMARY KEY, locator TEXT NOT NULL, percent REAL NOT NULL,
        updated_at INTEGER NOT NULL, device_id TEXT);
      CREATE TABLE notes (id TEXT NOT NULL PRIMARY KEY, book_id TEXT NOT NULL, kind TEXT NOT NULL,
        locator TEXT NOT NULL, quote TEXT NOT NULL, body TEXT, audio_path TEXT, audio_ms INTEGER,
        created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE purify_rules (id TEXT NOT NULL PRIMARY KEY, pattern TEXT NOT NULL, is_regex INTEGER NOT NULL,
        scope TEXT NOT NULL, book_id TEXT, enabled INTEGER NOT NULL DEFAULT 1, source TEXT NOT NULL,
        updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE shelf_groups (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, sort INTEGER NOT NULL,
        updated_at INTEGER NOT NULL, deleted_at INTEGER);
      CREATE TABLE settings ("key" TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE outbox (seq INTEGER PRIMARY KEY AUTOINCREMENT, entity TEXT NOT NULL, entity_id TEXT NOT NULL,
        op TEXT NOT NULL, payload TEXT NOT NULL, created_at INTEGER NOT NULL);
      CREATE TABLE sync_meta ("key" TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
    
''';

const _v1Data = '''
      INSERT INTO books (id, fingerprint, format, title, file_size, added_at, updated_at)
        VALUES ('b1', 'fp1', 'txt', '星海', 100, 1, 1);
      INSERT INTO notes (id, book_id, kind, locator, quote, body, created_at, updated_at)
        VALUES ('n1', 'b1', 'text', '{}', '原文', '想法', 1, 1);
''';
