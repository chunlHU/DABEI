import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/feature_flags.dart';
import '../../app/strings.dart';
import 'sync_api.dart';
import 'sync_engine.dart';
import 'sync_store.dart';

/// 正式服务器地址。上线前（域名备案、HTTPS）填上；为空时登录页显示"服务器地址（开发用）"让人填 Mac 的地址。
const productionServer = '';

/// 账号与同步：登录、退出、注销，同步开关，什么时候同步。
///
/// - 不登录也能用全部阅读功能
/// - 登录后默认开着同步：App 打开、回到前台、退到后台、离开阅读页时同步，前台每 60 秒同步一次，也可以手动同步
/// - 退出登录、注销都保留这台手机上的书和笔记；注销还会删除云端全部数据
class AccountController extends ChangeNotifier {
  AccountController(
    this.store, {
    SyncApi Function(
      String server,
      Tokens? tokens,
      FutureOr<void> Function(Tokens?) onTokens,
    )?
    apiFactory,
    DateTime Function()? now,
    this.autoSyncEvery = const Duration(seconds: 60),
  }) : _apiFactory = apiFactory ?? _defaultApi,
       _now = now ?? DateTime.now;

  final SyncStore store;
  final DateTime Function() _now;
  final SyncApi Function(String, Tokens?, FutureOr<void> Function(Tokens?))
  _apiFactory;
  final Duration autoSyncEvery;

  static SyncApi _defaultApi(
    String server,
    Tokens? tokens,
    FutureOr<void> Function(Tokens?) onTokens,
  ) => SyncApi(server, tokens: tokens, onTokens: onTokens);

  static const _serverKey = 'account.server';
  static const _accessKey = 'account.access';
  static const _refreshKey = 'account.refresh';
  static const _phoneKey = 'account.phone';
  static const _syncOnKey = 'sync.on';
  static const _lastSyncKey = 'sync.lastAt';

  bool _loaded = false;
  String _server = productionServer;
  Tokens? _tokens;
  String? _phone;
  bool _syncOn = true;
  int? _lastSyncAt;
  String? _lastError;
  Future<SyncReport?>? _running;
  SyncApi? _apiCache;
  Timer? _timer;
  Timer? _soon;
  bool _foreground = true;
  DateTime? _lastAttempt;
  bool _disposed = false;

  bool get loaded => _loaded;
  String get server => _server;

  /// 打码的手机号；没登录为 null
  String? get phone => _phone;
  bool get loggedIn => _tokens != null && _phone != null;
  bool get syncOn => _syncOn;
  bool get syncing => _running != null;

  /// 上次同步成功的时间（Unix 毫秒）
  int? get lastSyncAt => _lastSyncAt;

  /// 上次同步失败的原因（成功后清空）
  String? get lastError => _lastError;

  /// 显示"服务器地址（开发用）"（还没有正式服务器，或者是开发版）
  bool get showServerField => productionServer.isEmpty || !kReleaseMode;

  Future<void>? _loading;

  /// 读出保存的账号；登录着并且开着同步时马上同步一次（App 打开时）。
  Future<void> load() => _loading ??= () async {
    if (!FeatureFlags.sync) {
      // 单机版：不读保存的登录状态，不同步
      _loaded = true;
      _notify();
      return;
    }
    final server = await store.meta(_serverKey);
    if (server != null && server.isNotEmpty) _server = server;
    final access = await store.meta(_accessKey);
    final refresh = await store.meta(_refreshKey);
    _tokens = access != null && refresh != null
        ? Tokens(access, refresh)
        : null;
    _phone = await store.meta(_phoneKey);
    _syncOn = await store.meta(_syncOnKey) != '0';
    _lastSyncAt = int.tryParse(await store.meta(_lastSyncKey) ?? '');
    _loaded = true;
    _notify();
    _schedule();
    if (loggedIn && _syncOn) unawaited(sync());
  }();

  SyncApi _api() => _apiCache ??= _apiFactory(_server, _tokens, _saveTokens);

  void _dropApi() {
    _apiCache?.close();
    _apiCache = null;
  }

  /// 刷新令牌后保存；null 表示登录失效
  Future<void> _saveTokens(Tokens? t) async {
    if (t == null) {
      await _expire();
      return;
    }
    _tokens = t;
    await store.setMeta(_accessKey, t.access);
    await store.setMeta(_refreshKey, t.refresh);
  }

  // ---------------- 服务器地址（开发用） ----------------

  Future<void> setServer(String raw) async {
    final s = SyncApi.normalizeServer(raw);
    if (s == _server) return;
    _server = s;
    _dropApi();
    await store.setMeta(_serverKey, s);
    _notify();
  }

  /// 测试连接；返回服务器是不是开发模式（验证码固定）。连不上抛 [ApiException]。
  Future<bool> testServer() => _api().health();

