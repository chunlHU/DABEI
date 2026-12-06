import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../../platform/import_channel.dart';
import '../../platform/pdf_channel.dart';
import '../bookshelf/import/import_service.dart';
import 'cloud_config.dart';
import 'cloud_sync.dart';
import 'sync_backend.dart';
import 'sync_store.dart';

/// 网盘同步现在的样子（设置页、"我的"里显示）
class CloudSyncState {
  const CloudSyncState({
    this.loaded = false,
    this.config,
    this.running = false,
    this.lastAt,
    this.problem,
    this.detail,
    this.clockSkew,
    this.files,
    this.waitingWifi = false,
  });

  final bool loaded;

  /// 没开同步时为 null
  final CloudConfig? config;
  final bool running;

  /// 上次同步成功的时间（Unix 毫秒）
  final int? lastAt;

  /// 上次同步失败的原因（成功后清空）
  final SyncProblem? problem;
  final String? detail;

  /// 手机时间和服务器差了多少（差太多时提示校准时间：同步按修改时间决定谁覆盖谁）
  final Duration? clockSkew;

  /// 正在传的书籍文件
  final FilesProgress? files;

  /// 有书籍文件要传，在等 Wi-Fi
  final bool waitingWifi;

  bool get on => config != null;

  /// 时间差超过 2 分钟就提示
  bool get clockOff =>
      clockSkew != null && clockSkew!.abs() > const Duration(minutes: 2);

  CloudSyncState copyWith({
    bool? loaded,
    CloudConfig? config,
    bool clearConfig = false,
    bool? running,
    int? lastAt,
    SyncProblem? problem,
    String? detail,
    bool clearProblem = false,
    Duration? clockSkew,
    FilesProgress? files,
    bool clearFiles = false,
    bool? waitingWifi,
  }) => CloudSyncState(
    loaded: loaded ?? this.loaded,
    config: clearConfig ? null : config ?? this.config,
    running: running ?? this.running,
    lastAt: lastAt ?? this.lastAt,
    problem: clearProblem ? null : problem ?? this.problem,
    detail: clearProblem ? null : detail ?? this.detail,
    clockSkew: clockSkew ?? this.clockSkew,
    files: clearFiles ? null : files ?? this.files,
    waitingWifi: waitingWifi ?? this.waitingWifi,
  );
}

/// 按设置建存储（测试里换成内存里的）
final cloudBackendFactoryProvider = Provider<SyncBackend Function(CloudConfig)>(
  (ref) =>
      (c) => c.backend(),
);

/// 现在是不是 Wi-Fi（测试里换掉）
final onWifiProvider = Provider<Future<bool> Function()>(
  (ref) => ImportChannel.onWifi,
);

/// 网盘同步：什么时候同步、同步一次、开关。
///
/// 手机上没有可靠的后台定时任务，所以只在这些时候同步：打开 App、回到前台（距上次超过 30 秒）、
/// 退到后台（只传不读，越快越好）、离开阅读页、手动点"立即同步"。不在前台定时同步：
/// 坚果云等网盘对请求次数有限制。
class CloudSyncController extends Notifier<CloudSyncState> {
  static const _lastKey = 'cloud.lastAt';
  static const _targetKey = 'cloud.target';

  Future<void>? _running;
  Future<void>? _followUp;
  DateTime? _lastAttempt;
  Timer? _soon;

  SyncStore get _store => ref.read(syncStoreProvider);
  AppPaths get _paths => ref.read(appPathsProvider);
  CloudConfigFile get _file => CloudConfigFile(_paths);

  @override
  CloudSyncState build() {
    ref.onDispose(() => _soon?.cancel());
    return const CloudSyncState();
  }

  Future<void>? _loading;

