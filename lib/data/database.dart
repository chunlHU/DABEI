import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'device_id.dart';
import 'sync_triggers.dart';
import 'tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    Books,
    Chapters,
    TocCache,
    Progress,
    Notes,
    PurifyRules,
    ShelfGroups,
    Settings,
    Outbox,
    SyncMeta,
    Booklists,
    ReadingSessions,
    Marks,
    NoteLinks,
    PaperBooks,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {this.firstInstall = const {}});

  /// 新装 App、第一次建数据库时写进设置表的默认设置（键 → 值）。
  /// 只在建库时写：老用户升级不会走到这里，没改过的设置照旧按代码里的默认值，不会突然变样。
  final Map<String, String> firstInstall;

  /// 数据库文件名（在 App 私有目录里；从备份恢复时替换它）
  static const fileName = 'dabeidushu.sqlite';

  Future<void>? _closing;

  /// 关闭（可以重复调用，第二次等的是同一次关闭）：从备份恢复时先关掉再换文件
  Future<void> closeOnce() => _closing ??= close();

  /// 打开 App 私有目录下的数据库（Android: /data/data/<包名>/files，
  /// iOS: Library/Application Support，不会出现在"文件"App 里）。
  factory AppDatabase.open({Map<String, String> firstInstall = const {}}) =>
      AppDatabase(
        driftDatabase(
          name: 'dabeidushu',
          native: const DriftNativeOptions(
            databaseDirectory: getApplicationSupportDirectory,
          ),
        ),
        firstInstall: firstInstall,
      );

  /// 2：书的标签、书单、笔记的类别和颜色标签、书架摆放、阅读记录
  /// 3：阅读记录加上读过的进度（算阅读字数）；书脊视图去掉了，书架摆放表删掉
  /// 4：划线、波浪线、高亮
  /// 5：为以后的同步做准备：阅读记录的编号改成 UUID；每张用户数据表加 device_id（最后改的设备）
  /// 6：笔记之间的关联（双链）
  /// 7：划线对应的"划线"笔记
  /// 8：自己设的阅读状态、读完的纸质书
  @override
  int get schemaVersion => currentSchema;

  /// 现在的数据库版本（备份里的版本比它新时不能恢复）
  static const currentSchema = 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await batch(
        (b) => b.insertAll(settings, [
          for (final MapEntry(:key, :value) in firstInstall.entries)
            SettingsCompanion.insert(key: key, value: value),
        ]),
      );
    },
    // 已经装过的手机：只加新列、新表，书、进度、笔记都保留
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(books, books.tags);
        await m.addColumn(notes, notes.tags);
        await m.addColumn(notes, notes.color);
        await m.createTable(booklists);
        // 直接建成版本 3 的样子（已经带着 progress_delta）
        await m.createTable(readingSessions);
        await m.createIndex(readingSessionsStarted);
      } else if (from < 3) {
        await m.addColumn(readingSessions, readingSessions.progressDelta);
        await m.deleteTable('shelf_slots');
      }
      if (from < 4) {
        await m.createTable(marks);
        await m.createIndex(marksBook);
      }
      if (from < 5) {
        // 这次升级里新建的表已经是最新的样子（带 device_id、UUID 编号），不用再改
        final fresh = {
          if (from < 2) ...[
            booklists.actualTableName,
            readingSessions.actualTableName,
          ],
          if (from < 4) marks.actualTableName,
        };
        for (final (table, column)
            in <(TableInfo<Table, Object?>, GeneratedColumn<Object>)>[
              (books, books.deviceId),
              (notes, notes.deviceId),
              (purifyRules, purifyRules.deviceId),
              (shelfGroups, shelfGroups.deviceId),
              (booklists, booklists.deviceId),
              (marks, marks.deviceId),
            ]) {
          if (!fresh.contains(table.actualTableName)) {
            await m.addColumn(table, column);
          }
        }
        if (!fresh.contains(readingSessions.actualTableName)) {
          // 自增编号换成 UUID（记录本身不变）
          await m.alterTable(
            TableMigration(
              readingSessions,
              columnTransformer: {
                readingSessions.id: const CustomExpression<String>(uuidSql),
              },
              newColumns: [readingSessions.deviceId],
            ),
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS reading_sessions_started '
            'ON reading_sessions (started_at)',
          );
        }
        // 已有的记录都是这台手机上写的（note_links、paper_books 下面才建）
        final device = await ensureDeviceId(this);
        const later = {'note_links', 'paper_books'};
        for (final t in deviceTables.where((t) => !later.contains(t))) {
          await customStatement(
            'UPDATE $t SET device_id = ? WHERE device_id IS NULL',
            [device],
          );
        }
      }
      if (from < 6) {
        await m.createTable(noteLinks);
        await m.createIndex(noteLinksFrom);
        await m.createIndex(noteLinksTo);
      }
      // 划线对应的"划线"笔记；划线表是这次升级里新建的就已经带着这一列
      if (from >= 4 && from < 7) await m.addColumn(marks, marks.noteId);
      if (from < 8) {
        await m.addColumn(books, books.readState);
        await m.createTable(paperBooks);
      }
      if (from < 9) await m.addColumn(books, books.paperMeta);
      if (from < 10) await m.addColumn(books, books.kind);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await ensureDeviceId(this);
      await installDeviceTriggers(this);
      await installSyncTriggers(this);
    },
  );
}
