import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../data/providers.dart';
import '../../platform/platform_info.dart';

// 隐藏书单的密码和"解开了没有"。
//
// 密码只存在本机的设置里（不同步；完整备份里有，从备份恢复后照旧能用），存的是加盐、
// 多轮 HMAC-SHA256（PBKDF2）的结果，不存密码本身。这道锁防的是别人拿起手机随手翻，
// 书的文件和笔记都没有加密。

/// 存下来的密码
@immutable
class HiddenLock {
  const HiddenLock({
    required this.salt,
    required this.hash,
    required this.rounds,
    this.biometric = false,
  });

  final Uint8List salt;
  final Uint8List hash;
  final int rounds;

  /// 也可以用面容 / 指纹解开（自己在隐藏书单里打开的）
  final bool biometric;

  /// 新设的密码用几轮：手机上算一次几十毫秒
  static const defaultRounds = 20000;

  /// 用 [password] 新建（[random] 只给测试用）
  factory HiddenLock.create(
    String password, {
    bool biometric = false,
    int rounds = defaultRounds,
    Random? random,
  }) {
    final r = random ?? Random.secure();
    final salt = Uint8List.fromList([
      for (var i = 0; i < 16; i++) r.nextInt(256),
    ]);
    return HiddenLock(
      salt: salt,
      hash: pbkdf2(password, salt, rounds),
      rounds: rounds,
      biometric: biometric,
    );
  }

  bool verify(String password) {
    final h = pbkdf2(password, salt, rounds);
    if (h.length != hash.length) return false;
    // 逐字节比完，不在第一个不同处提前返回
    var diff = 0;
    for (var i = 0; i < h.length; i++) {
      diff |= h[i] ^ hash[i];
    }
    return diff == 0;
  }

  HiddenLock withBiometric(bool on) =>
      HiddenLock(salt: salt, hash: hash, rounds: rounds, biometric: on);

  Map<String, Object?> toJson() => {
    'v': 1,
    'salt': base64Encode(salt),
    'hash': base64Encode(hash),
    'rounds': rounds,
    'bio': biometric,
  };

  /// 读不懂时为 null（当成没设过密码）
  static HiddenLock? fromJson(Object? json) {
    if (json is! Map) return null;
    try {
      final salt = base64Decode(json['salt'] as String);
      final hash = base64Decode(json['hash'] as String);
      final rounds = (json['rounds'] as num).toInt();
      if (salt.isEmpty || hash.isEmpty || rounds < 1) return null;
      return HiddenLock(
        salt: salt,
        hash: hash,
        rounds: rounds,
        biometric: json['bio'] == true,
      );
    } on Object {
      return null;
    }
  }
}

/// PBKDF2-HMAC-SHA256，只取第一块（32 字节）。密码按 UTF-8 编码，任何字符都可以
Uint8List pbkdf2(String password, List<int> salt, int rounds) {
  final mac = Hmac(sha256, utf8.encode(password));
  var u = mac.convert([...salt, 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < rounds; i++) {
    u = mac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// 隐藏书单的密码（还没设时为 null）
class HiddenLockController extends AsyncNotifier<HiddenLock?> {
  static const key = 'hidden.lock';

  @override
  Future<HiddenLock?> build() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    if (raw == null) return null;
    try {
      return HiddenLock.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> _save(HiddenLock lock) async {
    state = AsyncData(lock);
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, jsonEncode(lock.toJson()));
  }

  /// 设密码、改密码（面容 / 指纹的开关不变）
  Future<void> setPassword(String password) async {
    final old = state.value ?? await future;
    await _save(
      HiddenLock.create(password, biometric: old?.biometric ?? false),
    );
  }

  Future<bool> verify(String password) async {
    final lock = state.value ?? await future;
    return lock != null && lock.verify(password);
  }

  Future<void> setBiometric(bool on) async {
    final lock = state.value ?? await future;
    if (lock != null) await _save(lock.withBiometric(on));
  }
}

final hiddenLockProvider =
    AsyncNotifierProvider<HiddenLockController, HiddenLock?>(
      HiddenLockController.new,
    );

/// 隐藏书单现在解开着没有（只在内存里）。离开隐藏书单、App 退到后台时锁上
class HiddenUnlocked extends Notifier<bool> {
  @override
  bool build() => false;

  void unlock() => state = true;

  void lock() {
    // 离开隐藏书单时延后一下才锁，那时整个 App 可能已经关了
    if (ref.mounted) state = false;
  }
}

final hiddenUnlockedProvider = NotifierProvider<HiddenUnlocked, bool>(
  HiddenUnlocked.new,
);

/// 手机自己的身份验证（面容、指纹、锁屏密码）：忘了密码时验证后重设，也可以用来解开隐藏书单
class DeviceAuth {
  DeviceAuth([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  /// 正在验证：系统的验证界面会让 App 短暂进后台（安卓输锁屏密码是另一个页面），这时不要锁上
  bool get busy => _busy;
  var _busy = false;

  /// 安卓 8 及以下的指纹对话框要求 AppCompat 主题（不然会闪退），App 的主题不是，那些版本上不用
  Future<bool> _platformOk() async {
    if (Platform.isIOS) return true;
    if (!Platform.isAndroid) return false;
    final sdk = await PlatformInfo.androidSdk();
    return sdk != null && sdk >= 28;
  }

  /// 能不能用手机验证身份（设了锁屏密码）
  Future<bool> supported() async {
    try {
      return await _platformOk() && await _auth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  /// 有没有录好的面容或指纹
  Future<bool> hasBiometrics() async {
    try {
      if (!await _platformOk() || !await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Object {
      return false;
    }
  }

  /// 弹出系统的验证；[biometricOnly] 时只认面容 / 指纹（解锁时用），否则也可以输锁屏密码（忘了密码时用）
  Future<bool> authenticate(String reason, {bool biometricOnly = false}) async {
    _busy = true;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: biometricOnly,
        persistAcrossBackgrounding: true,
      );
    } on Object {
      return false;
    } finally {
      // 验证界面关掉以后，系统还会补发一两次前后台切换
      Timer(const Duration(seconds: 1), () => _busy = false);
    }
  }
}

final deviceAuthProvider = Provider<DeviceAuth>((ref) => DeviceAuth());
