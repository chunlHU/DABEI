import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'sync_backend.dart';

/// WebDAV（坚果云、Nextcloud、群晖 / 威联通等 NAS）。
///
/// 各家实现不完全一样，这里只用最基本的几样：PROPFIND（Depth: 1）、GET、PUT、DELETE、MKCOL；
/// 不用锁、不用 MOVE / COPY。PUT 时上级目录不存在，有的返回 409、有的返回 404，都按"先建目录再写"处理。
class WebDavBackend extends HttpSyncBackend {
  WebDavBackend({
    required Uri url,
    required this.user,
    required this.password,
    required this.root,
    super.trustCertificate,
  }) : base = _withSlash(url),
       super(base: url);

  /// 用户填的 WebDAV 地址，例如 `https://dav.jianguoyun.com/dav/`
  final Uri base;
  final String user;
  final String password;

  /// 同步数据放在哪个文件夹里（相对 [base]）
  final String root;

  /// 这次已经确认存在的目录（少发 MKCOL）
  final _dirs = <String>{};

  static Uri _withSlash(Uri u) =>
      u.path.endsWith('/') ? u : u.replace(path: '${u.path}/');

  Map<String, String> get _auth => {
    HttpHeaders.authorizationHeader:
        'Basic ${base64Encode(utf8.encode('$user:$password'))}',
  };

  /// 相对路径 → 完整地址（每一段都转义，中文、空格都没问题）
  Uri _uri(String path, {bool dir = false}) {
    final segs = [...pathSegments(root), ...pathSegments(path)];
    final enc = segs.map(Uri.encodeComponent).join('/');
    return base.replace(
      path: '${base.path}$enc${dir && segs.isNotEmpty ? '/' : ''}',
    );
  }

  @override
  Future<List<RemoteEntry>> list(String dir) async {
    final uri = _uri(dir, dir: true);
    final r = await send(
      'PROPFIND',
      uri,
      headers: {
        ..._auth,
        'Depth': '1',
        HttpHeaders.contentTypeHeader: 'application/xml; charset=utf-8',
      },
      body: utf8.encode(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<d:propfind xmlns:d="DAV:"><d:prop>'
        '<d:resourcetype/><d:getcontentlength/>'
        '</d:prop></d:propfind>',
      ),
    );
    if (r.status == 404) return const [];
    if (r.status != 207 && !r.ok) throw failureForStatus(r.status);
    return parsePropfind(utf8.decode(r.body, allowMalformed: true), uri.path);
  }

  /// 解析 PROPFIND 的结果。各家的命名空间前缀不一样（d:、D:、lp1: 或者没有），只认标签名。
  static List<RemoteEntry> parsePropfind(String xml, String selfPath) {
    String norm(String p) {
      var s = Uri.decodeComponent(p);
      while (s.endsWith('/')) {
        s = s.substring(0, s.length - 1);
      }
      return s;
    }

    final self = norm(selfPath);
    final out = <RemoteEntry>[];
    final response = RegExp(
      r'<(?:[\w-]+:)?response\b[^>]*>(.*?)</(?:[\w-]+:)?response>',
      dotAll: true,
    );
    final hrefRe = RegExp(
      r'<(?:[\w-]+:)?href\b[^>]*>(.*?)</(?:[\w-]+:)?href>',
      dotAll: true,
    );
    final collection = RegExp(r'<(?:[\w-]+:)?collection\b');
    final length = RegExp(r'<(?:[\w-]+:)?getcontentlength\b[^>]*>\s*(\d+)\s*<');
    for (final m in response.allMatches(xml)) {
      final block = m[1]!;
      final href = hrefRe.firstMatch(block)?[1];
      if (href == null) continue;
      final raw = xmlUnescape(href.trim());
      // 有的返回完整地址，有的只返回路径
      final path = norm(Uri.tryParse(raw)?.path ?? raw);
      if (path == self || path.isEmpty) continue;
      final name = path.substring(path.lastIndexOf('/') + 1);
      if (name.isEmpty) continue;
      out.add(
        RemoteEntry(
          name,
          isDir: collection.hasMatch(block),
          size: int.tryParse(length.firstMatch(block)?[1] ?? ''),
        ),
      );
    }
    return out;
  }

  @override
  Future<Uint8List?> get(String path) async {
    final r = await send('GET', _uri(path), headers: _auth);
    if (r.status == 404) return null;
    if (!r.ok) throw failureForStatus(r.status);
    return r.body;
  }

  @override
  Future<bool> getToFile(
    String path,
    File to, {
    void Function(int)? onBytes,
  }) async {
    final r = await send(
      'GET',
      _uri(path),
      headers: _auth,
      saveTo: to,
      onBytes: onBytes,
    );
    if (r.status == 404) return false;
    if (!r.ok) throw failureForStatus(r.status);
    return true;
  }

  @override
  Future<void> put(String path, Uint8List bytes) =>
      _put(path, (uri) => send('PUT', uri, headers: _auth, body: bytes));

  @override
  Future<void> putFile(String path, File file, {void Function(int)? onBytes}) =>
      _put(
        path,
        (uri) => send(
          'PUT',
          uri,
          headers: {
            ..._auth,
            HttpHeaders.contentTypeHeader: 'application/octet-stream',
          },
          file: file,
          onBytes: onBytes,
        ),
      );

  Future<void> _put(String path, Future<HttpReply> Function(Uri) go) async {
    final parent = _parent(path);
    if (parent.isNotEmpty && !_dirs.contains(parent)) {
      await _mkdirs(parent);
    }
    final uri = _uri(path);
    var r = await go(uri);
    if (r.status == 409 || r.status == 404) {
      // 目录被别人删了：重新建一次
      _dirs.clear();
      await _mkdirs(parent);
      r = await go(uri);
    }
    if (!r.ok) throw failureForStatus(r.status);
  }

  static String _parent(String path) {
    final segs = pathSegments(path);
    return segs.length <= 1 ? '' : segs.sublist(0, segs.length - 1).join('/');
  }

  /// 从根目录起一层层建（MKCOL 不会自动建上级）
  Future<void> _mkdirs(String dir) async {
    final segs = ['', ...pathSegments(dir)];
    for (var i = 0; i < segs.length; i++) {
      final d = segs.sublist(1, i + 1).join('/');
      if (_dirs.contains(d)) continue;
      final r = await send('MKCOL', _uri(d, dir: true), headers: _auth);
      // 201 新建；405 已经有了；有的服务器对已存在的返回 301 / 409
      if (r.ok || r.status == 405 || r.status == 301 || r.status == 409) {
        _dirs.add(d);
        continue;
      }
      throw failureForStatus(r.status);
    }
  }

  @override
  Future<void> delete(String path) async {
    final r = await send('DELETE', _uri(path), headers: _auth);
    if (r.ok || r.status == 404) return;
    throw failureForStatus(r.status);
  }
}
