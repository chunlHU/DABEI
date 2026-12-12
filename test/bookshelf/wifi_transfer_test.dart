import 'dart:convert';
import 'dart:io';

import 'package:dabeidushu/features/bookshelf/import/wifi_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late WifiTransferServer server;
  late HttpClient client;
  final received = <(String, String)>[];
  final visits = <String>[];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('wifi');
    received.clear();
    visits.clear();
    server = WifiTransferServer(
      saveDir: dir.path,
      onReceived: (path, name) => received.add((path, name)),
      onVisit: visits.add,
    );
    await server.start(address: InternetAddress.loopbackIPv4, port: 0);
    client = HttpClient();
  });
  tearDown(() async {
    client.close(force: true);
    await server.stop();
    dir.deleteSync(recursive: true);
  });

  Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  Future<(int, String)> upload(String name, List<int> bytes) async {
    final req = await client.postUrl(url('/upload'));
    req.headers.set('X-File-Name', Uri.encodeComponent(name));
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    return (res.statusCode, await res.transform(utf8.decoder).join());
  }

  test('打开首页是传书网页', () async {
    final res = await (await client.getUrl(url('/'))).close();
    expect(res.statusCode, 200);
    final html = await res.transform(utf8.decoder).join();
    expect(html, contains('Wi-Fi 传书'));
    expect(html, contains('/upload'));
    expect(visits, ['127.0.0.1'], reason: '手机上显示"电脑已打开传书网页"');
  });

  test('收下支持的格式，存到临时文件夹并通知导入', () async {
    final bytes = utf8.encode('第一章 开始\n正文' * 1000);
    final (status, body) = await upload('我的/书 #1.txt', bytes);
    expect(status, 200);
    expect((jsonDecode(body) as Map)['ok'], isTrue);
    expect(received, hasLength(1));
    final (path, name) = received.single;
    // 文件名里的路径去掉，只留文件名
    expect(name, '书 #1.txt');
    expect(File(path).parent.path, dir.path);
    expect(File(path).readAsBytesSync(), bytes);
  });

  test('书名很长（文件名超过 255 字节）也能收下，导入时用原来的名字', () async {
    final long = '${'二十四节气养生经，顺应天时调节身心，让你过上不衰老不生病的健康生活' * 4}.epub';
    expect(utf8.encode(long).length, greaterThan(255));
    final (status, _) = await upload(long, [1, 2, 3]);
    expect(status, 200);
    final (path, name) = received.single;
    expect(name, long);
    expect(utf8.encode(p.basename(path)).length, lessThan(160));
    expect(path, endsWith('.epub'));
    expect(File(path).readAsBytesSync(), [1, 2, 3]);
    expect(shortFileName('短名.txt'), '短名.txt');
  });

  test('不支持的格式拒收，也不留文件', () async {
    final (status, _) = await upload('照片.jpg', [1, 2, 3]);
    expect(status, HttpStatus.unsupportedMediaType);
    expect(received, isEmpty);
    expect(dir.listSync(), isEmpty);
  });

  test('别的地址返回 404', () async {
    final res = await (await client.getUrl(url('/etc/passwd'))).close();
    expect(res.statusCode, 404);
  });

  test('太久没人传就自己关掉', () async {
    var idle = false;
    final s = WifiTransferServer(
      saveDir: dir.path,
      onReceived: (_, _) {},
      onIdle: () => idle = true,
      idleTimeout: const Duration(milliseconds: 50),
    );
    await s.start(address: InternetAddress.loopbackIPv4, port: 0);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(idle, isTrue);
    expect(s.running, isFalse);
  });

  test('文件名去掉路径和不能用的字符', () {
    expect(safeFileName(r'C:\books\a?b.txt'), 'a_b.txt');
    expect(safeFileName('../../x.epub'), 'x.epub');
  });

  test('地址排序：系统给的 Wi-Fi 地址在前；不列手机流量、VPN、互联用的网卡；热点排在 Wi-Fi 后面', () {
    expect(
      rankLanAddresses(
        ['192.168.31.20'],
        [
          ('rmnet_data2', '10.120.3.4'),
          ('p2p-wlan0-0', '192.168.49.1'),
          ('tun0', '172.19.0.1'),
          ('ap0', '192.168.43.1'),
          ('wlan1', '192.168.31.21'),
          ('wlan0', '192.168.31.20'),
          ('lo', '127.0.0.1'),
          ('ccmni1', '10.1.2.3'),
          ('wlan0', '8.8.8.8'),
        ],
      ),
      ['192.168.31.20', '192.168.31.21', '192.168.43.1'],
    );
    // 系统没给（拿不到权限、旧系统）：按网卡名
    expect(
      rankLanAddresses(const [], [
        ('ap0', '192.168.43.1'),
        ('wlan0', '10.0.0.8'),
      ]),
      ['10.0.0.8', '192.168.43.1'],
    );
    expect(rankLanAddresses(const [], [('rmnet0', '10.2.3.4')]), isEmpty);
  });

  test('iOS 的网卡：Wi-Fi（en0）在前、个人热点（bridge）其次；不列流量、VPN、隔空投送和 USB 的网卡', () {
    expect(
      rankLanAddresses(const [], [
        ('pdp_ip0', '10.45.6.7'),
        ('utun3', '10.8.0.2'),
        ('bridge100', '172.20.10.1'),
        ('awdl0', '169.254.1.2'),
        ('llw0', '192.168.2.3'),
        ('anpi0', '192.168.5.6'),
        ('en0', '192.168.1.23'),
      ]),
      ['192.168.1.23', '172.20.10.1'],
    );
  });
}
