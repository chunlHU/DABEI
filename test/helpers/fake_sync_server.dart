import 'package:dabeidushu/features/sync/sync_api.dart';
import 'package:dabeidushu/features/sync/sync_models.dart';

/// 内存里的同步服务器（和 server/src/app.ts 的规则一样：按记录比较修改时间，新的覆盖旧的；
/// 每次改动版本号加一，按版本号拉取）。
class FakeSyncServer {
  final _records = <String, ({SyncChange change, int version})>{};
  int _version = 0;

  /// 下一次请求失败（模拟断网）
  bool offline = false;

  int get version => _version;
  List<SyncChange> get records => [for (final r in _records.values) r.change];

  SyncChange? record(String entity, String key) =>
      _records['$entity|$key']?.change;

  PushResult push(List<SyncChange> changes) {
    var accepted = 0;
    final conflicts = <String, SyncChange>{};
    for (final c in changes) {
      final id = '${c.entity}|${c.key}';
      final cur = _records[id]?.change;
      if (cur != null && cur.updatedAt >= c.updatedAt) {
        if (cur.updatedAt > c.updatedAt) {
          conflicts[id] = cur;
        } else {
          accepted++;
        }
        continue;
      }
      _records[id] = (change: c, version: ++_version);
      conflicts.remove(id);
      accepted++;
    }
    return PushResult(accepted: accepted, conflicts: conflicts.values.toList());
  }

  PullPage pull(int cursor, {int limit = 3}) {
    final list = _records.values.where((r) => r.version > cursor).toList()
      ..sort((a, b) => a.version.compareTo(b.version));
    final page = list.take(limit).toList();
    return PullPage(
      changes: [for (final r in page) r.change],
      cursor: page.isEmpty ? cursor : page.last.version,
      more: list.length > limit,
    );
  }

  /// 一台设备连这个服务器
  SyncTransport client() => _Client(this);
}

class _Client implements SyncTransport {
  _Client(this.server);

  final FakeSyncServer server;

  void _check() {
    if (server.offline) throw ApiException.network();
  }

  @override
  Future<PushResult> push(List<SyncChange> changes) async {
    _check();
    // 经过 JSON 来回一遍，和真的网络一样
    return server.push([
      for (final c in changes) SyncChange.fromJson(c.toJson())!,
    ]);
  }

  @override
  Future<PullPage> pull(int cursor) async {
    _check();
    return server.pull(cursor);
  }
}
