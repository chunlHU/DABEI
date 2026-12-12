import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'book_scanner.dart';
import 'import_service.dart';

/// Wi-Fi 传书：手机在局域网里开一个传书网页，同一个 Wi-Fi 下的电脑用浏览器打开，把书拖进去。
///
/// - 只在传书页开着时运行，离开页面、或者 [idleTimeout] 内没有人传就关掉
/// - 只收支持的格式（TXT、EPUB、PDF、MOBI / AZW3），单个文件最大 1 GB；收到的文件先放在 App 的临时文件夹，
///   交给导入队列（和"从本机导入"一样查重、转换），导入完就删
/// - 不需要外网，也不连任何服务器；网页本身也由手机提供
class WifiTransferServer {
  WifiTransferServer({
    required this.saveDir,
    required this.onReceived,
    this.onProgress,
    this.onIdle,
    this.onVisit,
    this.idleTimeout = const Duration(minutes: 10),
  });

  /// 收到的文件放在这里
  final String saveDir;

  /// 一个文件收完了：[path] 是临时文件，[name] 是原来的文件名
  final void Function(String path, String name) onReceived;

  /// 收文件的进度（显示在手机上）；[total] 不知道时为 -1
  final void Function(String name, int received, int total)? onProgress;

  /// 太久没人传，自己关掉了
  final void Function()? onIdle;

  /// 有浏览器打开了传书网页（[client] 是对方的地址）：手机上显示"电脑已连上"，
  /// 打不开时用户也能分清是网络不通还是别的问题
  final void Function(String client)? onVisit;
  final Duration idleTimeout;

  HttpServer? _server;
  Timer? _idle;

  int? get port => _server?.port;
  bool get running => _server != null;

  /// 开始监听：先试 [port] 往后的十个端口，都被占了就随便找一个空的
  Future<int> start({int port = 8848, InternetAddress? address}) async {
    final addr = address ?? InternetAddress.anyIPv4;
    HttpServer? server;
    for (var i = 0; i < 10 && server == null; i++) {
      try {
        server = await HttpServer.bind(addr, port + i);
      } on SocketException {
        continue;
      }
    }
    server ??= await HttpServer.bind(addr, 0);
    _server = server;
    _touch();
    server.listen((req) => unawaited(_handle(req)));
    return server.port;
  }

  Future<void> stop() async {
    _idle?.cancel();
    _idle = null;
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  void _touch() {
    _idle?.cancel();
    _idle = Timer(idleTimeout, () {
      unawaited(stop());
      onIdle?.call();
    });
  }

  Future<void> _handle(HttpRequest req) async {
    _touch();
    final res = req.response;
    try {
      if (req.method == 'GET' && (req.uri.path == '/' || req.uri.path == '')) {
        onVisit?.call(req.connectionInfo?.remoteAddress.address ?? '');
        res.headers.contentType = ContentType.html;
        res.write(wifiTransferPage);
      } else if (req.method == 'POST' && req.uri.path == '/upload') {
        await _upload(req);
        return;
      } else {
        res.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    }
    await res.close();
  }

  Future<void> _upload(HttpRequest req) async {
    final res = req.response;
    Future<void> reply(int status, String message) async {
      res.statusCode = status;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'ok': status == 200, 'message': message}));
      await res.close();
    }

    final raw = req.headers.value('x-file-name');
    final name = raw == null ? '' : safeFileName(Uri.decodeComponent(raw));
    if (name.isEmpty || scanGroupOf(name) == null) {
      await req.drain<void>();
      return reply(HttpStatus.unsupportedMediaType, '不支持这种格式');
    }
    final total = req.contentLength;
    if (total > ImportService.maxBytes) {
      await req.drain<void>();
      return reply(HttpStatus.requestEntityTooLarge, '文件太大（最大 1 GB）');
    }
    Directory(saveDir).createSync(recursive: true);
    // 临时文件名截短：安卓的文件名最长 255 字节，一个汉字占 3 字节，
    // 很长的书名（八九十个字）直接拿来当文件名会建不出来。原来的名字另外交给导入
    final path = p.join(
      saveDir,
      '${DateTime.now().microsecondsSinceEpoch}_${shortFileName(name)}',
    );
    final sink = File(path).openWrite();
    var received = 0;
    var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final chunk in req) {
        received += chunk.length;
        if (received > ImportService.maxBytes) {
          throw const FileSystemException('too large');
        }
        sink.add(chunk);
        final now = DateTime.now();
        if (now.difference(lastReport).inMilliseconds >= 150) {
          lastReport = now;
          _touch();
          onProgress?.call(name, received, total);
        }
      }
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } on FileSystemException {
        // 文件没建出来，关的时候会再报一次同样的错
      }
      _delete(path);
      if (received > ImportService.maxBytes) {
        return reply(HttpStatus.requestEntityTooLarge, '文件太大（最大 1 GB）');
      }
      return reply(HttpStatus.badRequest, '没有传完，请重试');
    }
    if (total >= 0 && received != total) {
      _delete(path);
      return reply(HttpStatus.badRequest, '没有传完，请重试');
    }
    onProgress?.call(name, received, received);
    onReceived(path, name);
    return reply(HttpStatus.ok, '已传到手机');
  }

  static void _delete(String path) {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // 已经没了
    }
  }
}

