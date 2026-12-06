import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// 网盘同步用到的存储：只要四种操作（列出、读、写、删），WebDAV 和 S3 兼容存储各实现一份。
///
/// 路径都是相对同步根目录的，用 `/` 分隔，例如 `devices/abc/info.json`；目录以 `/` 结尾也可以不写。
abstract class SyncBackend {
  /// 列出 [dir] 下一层的文件和文件夹；目录不存在时返回空列表。
  Future<List<RemoteEntry>> list(String dir);

  /// 读一个文件；不存在返回 null。
  Future<Uint8List?> get(String path);

  /// 写一个文件（需要的上级目录自动建好）。
  Future<void> put(String path, Uint8List bytes);

  /// 删一个文件；本来就没有也算成功。
  Future<void> delete(String path);

  /// 上传本机的大文件（书籍文件），边读边传，不整个读进内存。
  Future<void> putFile(String path, File file, {void Function(int)? onBytes});

  /// 下载到本机文件；不存在返回 false。
  Future<bool> getToFile(String path, File to, {void Function(int)? onBytes});

  /// 最近一次响应里服务器的时间（HTTP Date 头）：用来发现手机时间不准。
  DateTime? get serverTime;

  /// 这次收到服务器时间时，本机的时间
  DateTime? get serverTimeAt;

  void close();
}

class RemoteEntry {
  const RemoteEntry(this.name, {this.isDir = false, this.size});

  final String name;
  final bool isDir;
  final int? size;

  @override
  String toString() => isDir ? '$name/' : '$name ($size)';
}

/// 同步失败的原因（界面上按这个显示中文说明）
enum SyncProblem {
  /// 连不上（没网、地址不对、超时）
  network,

  /// 账号或密码（密钥）不对
  auth,

  /// 没有权限（S3 密钥没给这个存储桶权限、WebDAV 目录只读）
  forbidden,

  /// 存储桶或 WebDAV 地址不存在
  notFound,

  /// 空间满了
  quota,

  /// 请求太频繁，被服务商限流（坚果云免费版有每小时次数限制）
  busy,

  /// 证书不受信任（NAS 常用自签名证书）
  certificate,

  /// 手机时间和服务器差太多（S3 会直接拒绝）
  clock,

  /// S3 区域填得不对
  region,

  /// 服务器出错
  server,

  /// 云端的同步数据来自更新版本的 App
  tooNew,

  /// 填的地址格式不对
  badConfig,
}

class SyncFailure implements Exception {
  const SyncFailure(this.problem, [this.detail]);

  final SyncProblem problem;

  /// 服务器返回的状态码或错误码，显示在说明后面，方便对照服务商文档
  final String? detail;

  @override
  String toString() =>
      'SyncFailure(${problem.name}${detail == null ? '' : ': $detail'})';
}

/// 一次 HTTP 响应（小文件：正文整个读进来）
class HttpReply {
  const HttpReply(this.status, this.headers, this.body);

  final int status;
  final HttpHeaders headers;
  final Uint8List body;

  bool get ok => status >= 200 && status < 300;
}

/// WebDAV、S3 共用的 HTTP 部分：超时、证书、服务器时间、网络错误的归类。
abstract class HttpSyncBackend implements SyncBackend {
  HttpSyncBackend({required Uri base, bool trustCertificate = false})
    : _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..idleTimeout = const Duration(seconds: 20)
        ..userAgent = 'DabeiReader-Sync' {
    // 自签名证书：只信任填的这台服务器，别的地址照常检查
    if (trustCertificate) {
      final host = base.host;
      _client.badCertificateCallback = (cert, h, port) => h == host;
    }
  }

  final HttpClient _client;

  /// 小请求最多等多久
  static const requestTimeout = Duration(seconds: 45);

  /// 传文件时多久没有进展算断开
  static const stallTimeout = Duration(seconds: 60);

  DateTime? _serverTime;
  DateTime? _serverTimeAt;

  @override
  DateTime? get serverTime => _serverTime;

  @override
  DateTime? get serverTimeAt => _serverTimeAt;

  /// 发一个请求。[body] 是字节或文件；[headers] 原样加上。
  Future<HttpReply> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    Uint8List? body,
    File? file,
    void Function(int)? onBytes,
    File? saveTo,
  }) async {
    try {
      final req = await _client.openUrl(method, uri);
      req.followRedirects = method == 'GET' && saveTo == null;
      headers.forEach(req.headers.set);
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      } else if (file != null) {
        req.contentLength = await file.length();
        var sent = 0;
        await req.addStream(
          file.openRead().map((chunk) {
            sent += chunk.length;
            onBytes?.call(sent);
            return chunk;
          }),
        );
      } else {
        req.contentLength = 0;
      }
      final res = await req.close().timeout(
        file != null ? const Duration(minutes: 10) : requestTimeout,
      );
      _noteDate(res.headers);
      if (saveTo != null && res.statusCode >= 200 && res.statusCode < 300) {
        final sink = saveTo.openWrite();
        var got = 0;
        try {
          await sink.addStream(
            res.timeout(stallTimeout).map((chunk) {
              got += chunk.length;
              onBytes?.call(got);
              return chunk;
            }),
          );
        } finally {
          await sink.close();
        }
        return HttpReply(res.statusCode, res.headers, Uint8List(0));
      }
      final b = BytesBuilder(copy: false);
      await res.timeout(stallTimeout).forEach(b.add);
      return HttpReply(res.statusCode, res.headers, b.takeBytes());
    } on HandshakeException catch (e) {
      throw SyncFailure(SyncProblem.certificate, e.message);
    } on TlsException catch (e) {
      throw SyncFailure(SyncProblem.certificate, e.message);
    } on SocketException catch (e) {
      throw SyncFailure(SyncProblem.network, e.osError?.message ?? e.message);
    } on HttpException catch (e) {
      throw SyncFailure(SyncProblem.network, e.message);
    } on TimeoutException {
      throw const SyncFailure(SyncProblem.network, 'timeout');
    }
  }

  void _noteDate(HttpHeaders h) {
    final raw = h.value(HttpHeaders.dateHeader);
    if (raw == null) return;
    try {
      _serverTime = HttpDate.parse(raw);
      _serverTimeAt = DateTime.now();
    } on HttpException {
      // 格式不对就不看
    }
  }

  @override
  void close() => _client.close(force: true);
}

/// 把 [path] 拆成段（去掉空段）
List<String> pathSegments(String path) => [
  for (final s in path.split('/'))
    if (s.isNotEmpty) s,
];

/// XML 里的转义字符还原（WebDAV、S3 的列表都是 XML；不为此引入 XML 库）
String xmlUnescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(
      RegExp('&#(x?)([0-9a-fA-F]+);'),
      (m) =>
          String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)),
    )
    .replaceAll('&amp;', '&');

/// 按状态码归类常见错误（两种存储通用的部分）
SyncFailure failureForStatus(int status, [String? code]) {
  final detail = code == null ? '$status' : '$status $code';
  return switch (status) {
    401 => SyncFailure(SyncProblem.auth, detail),
    403 => SyncFailure(SyncProblem.forbidden, detail),
    404 => SyncFailure(SyncProblem.notFound, detail),
    507 => SyncFailure(SyncProblem.quota, detail),
    429 || 503 => SyncFailure(SyncProblem.busy, detail),
    _ => SyncFailure(SyncProblem.server, detail),
  };
}
