import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dabeidushu/data/app_paths.dart';
import 'package:dabeidushu/features/sync/cloud_sync.dart';
import 'package:dabeidushu/features/sync/s3_backend.dart';
import 'package:dabeidushu/features/sync/sync_backend.dart';
import 'package:dabeidushu/features/sync/sync_store.dart';
import 'package:dabeidushu/features/sync/webdav_backend.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  group('S3 签名（AWS 文档里的例子）', () {
    const key = 'AKIAIOSFODNN7EXAMPLE';
    const secret = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY';
    final at = DateTime.utc(2013, 5, 24);
    final empty = sha256.convert(const []).toString();

    String signature(Map<String, String> h) =>
        RegExp('Signature=(\\w+)').firstMatch(h['authorization']!)![1]!;

    test('GetObject（带 Range）', () {
      final h = signRequest(
        method: 'GET',
        uri: Uri.parse('https://examplebucket.s3.amazonaws.com/test.txt'),
        region: 'us-east-1',
        accessKey: key,
        secretKey: secret,
        payloadHash: empty,
        now: at,
        extra: {'Range': 'bytes=0-9'},
      );
      expect(
        signature(h),
        'f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
      );
      expect(
        h['authorization'],
        contains('SignedHeaders=host;range;x-amz-content-sha256;x-amz-date'),
      );
    });

    test('ListObjects（查询串排序）', () {
      final q = canonicalQuery({'prefix': 'J', 'max-keys': '2'});
      expect(q, 'max-keys=2&prefix=J');
      final h = signRequest(
        method: 'GET',
        uri: Uri.parse('https://examplebucket.s3.amazonaws.com/?$q'),
        region: 'us-east-1',
        accessKey: key,
        secretKey: secret,
        payloadHash: empty,
        now: at,
      );
      expect(
        signature(h),
        '34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7',
      );
    });

    test('中文路径按字节转义', () {
      expect(
        encodePath('/大备读书/a b.json'),
        '/%E5%A4%A7%E5%A4%87%E8%AF%BB%E4%B9%A6/a%20b.json',
      );
      expect(s3Encode('a/b'), 'a%2Fb');
    });

    test('阿里云、腾讯云默认虚拟主机风格，自建的默认路径风格', () {
      expect(
        S3Backend.defaultPathStyle(
          Uri.parse('https://oss-cn-hangzhou.aliyuncs.com'),
        ),
        isFalse,
      );
      expect(
        S3Backend.defaultPathStyle(Uri.parse('http://192.168.1.5:9000')),
        isTrue,
      );
    });
  });

  group('WebDAV 列表解析', () {
    test('不同前缀、完整地址或只有路径、中文名都认', () {
      const xml = '''<?xml version="1.0"?>
<D:multistatus xmlns:D="DAV:">
<D:response><D:href>/dav/%E5%A4%A7%E5%A4%87%E8%AF%BB%E4%B9%A6/devices/</D:href>
<D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response>
<D:response><D:href>https://dav.example.com/dav/%E5%A4%A7%E5%A4%87%E8%AF%BB%E4%B9%A6/devices/abc/</D:href>
<D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response>
<d:response xmlns:d="DAV:"><d:href>/dav/%E5%A4%A7%E5%A4%87%E8%AF%BB%E4%B9%A6/devices/x%20y.json</d:href>
<d:propstat><d:prop><d:resourcetype/><d:getcontentlength>42</d:getcontentlength></d:prop></d:propstat></d:response>
</D:multistatus>''';
      final list = WebDavBackend.parsePropfind(
        xml,
        '/dav/%E5%A4%A7%E5%A4%87%E8%AF%BB%E4%B9%A6/devices/',
      );
      expect(list.map((e) => e.toString()), ['abc/', 'x y.json (42)']);
    });
  });

  group('对着本机的假服务器', () {
    late HttpServer server;
    final store = <String, Uint8List>{};
    final dirs = <String>{'/dav'};
    final methods = <String>[];

    setUp(() async {
      store.clear();
      dirs
        ..clear()
        ..add('/dav');
      methods.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        methods.add('${req.method} ${Uri.decodeFull(req.uri.path)}');
        final body = await req.fold<BytesBuilder>(
          BytesBuilder(),
          (b, c) => b..add(c),
        );
        final res = req.response;
        res.headers.date = DateTime.utc(2030);
        final path = Uri.decodeFull(req.uri.path).replaceAll(RegExp(r'/$'), '');
        String parent(String p) => p.substring(0, p.lastIndexOf('/'));
        if (req.headers.value('authorization') !=
                'Basic ${base64Encode(utf8.encode('me:pw'))}' &&
            path.startsWith('/dav')) {
          res.statusCode = 401;
        } else if (req.method == 'MKCOL') {
          res.statusCode = dirs.contains(path)
              ? 405
              : dirs.contains(parent(path))
              ? 201
              : 409;
          if (res.statusCode != 409) dirs.add(path);
        } else if (req.method == 'PUT') {
          if (!dirs.contains(parent(path))) {
            res.statusCode = 409;
          } else {
            store[path] = body.takeBytes();
            res.statusCode = 201;
          }
        } else if (req.method != 'PUT' && !dirs.contains(parent(path))) {
          // 和坚果云一样：上级目录不存在时回 409（AncestorsNotFound），不是 404
          res.statusCode = 409;
        } else if (req.method == 'GET') {
          final b = store[path];
          if (b == null) {
            res.statusCode = 404;
          } else {
            res.add(b);
          }
        } else if (req.method == 'DELETE') {
          store.remove(path);
          res.statusCode = 204;
        } else if (req.method == 'PROPFIND') {
          final kids = [
            for (final d in dirs)
              if (parent(d) == path)
                '<d:response><d:href>${Uri.encodeFull(d)}/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>',
            for (final f in store.keys)
              if (parent(f) == path)
                '<d:response><d:href>${Uri.encodeFull(f)}</d:href><d:propstat><d:prop><d:getcontentlength>${store[f]!.length}</d:getcontentlength></d:prop></d:propstat></d:response>',
          ];
          if (!dirs.contains(path)) {
            res.statusCode = 404;
          } else {
            res.statusCode = 207;
            res.write(
              '<d:multistatus xmlns:d="DAV:"><d:response><d:href>${Uri.encodeFull(path)}/</d:href></d:response>${kids.join()}</d:multistatus>',
            );
          }
        }
        await res.close();
      });
    });

    tearDown(() => server.close(force: true));

    WebDavBackend dav({String password = 'pw'}) => WebDavBackend(
      url: Uri.parse('http://127.0.0.1:${server.port}/dav'),
      user: 'me',
      password: password,
      root: '大备读书',
    );

    test('WebDAV：自动建目录、读写删、列出；记下服务器时间', () async {
      final d = dav();
      addTearDown(d.close);
      await d.put('devices/abc/changes/1.json.gz', Uint8List.fromList([1, 2]));
      expect(dirs, contains('/dav/大备读书/devices/abc/changes'));
      expect(await d.get('devices/abc/changes/1.json.gz'), [1, 2]);
      expect(await d.get('nope.json'), isNull);
      final list = await d.list('devices');
      expect(list.single.name, 'abc');
      expect(list.single.isDir, isTrue);
      expect(await d.list('devices/abc/changes'), hasLength(1));
      expect(await d.list('没有的目录'), isEmpty);
      await d.delete('devices/abc/changes/1.json.gz');
      expect(await d.list('devices/abc/changes'), isEmpty);
      expect(d.serverTime, DateTime.utc(2030));
    });

    test('坚果云式的 409：第一次连接（文件夹还没建）能完整同步一次', () async {
      final d = dav();
      addTearDown(d.close);
      expect(await d.get('sync.json'), isNull);
      expect(await d.list('devices'), isEmpty);
      await d.delete('devices/x/info.json');
      final db = createTestDatabase();
      final tmp = Directory.systemTemp.createTempSync('dav_sync_');
      addTearDown(() async {
        await db.close();
        tmp.deleteSync(recursive: true);
      });
      final local = SyncStore(db, AppPaths(tmp.path));
      await local.start();
      await CloudSync(local, d).checkRoot();
      final r = await CloudSync(local, d).run();
      expect(r.pushed, 0);
      expect(dirs, contains('/dav/大备读书'));
      expect(store.keys, containsAll(['/dav/大备读书/sync.json']));
      expect(store.keys.where((k) => k.endsWith('/info.json')), hasLength(1));
    });

    test('地址本身不存在：报找不到', () async {
      final d = WebDavBackend(
        url: Uri.parse('http://127.0.0.1:${server.port}/dav/no/such'),
        user: 'me',
        password: 'pw',
        root: '大备读书',
      );
      addTearDown(d.close);
      await expectLater(
        d.put('sync.json', Uint8List.fromList([1])),
        throwsA(
          isA<SyncFailure>().having(
            (f) => f.problem,
            'p',
            SyncProblem.notFound,
          ),
        ),
      );
    });

    test('WebDAV：传文件、下载到文件', () async {
      final d = dav();
      addTearDown(d.close);
      final tmp = Directory.systemTemp.createTempSync('dav_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final src = File('${tmp.path}/a.txt')..writeAsStringSync('正文');
      await d.putFile('files/v1-x.txt', src);
      final to = File('${tmp.path}/b.txt');
      expect(await d.getToFile('files/v1-x.txt', to), isTrue);
      expect(to.readAsStringSync(), '正文');
      expect(await d.getToFile('files/none.txt', to), isFalse);
    });

    test('WebDAV：密码不对报 auth', () async {
      final d = dav(password: 'wrong');
      addTearDown(d.close);
      await expectLater(
        d.get('sync.json'),
        throwsA(
          isA<SyncFailure>().having((f) => f.problem, 'p', SyncProblem.auth),
        ),
      );
    });

    test('连不上：报 network', () async {
      final d = WebDavBackend(
        url: Uri.parse('http://127.0.0.1:1/dav'),
        user: 'me',
        password: 'pw',
        root: 'x',
      );
      addTearDown(d.close);
      await expectLater(
        d.get('sync.json'),
        throwsA(
          isA<SyncFailure>().having((f) => f.problem, 'p', SyncProblem.network),
        ),
      );
    });
  });

  group('S3 对着假服务器', () {
    late HttpServer server;
    final objects = <String, Uint8List>{};
    final seen = <HttpHeaders>[];

    setUp(() async {
      objects.clear();
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        seen.add(req.headers);
        final body = await req.fold<BytesBuilder>(
          BytesBuilder(),
          (b, c) => b..add(c),
        );
        final res = req.response;
        final path = Uri.decodeComponent(req.uri.path);
        if (!path.startsWith('/bucket')) {
          res.statusCode = 404;
          res.write('<Error><Code>NoSuchBucket</Code></Error>');
        } else if (!_signatureOk(req)) {
          res.statusCode = 403;
          res.write('<Error><Code>SignatureDoesNotMatch</Code></Error>');
        } else if (req.uri.queryParameters['list-type'] == '2') {
          final prefix = req.uri.queryParameters['prefix'] ?? '';
          final keys = objects.keys.where((k) => k.startsWith(prefix));
          final files = <String>[], dirsOut = <String>{};
          for (final k in keys) {
            final rest = k.substring(prefix.length);
            final i = rest.indexOf('/');
            if (i < 0) {
              files.add(
                '<Contents><Key>$k</Key><Size>${objects[k]!.length}</Size></Contents>',
              );
            } else {
              dirsOut.add(
                '<CommonPrefixes><Prefix>$prefix${rest.substring(0, i + 1)}</Prefix></CommonPrefixes>',
              );
            }
          }
          res.write(
            '<ListBucketResult><IsTruncated>false</IsTruncated>${files.join()}${dirsOut.join()}</ListBucketResult>',
          );
        } else {
          final key = path.substring('/bucket/'.length);
          switch (req.method) {
            case 'PUT':
              objects[key] = body.takeBytes();
            case 'GET':
              final b = objects[key];
              if (b == null) {
                res.statusCode = 404;
              } else {
                res.add(b);
              }
            case 'DELETE':
              objects.remove(key);
              res.statusCode = 204;
          }
        }
        await res.close();
      });
    });

    tearDown(() => server.close(force: true));

    S3Backend s3({String bucket = 'bucket'}) => S3Backend(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
      region: 'auto',
      bucket: bucket,
      accessKey: 'AK',
      secretKey: 'SK',
      root: '大备读书',
    );

    test('读写删、列出子目录和文件；请求都签了名', () async {
      final b = s3();
      addTearDown(b.close);
      await b.put('devices/abc/info.json', utf8.encode('{}'));
      await b.put('sync.json', utf8.encode('{"format":1}'));
      expect(objects.keys, contains('大备读书/devices/abc/info.json'));
      expect(utf8.decode((await b.get('sync.json'))!), '{"format":1}');
      expect(await b.get('none'), isNull);
      final top = await b.list('');
      expect(
        top.map((e) => e.toString()),
        unorderedEquals(['devices/', 'sync.json (12)']),
      );
      expect((await b.list('devices')).single.name, 'abc');
      await b.delete('sync.json');
      expect(objects.keys, isNot(contains('大备读书/sync.json')));
      expect(
        seen.last.value('x-amz-content-sha256'),
        sha256.convert(const []).toString(),
      );
      expect(
        seen.last.value('authorization'),
        contains('/auto/s3/aws4_request'),
      );
    });

    test('存储桶不存在：报 notFound', () async {
      final b = s3(bucket: 'other');
      addTearDown(b.close);
      await expectLater(
        b.list(''),
        throwsA(
          isA<SyncFailure>().having(
            (f) => f.problem,
            'p',
            SyncProblem.notFound,
          ),
        ),
      );
    });
  });
}

/// 服务器这边按收到的地址、时间重新算一遍签名：确认发出去的地址和签名时用的一模一样
bool _signatureOk(HttpRequest req) {
  final auth = req.headers.value('authorization');
  final date = req.headers.value('x-amz-date');
  final hash = req.headers.value('x-amz-content-sha256');
  if (auth == null || date == null || hash == null) return false;
  final t = DateTime.utc(
    int.parse(date.substring(0, 4)),
    int.parse(date.substring(4, 6)),
    int.parse(date.substring(6, 8)),
    int.parse(date.substring(9, 11)),
    int.parse(date.substring(11, 13)),
    int.parse(date.substring(13, 15)),
  );
  final host = req.headers.value('host')!;
  final expected = signRequest(
    method: req.method,
    uri: Uri.parse('http://$host${req.uri}'),
    region: 'auto',
    accessKey: 'AK',
    secretKey: 'SK',
    payloadHash: hash,
    now: t,
  );
  return expected['authorization'] == auth;
}