/// 截短文件名（保留扩展名），UTF-8 不超过 [maxBytes] 字节
String shortFileName(String name, {int maxBytes = 120}) {
  if (utf8.encode(name).length <= maxBytes) return name;
  final ext = p.extension(name);
  final extBytes = utf8.encode(ext).length;
  final buf = StringBuffer();
  var n = 0;
  for (final r in p.basenameWithoutExtension(name).runes) {
    final ch = String.fromCharCode(r);
    final len = utf8.encode(ch).length;
    if (n + len + extBytes > maxBytes) break;
    buf.write(ch);
    n += len;
  }
  return '$buf$ext';
}

/// 文件名里去掉路径和不能用的字符（浏览器传来的是原来的文件名）
String safeFileName(String name) {
  final base = name.split(RegExp(r'[\\/]')).last.trim();
  return base.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_');
}

/// 手机在局域网里的地址（192.168.x.x 之类），电脑最可能打得开的排在前面；没连 Wi-Fi 时为空。
///
/// [system] 是系统认定的 Wi-Fi 网络上的地址（安卓由 ConnectivityManager 给出），最可靠，排第一；
/// 再按网卡名补上其他局域网地址：Wi-Fi 网卡（wlan）在前，开热点时的网卡（ap、swlan）其次。
/// 手机流量（rmnet、ccmni）、VPN（tun、ppp）等网卡的地址电脑连不上，不列出。
Future<List<String>> lanAddresses({List<String> system = const []}) async {
  List<NetworkInterface> list;
  try {
    list = await NetworkInterface.list(type: InternetAddressType.IPv4);
  } on SocketException {
    list = const [];
  }
  return rankLanAddresses(system, [
    for (final ni in list)
      for (final a in ni.addresses)
        if (!a.isLoopback) (ni.name, a.address),
  ]);
}

/// [lanAddresses] 的排序规则（单独拿出来好测）
List<String> rankLanAddresses(
  List<String> system,
  List<(String name, String address)> interfaces,
) {
  int rank(String name) {
    final n = name.toLowerCase();
    if (_skipped.any(n.startsWith)) return -1;
    if (n.startsWith('wlan') || n.startsWith('en') || n.startsWith('wifi')) {
      return 0;
    }
    // 手机开热点时电脑连的网卡（iPhone 的个人热点是 bridge）
    if (n.startsWith('ap') ||
        n.startsWith('swlan') ||
        n.startsWith('softap') ||
        n.startsWith('bridge')) {
      return 1;
    }
    return 2;
  }

  final found = [
    for (final (name, a) in interfaces)
      if (_isPrivate(a) && rank(name) >= 0) (rank(name), a),
  ]..sort((x, y) => x.$1.compareTo(y.$1));
  final out = <String>[];
  for (final a in [...system.where(_isPrivate), for (final f in found) f.$2]) {
    if (!out.contains(a)) out.add(a);
  }
  return out;
}

/// 电脑连不上的网卡：手机流量、VPN、隧道、投屏互联（p2p）等；
/// iOS 的 pdp_ip（流量）、utun（VPN）、awdl / llw（隔空投送用的点对点网络）、anpi（和电脑的 USB 连接）
const _skipped = [
  'utun',
  'awdl',
  'llw',
  'anpi',
  'rmnet',
  'ccmni',
  'pdp',
  'v4-',
  'clat',
  'tun',
  'ppp',
  'ipsec',
  'dummy',
  'p2p',
  'aware',
  'nan',
  'lo',
];

bool _isPrivate(String ip) {
  final parts = ip.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((x) => x == null)) return false;
  final a = parts[0]!, b = parts[1]!;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

