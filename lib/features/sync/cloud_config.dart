import 'dart:convert';
import 'dart:io';

import '../../data/app_paths.dart';
import 's3_backend.dart';
import 'sync_backend.dart';
import 'webdav_backend.dart';

enum CloudKind { webdav, s3 }

/// 网盘同步的设置：同步到哪里、账号密码、要不要传书籍文件。
class CloudConfig {
  const CloudConfig({
    required this.kind,
    required this.url,
    required this.user,
    required this.secret,
    this.bucket = '',
    this.region = '',
    this.pathStyle,
    this.trustCertificate = false,
    this.syncFiles = false,
  });

  final CloudKind kind;

  /// WebDAV 地址；S3 的服务地址（Endpoint）
  final String url;

  /// WebDAV 用户名；S3 的 Access Key ID
  final String user;

  /// WebDAV 密码（坚果云是"应用密码"）；S3 的 Secret Access Key
  final String secret;

  /// S3 存储桶
  final String bucket;

  /// S3 区域（R2 填 auto；不填按 us-east-1）
  final String region;

  /// S3 路径风格；null 表示按服务地址自动判断
  final bool? pathStyle;

  /// 信任这台服务器的自签名证书（NAS）
  final bool trustCertificate;

  /// 同步书籍文件（只在 Wi-Fi 下传）
  final bool syncFiles;

  /// 同步数据放在网盘里的哪个文件夹
  static const folder = '大备读书';

  Uri? get uri {
    final u = Uri.tryParse(url.trim());
    if (u == null || !u.hasScheme || u.host.isEmpty) return null;
    if (u.scheme != 'https' && u.scheme != 'http') return null;
    return u;
  }

  /// 能不能用（地址格式、必填的都有）
  bool get valid =>
      uri != null &&
      user.trim().isNotEmpty &&
      secret.isNotEmpty &&
      (kind == CloudKind.webdav || bucket.trim().isNotEmpty);

  /// 不加密的 http：只建议在家里的局域网用
  bool get plainHttp => uri?.scheme == 'http';

  /// 同步到的是哪里（换了地方要从头同步）
  String get target =>
      [kind.name, uri?.toString() ?? url, bucket.trim(), user.trim()].join('|');

  /// 显示用：服务器地址 + 存储桶
  String get label {
    final host = uri?.host ?? url;
    return kind == CloudKind.s3 ? '$host · ${bucket.trim()}' : host;
  }

  SyncBackend backend() {
    final u = uri;
    if (u == null) throw const SyncFailure(SyncProblem.badConfig);
    return switch (kind) {
      CloudKind.webdav => WebDavBackend(
        url: u,
        user: user.trim(),
        password: secret,
        root: folder,
        trustCertificate: trustCertificate,
      ),
      CloudKind.s3 => S3Backend(
        endpoint: u,
        region: region.trim().isEmpty ? 'us-east-1' : region.trim(),
        bucket: bucket.trim(),
        accessKey: user.trim(),
        secretKey: secret,
        root: folder,
        pathStyle: pathStyle,
        trustCertificate: trustCertificate,
      ),
    };
  }

  CloudConfig copyWith({bool? syncFiles}) => CloudConfig(
    kind: kind,
    url: url,
    user: user,
    secret: secret,
    bucket: bucket,
    region: region,
    pathStyle: pathStyle,
    trustCertificate: trustCertificate,
    syncFiles: syncFiles ?? this.syncFiles,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'url': url.trim(),
    'user': user.trim(),
    'secret': secret,
    'bucket': bucket.trim(),
    'region': region.trim(),
    'pathStyle': pathStyle,
    'trustCertificate': trustCertificate,
    'syncFiles': syncFiles,
  };

  static CloudConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = CloudKind.values.asNameMap()[json['kind']];
    String str(String k) => json[k] is String ? json[k] as String : '';
    if (kind == null) return null;
    return CloudConfig(
      kind: kind,
      url: str('url'),
      user: str('user'),
      secret: str('secret'),
      bucket: str('bucket'),
      region: str('region'),
      pathStyle: json['pathStyle'] is bool ? json['pathStyle'] as bool : null,
      trustCertificate: json['trustCertificate'] == true,
      syncFiles: json['syncFiles'] == true,
    );
  }
}

/// 设置存在 App 私有目录的一个文件里，不放数据库：
/// 备份文件是数据库的完整副本，放数据库里密码就会跟着备份出去。
class CloudConfigFile {
  CloudConfigFile(this.paths);

  final AppPaths paths;

  File get _file => File(paths.abs('sync/cloud.json'));

  Future<CloudConfig?> load() async {
    final f = _file;
    if (!f.existsSync()) return null;
    try {
      return CloudConfig.fromJson(jsonDecode(await f.readAsString()));
    } on FormatException {
      return null;
    }
  }

  Future<void> save(CloudConfig c) async {
    final f = _file;
    await f.parent.create(recursive: true);
    // 先写临时文件再改名：写到一半退出不会留下坏文件
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(c.toJson()), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> clear() async {
    final f = _file;
    if (f.existsSync()) await f.delete();
  }
}
