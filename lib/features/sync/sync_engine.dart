import 'sync_models.dart';
import 'sync_store.dart';

/// 一次同步的结果
class SyncReport {
  const SyncReport({
    required this.pushed,
    required this.pulled,
    required this.applied,
  });

  /// 上传了几条
  final int pushed;

  /// 拉下来几条
  final int pulled;

  /// 本机实际改了几条
  final int applied;

  @override
  String toString() => 'SyncReport(上传 $pushed，拉取 $pulled，合并 $applied)';
}

/// 同步一次：先上传本机的改动，再拉取服务器上的改动，按"新的覆盖旧的"合并。
///
/// 中途断网：已上传的不会重复生效（服务器按修改时间比较），没拉完的下次从上次的位置接着拉；
/// 拉下来的改动全部拉完才一次性合并，合并成功才记下新的拉取位置。
class SyncEngine {
  SyncEngine(this.store, this.transport);

  final SyncStore store;
  final SyncTransport transport;

  /// 服务器一次最多收多少条
  static const pushBatch = 500;

  Future<SyncReport> run() async {
    // 1. 上传
    final pending = await store.pending();
    final conflicts = <SyncChange>[];
    for (var i = 0; i < pending.changes.length; i += pushBatch) {
      final end = i + pushBatch < pending.changes.length
          ? i + pushBatch
          : pending.changes.length;
      final r = await transport.push(pending.changes.sublist(i, end));
      conflicts.addAll(r.conflicts);
    }
    await pending.done();

    // 2. 拉取（全部拉完再合并）
    var cursor = await store.cursor();
    final pulled = <SyncChange>[];
    for (var guard = 0; guard < 10000; guard++) {
      final page = await transport.pull(cursor);
      if (page.reset) {
        cursor = 0;
        pulled.clear();
        continue;
      }
      pulled.addAll(page.changes);
      cursor = page.cursor;
      if (!page.more) break;
    }

    // 3. 合并（服务器上更新的那些也照着改）
    final applied = await store.apply([
      ...conflicts,
      ...pulled,
    ], cursor: cursor);
    return SyncReport(
      pushed: pending.changes.length,
      pulled: pulled.length,
      applied: applied,
    );
  }
}
