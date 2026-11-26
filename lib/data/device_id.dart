import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'database.dart';

/// 这台设备的安装编号：第一次打开 App 时随机生成，存在本机数据库里。
/// 不是设备标识（不读 IMEI、Android ID 等）；卸载重装会换一个。
/// 和同步引擎用的是同一个（sync_meta 的 `device.id`）。
const deviceIdKey = 'device.id';

/// 有 device_id 列的表（用户数据，以后要同步的）
const deviceTables = [
  'books',
  'progress',
  'notes',
  'purify_rules',
  'shelf_groups',
  'booklists',
  'marks',
  'reading_sessions',
  'note_links',
  'paper_books',
];

/// SQLite 里生成一个 UUID（v4 格式）的表达式
const uuidSql =
    "lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || "
    "substr(hex(randomblob(2)), 2) || '-' || "
    "substr('89ab', 1 + (abs(random()) % 4), 1) || "
    "substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6)))";

/// 读出安装编号；还没有就生成一个
Future<String> ensureDeviceId(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT value FROM sync_meta WHERE key = ?',
        variables: [Variable.withString(deviceIdKey)],
      )
      .getSingleOrNull();
  final existing = row?.read<String>('value');
  if (existing != null && existing.isNotEmpty) return existing;
  final created = const Uuid().v4();
  await db.customStatement(
    'INSERT OR IGNORE INTO sync_meta (key, value) VALUES (?, ?)',
    [deviceIdKey, created],
  );
  return created;
}

/// 新增、修改用户数据时自动填上 device_id = 这台设备（所有写入的地方自动生效，不会漏）。
/// 同步时写入别的设备的改动会自己带上那台设备的编号（改了 device_id），触发器就不覆盖。
Future<void> installDeviceTriggers(AppDatabase db) async {
  const me = "(SELECT value FROM sync_meta WHERE key = '$deviceIdKey')";
  for (final t in deviceTables) {
    await db.customStatement('DROP TRIGGER IF EXISTS device_${t}_ins');
    await db.customStatement(
      'CREATE TRIGGER device_${t}_ins AFTER INSERT ON $t '
      'WHEN NEW.device_id IS NULL '
      'BEGIN UPDATE $t SET device_id = $me WHERE rowid = NEW.rowid; END',
    );
    await db.customStatement('DROP TRIGGER IF EXISTS device_${t}_upd');
    await db.customStatement(
      'CREATE TRIGGER device_${t}_upd AFTER UPDATE ON $t '
      'WHEN NEW.device_id IS OLD.device_id AND NEW.device_id IS NOT $me '
      'BEGIN UPDATE $t SET device_id = $me WHERE rowid = NEW.rowid; END',
    );
  }
}
