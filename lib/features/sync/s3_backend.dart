import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'sync_backend.dart';

/// S3 兼容的对象存储（AWS S3、Cloudflare R2、阿里云 OSS、腾讯云 COS、MinIO 等）。
///
/// 用 AWS 签名第 4 版（SigV4）；只用 GetObject、PutObject、DeleteObject、ListObjectsV2。
/// 存储桶要用户自己建好，建议给大备读书单独建一个只能访问这个存储桶的密钥。
class S3Backend extends HttpSyncBackend {
  S3Backend({
    required Uri endpoint,
    required this.region,
    required this.bucket,
    required this.accessKey,
    required this.secretKey,
    required this.root,
    bool? pathStyle,
    super.trustCertificate,
  }) : endpoint = endpoint.replace(path: ''),
       pathStyle = pathStyle ?? defaultPathStyle(endpoint),
       super(base: endpoint);

  /// 例如 `https://s3.us-east-1.amazonaws.com`、`https://oss-cn-hangzhou.aliyuncs.com`
  final Uri endpoint;
  final String region;
  final String bucket;
  final String accessKey;
  final String secretKey;

  /// 同步数据放在存储桶里的哪个前缀下
  final String root;

  /// 路径风格（`endpoint/bucket/key`）还是虚拟主机风格（`bucket.endpoint/key`）。
  /// 阿里云 OSS、腾讯云 COS 只认虚拟主机风格；MinIO、用 IP 地址的自建存储一般只认路径风格。
  final bool pathStyle;

  /// 大的云服务商用虚拟主机风格，其他（自建、IP 地址、带端口的）用路径风格
  static bool defaultPathStyle(Uri endpoint) {
    final h = endpoint.host.toLowerCase();
    const virtual = [
      'amazonaws.com',
      'aliyuncs.com',
      'myqcloud.com',
      'volces.com',
      'bcebos.com',
    ];
    return !virtual.any(h.endsWith);
  }

  String _key(String path) =>
      [...pathSegments(root), ...pathSegments(path)].join('/');

  Uri _objectUri(String key, [Map<String, String> query = const {}]) {
    final host = pathStyle ? endpoint.host : '$bucket.${endpoint.host}';
    final path = pathStyle ? '/$bucket/$key' : '/$key';
    final q = canonicalQuery(query);
    final port = endpoint.hasPort ? ':${endpoint.port}' : '';
    return Uri.parse(
      '${endpoint.scheme}://$host$port${encodePath(path)}${q.isEmpty ? '' : '?$q'}',
    );
  }

  Future<HttpReply> _signed(
    String method,
    Uri uri, {
    Uint8List? body,
    File? file,
    String? payloadHash,
    Map<String, String> extra = const {},
    void Function(int)? onBytes,
    File? saveTo,
  }) {
    final now = _clock();
    final hash = payloadHash ?? sha256.convert(body ?? const []).toString();
    final headers = signRequest(
      method: method,
      uri: uri,
      region: region,
      accessKey: accessKey,
      secretKey: secretKey,
      payloadHash: hash,
      now: now,
      extra: extra,
    );
    return send(
      method,
      uri,
      headers: headers,
      body: body,
      file: file,
      onBytes: onBytes,
      saveTo: saveTo,
    );
  }

  /// 签名用的时间：手机时间和服务器差太多时（S3 只容 15 分钟），用服务器时间纠正
  DateTime _clock() {
    final st = serverTime, at = serverTimeAt;
    final now = DateTime.now().toUtc();
    if (st == null || at == null) return now;
    final skew = st.difference(at.toUtc());
    return skew.abs() > const Duration(minutes: 5) ? now.add(skew) : now;
  }

  SyncFailure _failure(HttpReply r) {
    final text = utf8.decode(r.body, allowMalformed: true);
    final code = RegExp('<Code>(.*?)</Code>').firstMatch(text)?[1];
    return switch (code) {
      'InvalidAccessKeyId' ||
      'SignatureDoesNotMatch' ||
      'InvalidSecretKey' => SyncFailure(SyncProblem.auth, code),
      'RequestTimeTooSkewed' => SyncFailure(SyncProblem.clock, code),
      'NoSuchBucket' => SyncFailure(SyncProblem.notFound, code),
      'AuthorizationHeaderMalformed' ||
      'PermanentRedirect' ||
      'IllegalLocationConstraintException' => SyncFailure(
        SyncProblem.region,
        code,
      ),
      'SlowDown' => SyncFailure(SyncProblem.busy, code),
      'QuotaExceeded' => SyncFailure(SyncProblem.quota, code),
      _ when r.status == 301 => const SyncFailure(SyncProblem.region, '301'),
      _ => failureForStatus(r.status, code),
    };
  }

  @override
  Future<List<RemoteEntry>> list(String dir) async {
    var prefix = _key(dir);
    if (prefix.isNotEmpty) prefix = '$prefix/';
    final out = <RemoteEntry>[];
    String? token;
    for (var page = 0; page < 1000; page++) {
      final q = {
        'list-type': '2',
        'prefix': prefix,
        'delimiter': '/',
        'continuation-token': ?token,
      };
      final uri = _objectUri('', q);
      final r = await _signed('GET', uri);
      if (!r.ok) throw _failure(r);
      final xml = utf8.decode(r.body, allowMalformed: true);
      for (final m in RegExp(
        r'<Contents>(.*?)</Contents>',
        dotAll: true,
      ).allMatches(xml)) {
        final key = xmlUnescape(
          RegExp('<Key>(.*?)</Key>', dotAll: true).firstMatch(m[1]!)?[1] ?? '',
        );
        if (!key.startsWith(prefix)) continue;
        final name = key.substring(prefix.length);
        if (name.isEmpty || name.contains('/')) continue;
        final size = RegExp('<Size>(\\d+)</Size>').firstMatch(m[1]!)?[1];
        out.add(RemoteEntry(name, size: int.tryParse(size ?? '')));
      }
      for (final m in RegExp(
        r'<CommonPrefixes>\s*<Prefix>(.*?)</Prefix>',
        dotAll: true,
      ).allMatches(xml)) {
        final p = xmlUnescape(m[1]!);
        if (!p.startsWith(prefix)) continue;
        final name = p.substring(prefix.length).replaceAll('/', '');
        if (name.isNotEmpty) out.add(RemoteEntry(name, isDir: true));
      }
      final truncated = xml.contains('<IsTruncated>true</IsTruncated>');
      token = RegExp('<NextContinuationToken>(.*?)</NextContinuationToken>')
          .firstMatch(xml)?[1];
      if (!truncated || token == null) break;
      token = xmlUnescape(token);
    }
    return out;
  }

