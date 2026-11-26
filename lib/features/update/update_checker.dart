import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_info.dart';
import '../../data/database.dart';
import '../../data/providers.dart';

/// 新版本的信息（官网上的 version.json）。
///
/// ```json
/// {
///   "version": "0.9.1",
///   "build": 901,
///   "date": "2026-12-01",
///   "notes": ["修复……", "新增……"],
///   "android": {"url": "https://dabeidushu.com/downloads/dabeidushu-0.9.1.apk", "size": 50331648, "sha256": "…"}
/// }
/// ```
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.build,
    required this.url,
    this.date = '',
    this.notes = const [],
    this.size,
    this.sha256,
  });

  final String version;
  final int build;
  final String url;
  final String date;
  final List<String> notes;
  final int? size;
  final String? sha256;

  /// 解析版本清单；格式不对、下载地址不是 https 或不在 [hosts] 里时返回 null。
  static UpdateInfo? parse(String text, {Set<String> hosts = updateHosts}) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      final android = j['android'] as Map<String, dynamic>;
      final url = android['url'] as String;
      final uri = Uri.parse(url);
      if (uri.scheme != 'https' || !hostAllowed(uri.host, hosts)) return null;
      final version = j['version'] as String;
      final build = (j['build'] as num).toInt();
      if (version.isEmpty || build <= 0) return null;
      return UpdateInfo(
        version: version,
        build: build,
        url: url,
        date: '${j['date'] ?? ''}',
        notes: [
          for (final n in (j['notes'] as List?) ?? const [])
            if ('$n'.trim().isNotEmpty) '$n'.trim(),
        ],
        size: (android['size'] as num?)?.toInt(),
        sha256: android['sha256'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

/// 读取版本清单的文字；连不上、超时、不是 200 时返回 null。
typedef ManifestFetcher = Future<String?> Function();

/// 用系统自带的 HTTP 读取版本清单（不引入第三方库，不带任何用户信息）
Future<String?> fetchManifest(String url) async {
  final http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..userAgent = 'dabeidushu/$appVersion';
  try {
    final req = await http.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != HttpStatus.ok) return null;
    final bytes = <int>[];
    await for (final chunk in res.timeout(const Duration(seconds: 10))) {
      bytes.addAll(chunk);
      if (bytes.length > 64 * 1024) return null; // 清单只有几百字节，太大就是不对
    }
    return utf8.decode(bytes, allowMalformed: true);
  } on Object {
    return null;
  } finally {
    http.close(force: true);
  }
}

final manifestFetcherProvider = Provider<ManifestFetcher>(
  (ref) =>
      () => fetchManifest(updateManifestUrl),
);

/// 这个平台有没有"检查更新"（iOS 版以后从 App Store 更新，不在 App 里提示）
final updateSupportedProvider = Provider<bool>((ref) => Platform.isAndroid);

/// 检查更新的设置和记录（存在本机数据库的 settings 表里）
class UpdatePrefs {
  UpdatePrefs(this.db);

  final AppDatabase db;

  static const _auto = 'update.auto';
  static const _lastCheck = 'update.lastCheck';
  static const _skip = 'update.skipBuild';

  Future<String?> _get(String key) async => (await (db.select(
    db.settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _set(String key, String value) => db
      .into(db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  /// 自动检查（默认开）
  Future<bool> auto() async => (await _get(_auto)) != 'false';
  Future<void> setAuto(bool on) => _set(_auto, '$on');

  Future<int> lastCheck() async =>
      int.tryParse(await _get(_lastCheck) ?? '') ?? 0;
  Future<void> setLastCheck(int ms) => _set(_lastCheck, '$ms');

  /// 用户点了"跳过这个版本"的构建号（自动检查时不再提示它）
  Future<int> skipBuild() async => int.tryParse(await _get(_skip) ?? '') ?? 0;
  Future<void> setSkipBuild(int build) => _set(_skip, '$build');
}

/// 检查更新的状态：有没有新版本（我的页面"版本"一行显示小红点用）
class UpdateState {
  const UpdateState({this.available, this.auto = true});

  /// 比现在新的版本；没有时为 null
  final UpdateInfo? available;

  /// 是否自动检查
  final bool auto;

  UpdateState copyWith({UpdateInfo? available, bool? auto}) => UpdateState(
    available: available ?? this.available,
    auto: auto ?? this.auto,
  );
}

/// 检查更新：打开 App 时自动检查（最多每 12 小时一次，可以关），我的 → 版本里可以手动检查。
class UpdateController extends Notifier<UpdateState> {
  static const interval = Duration(hours: 12);

  /// 测试里替换"现在"
  DateTime Function() now = DateTime.now;

  UpdatePrefs get _prefs => UpdatePrefs(ref.read(appDatabaseProvider));

  @override
  UpdateState build() {
    unawaited(_loadAuto());
    return const UpdateState();
  }

  Future<void> _loadAuto() async {
    final auto = await _prefs.auto();
    if (ref.mounted) state = state.copyWith(auto: auto);
  }

  Future<void> setAuto(bool on) async {
    await _prefs.setAuto(on);
    state = state.copyWith(auto: on);
  }

  /// 打开 App 时调用：到时间了才检查；有新版本、并且用户没有跳过它时返回，否则 null。
  Future<UpdateInfo?> autoCheck() async {
    if (!ref.read(updateSupportedProvider)) return null;
    final prefs = _prefs;
    if (!await prefs.auto()) return null;
    final t = now().millisecondsSinceEpoch;
    if (t - await prefs.lastCheck() < interval.inMilliseconds) return null;
    final info = await _fetch();
    await prefs.setLastCheck(t);
    if (info == null || info.build <= await prefs.skipBuild()) return null;
    return info;
  }

  /// 手动检查：返回新版本；已是最新时返回 null；连不上时抛 [UpdateCheckFailed]。
  Future<UpdateInfo?> checkNow() async {
    final text = await ref.read(manifestFetcherProvider)();
    if (text == null) throw const UpdateCheckFailed();
    await _prefs.setLastCheck(now().millisecondsSinceEpoch);
    return _accept(UpdateInfo.parse(text));
  }

  Future<void> skip(UpdateInfo info) => _prefs.setSkipBuild(info.build);

  Future<UpdateInfo?> _fetch() async {
    final text = await ref.read(manifestFetcherProvider)();
    return text == null ? null : _accept(UpdateInfo.parse(text));
  }

  UpdateInfo? _accept(UpdateInfo? info) {
    final newer = info != null && info.build > appBuild ? info : null;
    if (ref.mounted) {
      state = UpdateState(available: newer, auto: state.auto);
    }
    return newer;
  }
}

class UpdateCheckFailed implements Exception {
  const UpdateCheckFailed();
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