  /// App 打开时：读出设置，开着同步就同步一次（App 和同步页都会调，只读一次）
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final config = await _file.load();
    final last = int.tryParse(await _store.meta(_lastKey) ?? '');
    if (!ref.mounted) return;
    state = state.copyWith(loaded: true, config: config, lastAt: last);
    if (config != null) unawaited(sync());
  }

  /// 试一下能不能连上、有没有权限：读根目录的格式文件，没有就写一个（同时试出能不能写）。
  /// 失败抛 [SyncFailure]。
  Future<void> test(CloudConfig c) async {
    if (!c.valid) throw const SyncFailure(SyncProblem.badConfig);
    final backend = ref.read(cloudBackendFactoryProvider)(c);
    try {
      await CloudSync(_store, backend).checkRoot();
    } finally {
      backend.close();
    }
  }

  /// 开始同步（或改了设置）：先试连接，通过了再保存。换了同步的地方就从头同步。
  Future<void> connect(CloudConfig c) async {
    await test(c);
    await _running;
    final previous = await _store.meta(_targetKey);
    if (previous != c.target) {
      await CloudSync.resetPosition(_store);
      await _store.setMeta(_targetKey, c.target);
    }
    await _file.save(c);
    // 本机已有的全部上传一次，之后只传改动
    await _store.start();
    if (!ref.mounted) return;
    state = state.copyWith(config: c, clearProblem: true);
    unawaited(sync());
  }

  /// 停止同步：本机的书和笔记都保留，网盘里的也不删（以后再打开接着用）
  Future<void> disconnect() async {
    _soon?.cancel();
    await _running;
    await _file.clear();
    await _store.stop();
    if (!ref.mounted) return;
    state = CloudSyncState(loaded: true, lastAt: state.lastAt);
  }

  Future<void> setSyncFiles(bool on) async {
    final c = state.config;
    if (c == null) return;
    final next = c.copyWith(syncFiles: on);
    await _file.save(next);
    if (!ref.mounted) return;
    state = state.copyWith(config: next, waitingWifi: false);
    if (on) unawaited(sync());
  }

  /// 同步一次。正在同步时，等这一次结束后再来一次（中间的改动不会漏），返回的是后来这一次。
  /// 出错记在状态里，不抛出。
  Future<void> sync({bool pushOnly = false}) {
    if (state.config == null) return Future.value();
    final running = _running;
    if (running != null) {
      if (pushOnly) return running;
      return _followUp ??= running.then((_) {
        _followUp = null;
        return ref.mounted ? sync() : null;
      });
    }
    return _running = _run(pushOnly).whenComplete(() => _running = null);
  }

  Future<void> _run(bool pushOnly) async {
    final c = state.config;
    if (c == null) return;
    // 退到后台：没有要传的就什么都不发
    if (pushOnly && await _store.pendingCount() == 0) return;
    _lastAttempt = DateTime.now();
    if (!ref.mounted) return;
    state = state.copyWith(running: true);
    final backend = ref.read(cloudBackendFactoryProvider)(c);
    try {
      final engine = CloudSync(_store, backend);
      final r = await engine.run(pushOnly: pushOnly);
      final now = DateTime.now().millisecondsSinceEpoch;
      await _store.setMeta(_lastKey, '$now');
      if (!ref.mounted) return;
      state = state.copyWith(
        lastAt: now,
        clearProblem: true,
        clockSkew: r.clockSkew,
      );
      if (!pushOnly && c.syncFiles) await _files(engine);
    } on SyncFailure catch (e) {
      if (ref.mounted) {
        state = state.copyWith(problem: e.problem, detail: e.detail);
      }
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(problem: SyncProblem.server, detail: '$e');
      }
    } finally {
      backend.close();
      if (ref.mounted) state = state.copyWith(running: false, clearFiles: true);
    }
  }

  /// 书籍文件：只在 Wi-Fi 下传
  Future<void> _files(CloudSync engine) async {
    if (!await ref.read(onWifiProvider)()) {
      if (ref.mounted) state = state.copyWith(waitingWifi: true);
      return;
    }
    if (!ref.mounted) return;
    state = state.copyWith(waitingWifi: false);
    final paths = _paths;
    final service = ImportService(
      repo: ref.read(bookRepositoryProvider),
      paths: paths,
      pdfCover: PdfChannel.coverPng,
    );
    await engine.syncFiles(
      attach: service.attachFile,
      abs: paths.abs,
      temp: Directory(paths.abs('.sync_tmp')),
      onProgress: (p) {
        if (ref.mounted) state = state.copyWith(files: p);
      },
    );
  }

  /// 过一会儿同步（离开阅读页时：等进度先存好）
  void syncSoon([Duration delay = const Duration(seconds: 2)]) {
    if (state.config == null) return;
    _soon?.cancel();
    _soon = Timer(delay, () => unawaited(sync()));
  }

  /// 回到前台：距上次同步超过 30 秒就同步；退到后台：把刚才的改动传上去
  void onLifecycle(AppLifecycleState s) {
    if (state.config == null) return;
    switch (s) {
      case AppLifecycleState.resumed:
        final last = _lastAttempt;
        if (last == null || DateTime.now().difference(last).inSeconds >= 30) {
          unawaited(sync());
        }
      case AppLifecycleState.paused:
        // 稍等一下：阅读页退到后台时也在保存进度
        _soon?.cancel();
        _soon = Timer(
          const Duration(milliseconds: 800),
          () => unawaited(sync(pushOnly: true)),
        );
      default:
        return;
    }
  }

  /// 云端的各台设备
  Future<List<CloudDevice>> devices() async {
    final c = state.config;
    if (c == null) return const [];
    final backend = ref.read(cloudBackendFactoryProvider)(c);
    try {
      return await CloudSync(_store, backend).devices();
    } finally {
      backend.close();
    }
  }
}

final cloudSyncProvider = NotifierProvider<CloudSyncController, CloudSyncState>(
  CloudSyncController.new,
);
