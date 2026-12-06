import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:uuid/uuid.dart';

import '../../data/database.dart';
import 'sync_backend.dart';
import 'sync_models.dart';
import 'sync_store.dart';

/// 网盘同步：用户自己的 WebDAV 或 S3 当"共享文件夹"，每台设备只写自己的那个文件夹。
///
/// ```
/// 大备读书/
///   sync.json                         格式版本（比本机新时提示先升级 App）
///   devices/<设备>/info.json          这台设备写到了第几批、最新快照是第几批
///   devices/<设备>/changes/00000001.json.gz   一批改动（新的覆盖旧的，按修改时间比）
///   devices/<设备>/snapshot-00000050.json.gz  快照：这台设备当时的全部数据（含删除记录）
///   files/<指纹>.<格式>                书籍文件（可选，只在 Wi-Fi 下传）
/// ```
///
/// 为什么这样分：
/// - 网盘没有"事务"和"锁"，两台设备同时写同一个文件会互相覆盖；各写各的文件夹就不会冲突。
/// - 别的设备按"读到了第几批"记位置，中途断网下次接着读；同一批读两遍也没关系（新的覆盖旧的）。
/// - 小文件越积越多会拖慢同步、碰到坚果云的请求次数限制：每 [compactEvery] 批做一次快照，删掉旧的批次。
/// - 快照保留删除记录（不按时间清理）：很久没打开的设备回来时，删掉的书和笔记也不会"复活"。
class CloudSync {
  CloudSync(this.store, this.backend, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final SyncStore store;
  final SyncBackend backend;
  final DateTime Function() _now;

  AppDatabase get db => store.db;

  /// 同步数据的格式版本。改了格式就加一：旧版 App 读到更新的格式会停下来，提示先升级。
  static const format = 1;

  /// 一批最多多少条（第一次同步时全部数据要分几批传）
  static const batchLimit = 2000;

  /// 自己写了多少批之后做一次快照
  static const compactEvery = 50;

  /// 一次同步最多删几个旧文件（删除也算请求次数，分几次删完）
  static const maxDeletes = 30;

  static const deviceKey = 'cloud.device';
  static const _seqKey = 'cloud.seq';
  static const _infoKey = 'cloud.info';
  static const _snapKey = 'cloud.snap';
  static const _cleanKey = 'cloud.clean';
  static const _cursorPrefix = 'cloud.cur.';

  /// 这台设备在云端的文件夹名（打开同步时生成的随机编号，不是设备标识）
  Future<String> deviceId() async {
    final id = await store.meta(deviceKey);
    if (id != null && id.isNotEmpty) return id;
    final created = const Uuid().v4().replaceAll('-', '').substring(0, 16);
    await store.setMeta(deviceKey, created);
    return created;
  }

  /// 清掉这台设备的同步位置（换了同步的地方）：重新生成文件夹名，所有设备从头读
  static Future<void> resetPosition(SyncStore store) async {
    await store.db.customStatement(
      "DELETE FROM sync_meta WHERE key LIKE 'cloud.%'",
    );
  }

  static String batchName(int seq) =>
      '${seq.toString().padLeft(8, '0')}.json.gz';

  static String snapshotName(int upTo) =>
      'snapshot-${upTo.toString().padLeft(8, '0')}.json.gz';

  /// 书籍文件在云端的名字（指纹里的冒号有的网盘不认，换成横线）
  static String bookFileName(Book b) =>
      '${b.fingerprint.replaceAll(':', '-')}.${b.format}';

  Future<int> _int(String key) async =>
      int.tryParse(await store.meta(key) ?? '') ?? 0;

  // ---------------- 一次同步 ----------------

  /// 先传本机的改动，再读其他设备的改动并合并。[pushOnly]：只传不读（退到后台时，越快越好）。
  Future<CloudReport> run({bool pushOnly = false}) async {
    final me = await deviceId();
    await checkRoot();
    final pushed = await _push(me);
    var pulled = 0, applied = 0;
    if (!pushOnly) {
      (pulled, applied) = await _pull(me);
      await _compact(me);
    }
    return CloudReport(
      pushed: pushed,
      pulled: pulled,
      applied: applied,
      clockSkew: clockSkew(),
    );
  }

  /// 手机时间比服务器快（正）或慢（负）多少；不知道时为 null
  Duration? clockSkew() {
    final st = backend.serverTime, at = backend.serverTimeAt;
    if (st == null || at == null) return null;
    return at.toUtc().difference(st.toUtc());
  }

  /// 根目录的格式版本：没有就写一个；比本机新就停（旧版 App 不认识新格式，乱合并会丢数据）
  Future<void> checkRoot() async {
    final raw = await backend.get('sync.json');
    if (raw == null) {
      await backend.put(
        'sync.json',
        utf8.encode(
          jsonEncode({
            'app': 'dabeidushu',
            'format': format,
            'createdAt': _now().millisecondsSinceEpoch,
          }),
        ),
      );
      return;
    }
    final m = _decodeJson(raw);
    final f = m?['format'];
    if (f is int && f > format) {
      throw const SyncFailure(SyncProblem.tooNew);
    }
  }

  // ---------------- 上传 ----------------

  Future<int> _push(String me) async {
    final pending = await store.pending();
    var seq = await _int(_seqKey);
    for (var i = 0; i < pending.changes.length; i += batchLimit) {
      final end = (i + batchLimit).clamp(0, pending.changes.length);
      final next = seq + 1;
      await backend.put(
        'devices/$me/changes/${batchName(next)}',
        encodeBatch({
          'format': format,
          'device': me,
          'seq': next,
          'createdAt': _now().millisecondsSinceEpoch,
          'changes': [
            for (final c in pending.changes.sublist(i, end)) c.toJson(),
          ],
        }),
      );
      // 写成功了才记下来：失败时下次还用这个编号重写（没人读到过它）
      seq = next;
      await store.setMeta(_seqKey, '$seq');
    }
    await pending.done();
    // info.json 指向最新一批；上次写失败的这次补上。还没有改动的新设备也写一份（设备列表里能看到）
    if (await store.meta(_infoKey) != '$seq') {
      await _writeInfo(me, seq, await _int(_snapKey));
    }
    return pending.changes.length;
  }

  Future<void> _writeInfo(String me, int seq, int snapshot) async {
    await backend.put(
      'devices/$me/info.json',
      utf8.encode(
        jsonEncode({
          'format': format,
          'device': me,
          'seq': seq,
          'snapshot': snapshot,
          'platform': Platform.operatingSystem,
          'updatedAt': _now().millisecondsSinceEpoch,
        }),
      ),
    );
    await store.setMeta(_infoKey, '$seq');
  }

  // ---------------- 拉取 ----------------

  Future<(int, int)> _pull(String me) async {
    final devices = [
      for (final e in await backend.list('devices'))
        if (e.isDir && e.name != me) e.name,
    ];
    final pulled = <SyncChange>[];
    final cursors = <String, String>{};
    for (final d in devices) {
      final info = _decodeJson(await backend.get('devices/$d/info.json'));
      if (info == null) continue;
      final f = info['format'];
      if (f is int && f > format) throw const SyncFailure(SyncProblem.tooNew);
      final head = (info['seq'] as num?)?.toInt() ?? 0;
      var snap = (info['snapshot'] as num?)?.toInt() ?? 0;
      var cur = await _int('$_cursorPrefix$d');
      // 那台设备的文件夹被删了重来：从头读
      if (head < cur) cur = 0;
      if (head == cur) continue;
      var s = cur + 1;
      while (s <= head) {
        final raw = await backend.get('devices/$d/changes/${batchName(s)}');
        if (raw == null) {
          // 这批已经并进快照、删掉了：读快照，从快照之后接着读
          if (s <= snap) {
            final sn = await _readSnapshot(d, snap);
            if (sn != null) {
              pulled.addAll(sn.$2);
              s = sn.$1 + 1;
              continue;
            }
            // 快照也换了（刚好又做了一次）：重新看 info
            final again = _decodeJson(
              await backend.get('devices/$d/info.json'),
            );
            final newer = (again?['snapshot'] as num?)?.toInt() ?? 0;
            if (newer > snap) {
              snap = newer;
              continue;
            }
            break;
          }
          // 中间缺了一批（不应该出现）：跳过，不卡住后面的
          s++;
          continue;
        }
        final batch = decodeBatch(raw);
        pulled.addAll(batch);
        s++;
      }
      if (s - 1 > cur) cursors['$_cursorPrefix$d'] = '${s - 1}';
    }
    if (pulled.isEmpty && cursors.isEmpty) return (0, 0);
    final applied = await store.apply(pulled, cursors: cursors);
    return (pulled.length, applied);
  }

  Future<(int, List<SyncChange>)?> _readSnapshot(String d, int upTo) async {
    final raw = await backend.get('devices/$d/${snapshotName(upTo)}');
    if (raw == null) return null;
    return (upTo, decodeBatch(raw));
  }

  // ---------------- 快照、清理 ----------------

  Future<void> _compact(String me) async {
    final seq = await _int(_seqKey);
    final snap = await _int(_snapKey);
    if (seq - snap >= compactEvery) {
      final all = await store.snapshot();
      await backend.put(
        'devices/$me/${snapshotName(seq)}',
        encodeBatch({
          'format': format,
          'device': me,
          'upTo': seq,
          'createdAt': _now().millisecondsSinceEpoch,
          'changes': [for (final c in all) c.toJson()],
        }),
      );
      await store.setMeta(_snapKey, '$seq');
      await _writeInfo(me, seq, seq);
      await store.setMeta(_cleanKey, '1');
    }
    if (await store.meta(_cleanKey) == '1') await _cleanup(me);
  }

  /// 删掉已经并进快照的批次和旧快照；一次最多删 [maxDeletes] 个，剩下的下次再删
  Future<void> _cleanup(String me) async {
    final snap = await _int(_snapKey);
    if (snap == 0) return;
    final old = <String>[];
    for (final e in await backend.list('devices/$me')) {
      if (e.isDir) continue;
      if (e.name.startsWith('snapshot-') && e.name != snapshotName(snap)) {
        old.add('devices/$me/${e.name}');
      }
    }
    for (final e in await backend.list('devices/$me/changes')) {
      final n = int.tryParse(e.name.split('.').first);
      if (n != null && n <= snap) old.add('devices/$me/changes/${e.name}');
    }
    for (final path in old.take(maxDeletes)) {
      await backend.delete(path);
    }
    if (old.length <= maxDeletes) await store.setMeta(_cleanKey, null);
  }

  // ---------------- 书籍文件 ----------------

  /// 传书籍文件：本机有、云端没有的上传；书架上有、本机没文件、云端有的下载；
  /// 已删除的书，云端的文件也删掉。[attach] 把下载好的文件放进书架（复制进 App、做封面）。
  Future<FilesReport> syncFiles({
    required Future<void> Function(Book book, File file) attach,
    required String Function(String rel) abs,
    required Directory temp,
    void Function(FilesProgress)? onProgress,
  }) async {
    final remote = {
      for (final e in await backend.list('files'))
        if (!e.isDir) e.name: e.size,
    };
    final books = await db.select(db.books).get();
    final up = <(Book, File)>[];
    final down = <Book>[];
    final gone = <String>[];
    for (final b in books) {
      final name = bookFileName(b);
      final file = b.filePath == null ? null : File(abs(b.filePath!));
      final has = file != null && file.existsSync();
      if (b.deletedAt != null) {
        if (remote.containsKey(name)) gone.add(name);
      } else if (has && !remote.containsKey(name)) {
        up.add((b, file));
      } else if (!has && remote.containsKey(name)) {
        down.add(b);
      }
    }
    final total = up.length + down.length;
    var done = 0, uploaded = 0, downloaded = 0;
    for (final (b, f) in up) {
      onProgress?.call(FilesProgress(done, total, b.title, upload: true));
      await backend.putFile('files/${bookFileName(b)}', f);
      uploaded++;
      done++;
    }
    if (down.isNotEmpty && !temp.existsSync()) temp.createSync(recursive: true);
    for (final b in down) {
      onProgress?.call(FilesProgress(done, total, b.title, upload: false));
      final name = bookFileName(b);
      final tmp = File('${temp.path}/$name');
      try {
        final ok = await backend.getToFile('files/$name', tmp);
        final want = remote[name];
        // 没下完整的不放进书架
        if (ok && (want == null || tmp.lengthSync() == want)) {
          await attach(b, tmp);
          downloaded++;
        }
      } finally {
        if (tmp.existsSync()) tmp.deleteSync();
      }
      done++;
    }
    for (final name in gone.take(maxDeletes)) {
      await backend.delete('files/$name');
    }
    return FilesReport(uploaded: uploaded, downloaded: downloaded);
  }

  /// 云端各台设备（设置页里列出来）
  Future<List<CloudDevice>> devices() async {
    final me = await deviceId();
    final out = <CloudDevice>[];
    for (final e in await backend.list('devices')) {
      if (!e.isDir) continue;
      final info = _decodeJson(
        await backend.get('devices/${e.name}/info.json'),
      );
      if (info == null) continue;
      out.add(
        CloudDevice(
          id: e.name,
          me: e.name == me,
          platform: info['platform'] is String
              ? info['platform'] as String
              : '',
          updatedAt: (info['updatedAt'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  /// 本机有没有在云端写过东西（设置页显示"本机还没有上传过"）
  Future<bool> hasPushed() async => await _int(_seqKey) > 0;

  /// 已同步到的各设备位置（测试用）
  Future<Map<String, int>> cursors() async {
    final rows = await db
        .customSelect(
          'SELECT key, value FROM sync_meta WHERE key LIKE ?',
          variables: [Variable.withString('$_cursorPrefix%')],
        )
        .get();
    return {
      for (final r in rows)
        r.read<String>('key').substring(_cursorPrefix.length):
            int.tryParse(r.read<String>('value')) ?? 0,
    };
  }
}

/// 一批改动的文件：JSON 再 gzip（文字压缩后通常只剩十分之一）
Uint8List encodeBatch(Map<String, Object?> json) =>
    Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(json))));

/// 读一批改动；格式比本机新时抛 [SyncFailure]（tooNew），内容坏了返回空的（不卡住同步）
List<SyncChange> decodeBatch(Uint8List raw) {
  Map<String, dynamic>? m;
  try {
    m = _decodeJson(Uint8List.fromList(gzip.decode(raw)));
  } on FormatException {
    m = null;
  }
  if (m == null) return const [];
  final f = m['format'];
  if (f is int && f > CloudSync.format) {
    throw const SyncFailure(SyncProblem.tooNew);
  }
  final list = m['changes'];
  if (list is! List) return const [];
  return [for (final c in list) ?SyncChange.fromJson(c)];
}

Map<String, dynamic>? _decodeJson(Uint8List? raw) {
  if (raw == null) return null;
  try {
    final v = jsonDecode(utf8.decode(raw));
    return v is Map<String, dynamic> ? v : null;
  } on FormatException {
    return null;
  }
}

class CloudReport {
  const CloudReport({
    required this.pushed,
    required this.pulled,
    required this.applied,
    this.clockSkew,
  });

  final int pushed;
  final int pulled;
  final int applied;
  final Duration? clockSkew;

  @override
  String toString() => 'CloudReport(上传 $pushed，读取 $pulled，合并 $applied)';
}

class FilesReport {
  const FilesReport({required this.uploaded, required this.downloaded});

  final int uploaded;
  final int downloaded;
}

class FilesProgress {
  const FilesProgress(
    this.done,
    this.total,
    this.title, {
    required this.upload,
  });

  final int done;
  final int total;
  final String title;
  final bool upload;
}

class CloudDevice {
  const CloudDevice({
    required this.id,
    required this.me,
    required this.platform,
    required this.updatedAt,
  });

  final String id;
  final bool me;
  final String platform;
  final int updatedAt;
}