  // ---------------- 登录、退出、注销 ----------------

  /// 获取验证码；返回多少秒后可以再获取。
  Future<int> sendCode(String phone) => _api().sendCode(phone);

  /// 登录；返回是不是新注册的账号。
  Future<bool> login(String phone, String code) async {
    final r = await _api().verify(phone, code);
    _tokens = r.tokens;
    _phone = r.phone;
    _lastError = null;
    await store.setMeta(_accessKey, r.tokens.access);
    await store.setMeta(_refreshKey, r.tokens.refresh);
    await store.setMeta(_phoneKey, r.phone);
    // 换了账号也从头拉；本机已有的书、进度、笔记全部上传一次（合并进这个账号）
    await store.resetCursor();
    if (_syncOn) await store.start();
    _notify();
    _schedule();
    if (_syncOn) unawaited(sync());
    return r.isNew;
  }

  /// 退出登录：不再同步；这台手机上的书和笔记都保留。
  Future<void> logout() async {
    await _running;
    try {
      await _api().logout().timeout(const Duration(seconds: 5));
    } catch (_) {
      // 没网也能退出（服务器上的登录过期后自动失效）
    }
    await _clear();
  }

  /// 注销账号：删除云端账号和全部同步数据。失败时抛 [ApiException]，本机什么都不改。
  Future<void> deleteAccount() async {
    await _running;
    await _api().deleteAccount();
    await _clear();
  }

  Future<void> _clear() async {
    _tokens = null;
    _phone = null;
    _lastSyncAt = null;
    _lastError = null;
    _dropApi();
    await store.stop();
    await store.resetCursor();
    for (final k in [_accessKey, _refreshKey, _phoneKey, _lastSyncKey]) {
      await store.setMeta(k, null);
    }
    _schedule();
    _notify();
  }

  /// 登录过期（刷新令牌也失效了）：退出登录，提示重新登录
  Future<void> _expire() async {
    await _clear();
    _lastError = S.syncLoginExpired;
    _notify();
  }

  // ---------------- 同步 ----------------

  /// 同步开关。打开时把本机的全部数据上传一次。
  Future<void> setSyncOn(bool on) async {
    if (on == _syncOn) return;
    _syncOn = on;
    await store.setMeta(_syncOnKey, on ? '1' : '0');
    if (on && loggedIn) {
      await store.start();
    } else {
      await store.stop();
    }
    _schedule();
    _notify();
    if (on) unawaited(sync());
  }

  /// 同步一次。没登录、关着同步时什么都不做；正在同步时等这一次。
  /// 出错时记在 [lastError]，不抛出。
  Future<SyncReport?> sync() {
    if (!loggedIn || !_syncOn || _disposed) return Future.value();
    return _running ??= () async {
      _lastAttempt = _now();
      _notify();
      try {
        final r = await SyncEngine(store, _api()).run();
        _lastSyncAt = _now().millisecondsSinceEpoch;
        _lastError = null;
        await store.setMeta(_lastSyncKey, '$_lastSyncAt');
        return r;
      } on ApiException catch (e) {
        if (e.unauthorized) {
          await _expire();
        } else {
          _lastError = e.message;
        }
        return null;
      } catch (e) {
        _lastError = S.syncErrorUnknown('$e');
        return null;
      } finally {
        _running = null;
        _notify();
      }
    }();
  }

  /// 过一会儿同步（离开阅读页时：等进度先存好）
  void syncSoon([Duration delay = const Duration(seconds: 2)]) {
    if (!FeatureFlags.sync) return;
    if (!loggedIn || !_syncOn) return;
    _soon?.cancel();
    _soon = Timer(delay, () => unawaited(sync()));
  }

  /// App 回到前台：同步（10 秒内同步过就不再同步）；退到后台：把刚才的改动传上去。
  void onLifecycle(AppLifecycleState state) {
    if (!FeatureFlags.sync) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _foreground = true;
        final last = _lastAttempt;
        if (last == null || _now().difference(last).inSeconds >= 10) {
          unawaited(sync());
        }
      case AppLifecycleState.paused:
        // 稍等一下：阅读页退到后台时也在保存进度
        if (_foreground) syncSoon(const Duration(milliseconds: 800));
        _foreground = false;
      default:
        return;
    }
    _schedule();
  }

  /// 前台、登录着、开着同步时每 60 秒同步一次
  void _schedule() {
    final want = loggedIn && _syncOn && _foreground && !_disposed;
    if (!want) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(autoSyncEvery, (_) => unawaited(sync()));
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _soon?.cancel();
    _dropApi();
    super.dispose();
  }
}

final accountProvider = Provider<AccountController>((ref) {
  final c = AccountController(ref.watch(syncStoreProvider));
  ref.onDispose(c.dispose);
  return c;
});