  @override
  Future<Uint8List?> get(String path) async {
    final r = await _signed('GET', _objectUri(_key(path)));
    if (r.status == 404) return null;
    if (!r.ok) throw _failure(r);
    return r.body;
  }

  @override
  Future<bool> getToFile(
    String path,
    File to, {
    void Function(int)? onBytes,
  }) async {
    final r = await _signed(
      'GET',
      _objectUri(_key(path)),
      saveTo: to,
      onBytes: onBytes,
    );
    if (r.status == 404) return false;
    if (!r.ok) throw _failure(r);
    return true;
  }

  @override
  Future<void> put(String path, Uint8List bytes) async {
    final r = await _signed('PUT', _objectUri(_key(path)), body: bytes);
    if (!r.ok) throw _failure(r);
  }

  @override
  Future<void> putFile(
    String path,
    File file, {
    void Function(int)? onBytes,
  }) async {
    // 先算整个文件的 SHA-256 放进签名：不是所有兼容存储都支持 UNSIGNED-PAYLOAD
    final abs = file.path;
    final hash = await Isolate.run(
      () async => (await sha256.bind(File(abs).openRead()).first).toString(),
    );
    final r = await _signed(
      'PUT',
      _objectUri(_key(path)),
      file: file,
      payloadHash: hash,
      onBytes: onBytes,
    );
    if (!r.ok) throw _failure(r);
  }

  @override
  Future<void> delete(String path) async {
    final r = await _signed('DELETE', _objectUri(_key(path)));
    if (r.ok || r.status == 404) return;
    throw _failure(r);
  }
}

// ---------------- SigV4 ----------------

/// S3 要求的转义：字母数字和 `-_.~` 以外的每个字节都写成 %XX（大写）
String s3Encode(String s, {bool keepSlash = false}) {
  final out = StringBuffer();
  for (final b in utf8.encode(s)) {
    final c = String.fromCharCode(b);
    final unreserved =
        (b >= 0x30 && b <= 0x39) ||
        (b >= 0x41 && b <= 0x5a) ||
        (b >= 0x61 && b <= 0x7a) ||
        c == '-' ||
        c == '_' ||
        c == '.' ||
        c == '~';
    if (unreserved || (keepSlash && c == '/')) {
      out.write(c);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

String encodePath(String path) => s3Encode(path, keepSlash: true);

/// 按键名排好、转义好的查询串（签名和真正发出去的要一模一样）
String canonicalQuery(Map<String, String> q) {
  final pairs = [
    for (final e in q.entries) (s3Encode(e.key), s3Encode(e.value)),
  ]..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
  return pairs.map((p) => '${p.$1}=${p.$2}').join('&');
}

/// 算出签名，返回要加上的请求头（含 Authorization）。[extra] 里的头也一起签。
Map<String, String> signRequest({
  required String method,
  required Uri uri,
  required String region,
  required String accessKey,
  required String secretKey,
  required String payloadHash,
  required DateTime now,
  Map<String, String> extra = const {},
}) {
  final t = now.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final date = '${t.year}${two(t.month)}${two(t.day)}';
  final amzDate = '${date}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
  final defaultPort =
      (uri.scheme == 'https' && uri.port == 443) ||
      (uri.scheme == 'http' && uri.port == 80);
  final host = defaultPort ? uri.host : '${uri.host}:${uri.port}';
  final headers = <String, String>{
    'host': host,
    'x-amz-content-sha256': payloadHash,
    'x-amz-date': amzDate,
    for (final e in extra.entries) e.key.toLowerCase(): e.value.trim(),
  };
  final names = headers.keys.toList()..sort();
  final signedHeaders = names.join(';');
  final canonicalHeaders = names.map((n) => '$n:${headers[n]}\n').join();
  final canonicalRequest = [
    method,
    uri.path.isEmpty ? '/' : uri.path,
    uri.query,
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join('\n');
  final scope = '$date/$region/s3/aws4_request';
  final stringToSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    scope,
    sha256.convert(utf8.encode(canonicalRequest)).toString(),
  ].join('\n');
  List<int> hmac(List<int> key, String msg) =>
      Hmac(sha256, key).convert(utf8.encode(msg)).bytes;
  final kDate = hmac(utf8.encode('AWS4$secretKey'), date);
  final kRegion = hmac(kDate, region);
  final kService = hmac(kRegion, 's3');
  final kSigning = hmac(kService, 'aws4_request');
  final signature = Hmac(
    sha256,
    kSigning,
  ).convert(utf8.encode(stringToSign)).toString();
  return {
    for (final e in headers.entries)
      if (e.key != 'host') e.key: e.value,
    HttpHeaders.authorizationHeader:
        'AWS4-HMAC-SHA256 Credential=$accessKey/$scope, '
        'SignedHeaders=$signedHeaders, Signature=$signature',
  };
}
