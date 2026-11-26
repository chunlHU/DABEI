import 'database.dart';

/// 记录本机改动：要同步的表一有新增或修改，就在 outbox 里记一笔"这条要上传"。
///
/// 用数据库触发器做，所有写入的地方（导入、阅读进度、笔记、净化规则……）自动生效，不用每处都改。
/// - 只在开着同步时记（sync_meta 里 `sync.track` = '1'）；没登录时不记，outbox 不会越积越多
/// - 改动 = `updated_at` 变了；只改本机用的字段（打开时间、文件路径、编码）不算
/// - 同一条记录只留一行（新的替换旧的，序号变大），上传时读这条记录现在的样子
/// - 应用从服务器拉下来的改动时把 `sync.track` 临时关掉，不会再传回去
const syncTrackKey = 'sync.track';

/// 表名 → （同步时的数据类型、主键列）
const _tracked = {
  'books': ('book', 'id'),
  'progress': ('progress', 'book_id'),
  'notes': ('note', 'id'),
  'purify_rules': ('purify_rule', 'id'),
  'shelf_groups': ('shelf_group', 'id'),
  'booklists': ('booklist', 'id'),
  'marks': ('mark', 'id'),
  'note_links': ('note_link', 'id'),
  'paper_books': ('paper_book', 'id'),
};

/// 每次打开数据库时调用（先删后建，触发器的定义总是最新的）。
Future<void> installSyncTriggers(AppDatabase db) async {
  await db.customStatement(
    'CREATE UNIQUE INDEX IF NOT EXISTS outbox_entity_id ON outbox (entity, entity_id)',
  );
  const on = "(SELECT value FROM sync_meta WHERE key = '$syncTrackKey') = '1'";
  for (final MapEntry(key: table, value: (entity, pk)) in _tracked.entries) {
    // 先删后加（不用 INSERT OR REPLACE：外层语句是 upsert 时，SQLite 会用外层的冲突处理方式覆盖它）
    final body =
        "DELETE FROM outbox WHERE entity = '$entity' AND entity_id = NEW.$pk; "
        'INSERT INTO outbox (entity, entity_id, op, payload, created_at) '
        "VALUES ('$entity', NEW.$pk, 'upsert', '', NEW.updated_at);";
    await db.customStatement('DROP TRIGGER IF EXISTS sync_${table}_ins');
    await db.customStatement(
      'CREATE TRIGGER sync_${table}_ins AFTER INSERT ON $table WHEN $on '
      'BEGIN $body END',
    );
    await db.customStatement('DROP TRIGGER IF EXISTS sync_${table}_upd');
    await db.customStatement(
      'CREATE TRIGGER sync_${table}_upd AFTER UPDATE OF updated_at ON $table '
      'WHEN NEW.updated_at IS NOT OLD.updated_at AND $on BEGIN $body END',
    );
  }
}