/// 电脑浏览器里看到的传书网页（一个文件，不引用任何外部资源）
const wifiTransferPage = r'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>大备读书 · Wi-Fi 传书</title>
<style>
  :root { --ink:#2b2b2b; --soft:#7a756e; --accent:#55705d; --line:#e4dfd6; --bg:#f6f3ee; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
         background: var(--bg); color: var(--ink); }
  main { max-width: 720px; margin: 48px auto; padding: 0 20px; }
  h1 { font-size: 22px; font-weight: 600; margin: 0 0 6px; }
  p.sub { color: var(--soft); margin: 0 0 24px; font-size: 14px; line-height: 1.7; }
  #drop { border: 2px dashed #c9c2b6; border-radius: 16px; background: #fffdf9; padding: 48px 20px;
          text-align: center; cursor: pointer; transition: .15s; }
  #drop.over { border-color: var(--accent); background: #eef3ee; }
  #drop b { display:block; font-size: 17px; margin-bottom: 8px; }
  #drop span { color: var(--soft); font-size: 13px; }
  ul { list-style: none; padding: 0; margin: 24px 0; }
  li { background:#fffdf9; border:1px solid var(--line); border-radius: 12px; padding: 12px 14px; margin-bottom: 10px; }
  .row { display:flex; justify-content: space-between; gap: 12px; font-size: 14px; }
  .name { overflow:hidden; text-overflow: ellipsis; white-space: nowrap; }
  .state { color: var(--soft); flex: none; }
  .ok { color: var(--accent); } .err { color: #b4533c; }
  .bar { height: 4px; background: var(--line); border-radius: 2px; margin-top: 8px; overflow: hidden; }
  .bar i { display:block; height: 100%; width: 0; background: var(--accent); transition: width .2s; }
  footer { color: var(--soft); font-size: 12px; line-height: 1.7; }
</style>
</head>
<body>
<main>
  <h1>大备读书 · Wi-Fi 传书</h1>
  <p class="sub">把书拖到下面，或点一下选择文件。传完后手机上会自动导入书架。<br>
  支持 TXT、EPUB、PDF、MOBI、AZW3，单个文件最大 1 GB。传书时请让手机停在"Wi-Fi 传书"这一页。</p>
  <div id="drop"><b>拖到这里</b><span>或点一下选择文件（可以多选）</span></div>
  <input id="pick" type="file" multiple accept=".txt,.epub,.pdf,.mobi,.azw3,.azw,.prc" hidden>
  <ul id="list"></ul>
  <footer>只在同一个 Wi-Fi 里能打开；手机离开这一页后就关了。</footer>
</main>
<script>
const drop = document.getElementById('drop'), pick = document.getElementById('pick'),
      list = document.getElementById('list');
const queue = []; let busy = false;
const ok = /\.(txt|epub|pdf|mobi|azw3|azw|prc)$/i;
function size(n) { return n > 1048576 ? (n/1048576).toFixed(1)+' MB' : Math.max(1, Math.round(n/1024))+' KB'; }
function add(files) {
  for (const f of files) {
    const li = document.createElement('li');
    li.innerHTML = '<div class="row"><span class="name"></span><span class="state"></span></div><div class="bar"><i></i></div>';
    li.querySelector('.name').textContent = f.name + '（' + size(f.size) + '）';
    list.prepend(li);
    const st = li.querySelector('.state');
    if (!ok.test(f.name)) { st.textContent = '不支持这种格式'; st.className = 'state err'; continue; }
    st.textContent = '等待';
    queue.push({ f, li, st });
  }
  next();
}
function next() {
  if (busy || !queue.length) return;
  busy = true;
  const { f, li, st } = queue.shift();
  const bar = li.querySelector('.bar i');
  const x = new XMLHttpRequest();
  x.open('POST', '/upload');
  x.setRequestHeader('X-File-Name', encodeURIComponent(f.name));
  x.upload.onprogress = e => { if (e.lengthComputable) { const p = e.loaded / e.total * 100; bar.style.width = p + '%'; st.textContent = Math.floor(p) + '%'; } };
  x.onload = () => {
    let m = ''; try { m = JSON.parse(x.responseText).message; } catch (e) {}
    if (x.status === 200) { bar.style.width = '100%'; st.textContent = m || '已传到手机'; st.className = 'state ok'; }
    else { st.textContent = m || '失败'; st.className = 'state err'; }
    busy = false; next();
  };
  x.onerror = () => { st.textContent = '连不上手机，请确认手机还停在传书页'; st.className = 'state err'; busy = false; next(); };
  st.textContent = '0%';
  x.send(f);
}
drop.onclick = () => pick.click();
pick.onchange = () => { add(pick.files); pick.value = ''; };
['dragenter','dragover'].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.add('over'); }));
['dragleave','drop'].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.remove('over'); }));
drop.addEventListener('drop', e => add(e.dataTransfer.files));
document.addEventListener('dragover', e => e.preventDefault());
// 拖到虚线框外面也收；框里面（包括框里的文字）已经由上面那个处理，不能再收一遍，否则一个文件传两次
document.addEventListener('drop', e => { e.preventDefault(); if (!drop.contains(e.target)) add(e.dataTransfer.files); });
</script>
</body>
</html>
''';
