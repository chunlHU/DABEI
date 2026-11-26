import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../app/strings.dart';
import 'sync_models.dart';

/// 接口出错。[message] 是可以直接给用户看的中文。
class ApiException implements Exception {
  const ApiException(this.message, {this.code, this.status});

  /// 连不上服务器（没网、地址不对、服务器没开）
  ApiException.network() : this(S.syncErrorNetwork, code: 'network');

  final String message;
  final String? code;
  final int? status;

  /// 登录过期（刷新令牌也不行了），要重新登录
  bool get unauthorized => status == 401;
  bool get network => code == 'network';

  @override
  String toString() => 'ApiException($status $code: $message)';
}

/// 登录令牌（存在本机数据库里，见 [AccountController]）
class Tokens {
  const Tokens(this.access, this.refresh);

  final String access;
  final String refresh;
}

/// 登录结果
class LoginResult {
  const LoginResult({
    required this.tokens,
    required this.phone,
    required this.isNew,
  });

  final Tokens tokens;

  /// 打码的手机号 138****8000
  final String phone;
  final bool isNew;
}

/// 同步服务器的接口。只发元数据，书籍文件和正文永远不上传。
///
/// 访问令牌过期时自动用刷新令牌换一对新的（[onTokens] 保存），再重试一次；刷新也不行就抛出 401。
class SyncApi implements SyncTransport {
  SyncApi(
    String baseUrl, {
    this._tokens,
    this.onTokens,
    HttpClient? client,
    this.timeout = const Duration(seconds: 30),
  }) : base = normalizeServer(baseUrl),
       _http = client ?? (HttpClient()..connectionTimeout = _connectTimeout);

  static const _connectTimeout = Duration(seconds: 8);

  final String base;
  final Duration timeout;

  /// 令牌换新了（保存起来；null 表示登录失效）
  final FutureOr<void> Function(Tokens? tokens)? onTokens;
  final HttpClient _http;
  Tokens? _tokens;
  Future<bool>? _refreshing;

  Tokens? get tokens => _tokens;

  /// "192.168.1.5:8080" → "http://192.168.1.5:8080"；去掉末尾的 /
  static String normalizeServer(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return s;
    if (!s.contains('://')) s = 'http://$s';
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  void close() => _http.close(force: true);

  // ---------------- 接口 ----------------

  /// 服务器是否正常；返回是否是开发模式（验证码固定）
  Future<bool> health() async =>
      (await _send('GET', '/v1/health'))['devCode'] == true;

  /// 获取验证码；返回多少秒后可以再获取
  Future<int> sendCode(String phone) async =>
      ((await _send(
                'POST',
                '/v1/auth/sms/send',
                body: {'phone': phone},
              ))['retryAfter']
              as num?)
          ?.toInt() ??
      60;

  Future<LoginResult> verify(String phone, String code) async {
    final r = await _send(
      'POST',
      '/v1/auth/sms/verify',
      body: {'phone': phone, 'code': code, 'device': Platform.operatingSystem},
    );
    final tokens = Tokens(
      r['accessToken'] as String,
      r['refreshToken'] as String,
    );
    _tokens = tokens;
    final user = (r['user'] as Map?) ?? const {};
    return LoginResult(
      tokens: tokens,
      phone: user['phone'] as String? ?? '',
      isNew: user['isNew'] == true,
    );
  }

  Future<void> logout() async {
    await _send('POST', '/v1/auth/logout', body: const {}, auth: true);
    _tokens = null;
  }

  /// 注销账号：删除云端全部数据
  Future<void> deleteAccount() async {
    await _send('DELETE', '/v1/account', auth: true);
    _tokens = null;
  }

  @override
  Future<PushResult> push(List<SyncChange> changes) async {
    final r = await _send(
      'POST',
      '/v1/sync/push',
      body: {
        'changes': [for (final c in changes) c.toJson()],
      },
      auth: true,
    );
    return PushResult(
      accepted: (r['accepted'] as num?)?.toInt() ?? 0,
      conflicts: [
        for (final c in (r['conflicts'] as List?) ?? const [])
          ?SyncChange.fromJson(c),
      ],
    );
  }

  @override
  Future<PullPage> pull(int cursor) async {
    final r = await _send('GET', '/v1/sync/pull?cursor=$cursor', auth: true);
    return PullPage(
      changes: [
        for (final c in (r['changes'] as List?) ?? const [])
          ?SyncChange.fromJson(c),
      ],
      cursor: (r['cursor'] as num?)?.toInt() ?? cursor,
      more: r['more'] == true,
      reset: r['reset'] == true,
    );
  }

  // ---------------- 请求 ----------------

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? body,
    bool auth = false,
    bool retried = false,
  }) async {
    if (base.isEmpty) throw ApiException(S.syncNoServer);
    final Uri uri;
    try {
      uri = Uri.parse('$base$path');
      if (!uri.hasAuthority) throw const FormatException();
    } on FormatException {
      throw ApiException(S.syncBadServer);
    }
    if (auth && _tokens == null) {
      throw ApiException(S.syncLoginExpired, status: 401);
    }
    final (status, json) = await _raw(
      method,
      uri,
      body,
      auth ? _tokens!.access : null,
    );
    if (status == 401 && auth && !retried) {
      if (await _refresh()) {
        return _send(method, path, body: body, auth: true, retried: true);
      }
      throw ApiException(S.syncLoginExpired, status: 401);
    }
    if (status < 200 || status >= 300) {
      throw ApiException(
        json['message'] as String? ?? S.syncErrorServer(status),
        code: json['error'] as String?,
        status: status,
      );
    }
    return json;
  }

  /// 用刷新令牌换一对新令牌（同时只换一次）。换不了返回 false，并通知登录失效。
  Future<bool> _refresh() => _refreshing ??= () async {
    try {
      final t = _tokens;
      if (t == null) return false;
      final (status, json) = await _raw(
        'POST',
        Uri.parse('$base/v1/auth/refresh'),
        {'refreshToken': t.refresh},
        null,
      );
      if (status == 200) {
        _tokens = Tokens(
          json['accessToken'] as String,
          json['refreshToken'] as String,
        );
        await onTokens?.call(_tokens);
        return true;
      }
      if (status == 401) {
        _tokens = null;
        await onTokens?.call(null);
      }
      return false;
    } finally {
      _refreshing = null;
    }
  }();

  Future<(int, Map<String, dynamic>)> _raw(
    String method,
    Uri uri,
    Object? body,
    String? token,
  ) async {
    try {
      return await () async {
        final req = await _http.openUrl(method, uri);
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        if (token != null) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (body != null) {
          final bytes = utf8.encode(jsonEncode(body));
          req.headers.contentType = ContentType.json;
          req.contentLength = bytes.length;
          req.add(bytes);
        }
        final res = await req.close();
        final text = await res.transform(utf8.decoder).join();
        Map<String, dynamic> json = const {};
        if (text.isNotEmpty) {
          try {
            final v = jsonDecode(text);
            if (v is Map<String, dynamic>) json = v;
          } on FormatException {
            // 不是 JSON（地址填成了别的网站）
            throw ApiException(S.syncNotOurServer);
          }
        }
        return (res.statusCode, json);
      }().timeout(timeout);
    } on ApiException {
      rethrow;
    } on SocketException {
      throw ApiException.network();
    } on HandshakeException {
      throw ApiException.network();
    } on HttpException {
      throw ApiException.network();
    } on TimeoutException {
      throw ApiException.network();
    }
  }
}
