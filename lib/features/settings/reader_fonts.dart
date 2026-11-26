import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/download.dart';

/// 可以下载的正文字体（都是 SIL OFL 1.1 开源字体，可免费商用；第一次选用时下载，不打包进安装包）。
///
/// 下载地址：npm 上原样打包的字体文件，依次试国内镜像（npmmirror）、unpkg、jsDelivr；下载后核对 SHA-256。
class ReaderFont {
  const ReaderFont({
    required this.id,
    required this.name,
    required this.short,
    required this.package,
    required this.version,
    required this.file,
    required this.bytes,
    required this.sha256,
    required this.style,
  });

  /// 存在设置里的编号
  final String id;

  /// 全名（思源宋体）
  final String name;

  /// 短名（宋体），阅读设置面板上用
  final String short;

  /// npm 包名、版本、包里的文件名
  final String package;
  final String version;
  final String file;
  final int bytes;
  final String sha256;

  /// 一句话说明风格
  final String style;

  /// 加载进 Flutter 时用的字体族名
  String get family => 'dabei_$id';

  List<String> get urls => [
    'https://registry.npmmirror.com/$package/$version/files/$file',
    'https://unpkg.com/$package@$version/$file',
    'https://cdn.jsdelivr.net/npm/$package@$version/$file',
  ];
}

const readerFonts = [
  ReaderFont(
    id: 'song',
    name: '思源宋体',
    short: '宋体',
    package: '@fontpkg/source-han-serif-sc',
    version: '2.3.3',
    file: 'SourceHanSerifSC-Regular.otf',
    bytes: 24543232,
    sha256: 'ff80afff645eff9777f61f5969589eda3a439cb0e4bd0d0760c7b5124b5bbb67',
    style: '端正典雅，像纸书',
  ),
  ReaderFont(
    id: 'kai',
    name: '霞鹜文楷',
    short: '楷体',
    package: '@fontpkg/lxgw-wen-kai',
    version: '1.520.0',
    file: 'LXGWWenKai-Regular.ttf',
    bytes: 24744500,
    sha256: '8d6ba638ac9553413354cfaab97637c1cd778444e259441ea1e5f8fb2c697fba',
    style: '温润的手写楷书，适合小说散文',
  ),
  ReaderFont(
    id: 'fang',
    name: '朱雀仿宋',
    short: '仿宋',
    package: '@fontpkg/zhuque-fangsong-technical-preview',
    version: '0.212.0',
    file: 'ZhuqueFangsong-Regular.ttf',
    bytes: 8824084,
    sha256: '558c62730844fe54ba220146ed62f859d4e2880188d92d985f8921c6e3743bc4',
    style: '清秀的仿宋，古典气息',
  ),
];

ReaderFont? readerFontOf(String? id) =>
    readerFonts.where((f) => f.id == id).firstOrNull;

enum FontStage { absent, downloading, verifying, ready, failed }

class FontStatus {
  const FontStatus(this.stage, {this.received = 0, this.total = 0, this.error});

  final FontStage stage;
  final int received;
  final int total;
  final String? error;

  bool get busy =>
      stage == FontStage.downloading || stage == FontStage.verifying;
  double get progress => total == 0 ? 0 : (received / total).clamp(0, 1);
}

/// 字体的下载、校验、删除、加载（放在 App 私有目录 `fonts/`）。
class FontStore extends ChangeNotifier {
  FontStore(
    this.baseDir, {
    HttpClient Function()? client,
    this.loader,
    List<String> Function(ReaderFont f)? urlsOf,
  }) : _client = client ?? HttpClient.new,
       _urlsOf = urlsOf ?? ((f) => f.urls);

  final String baseDir;
  final HttpClient Function() _client;

  /// 下载地址（测试里换成本机的）
  final List<String> Function(ReaderFont f) _urlsOf;

  /// 把字体文件加载进引擎（测试里换成假的）
  final Future<void> Function(String family, Uint8List bytes)? loader;

  final _status = <String, FontStatus>{};
  final _jobs = <String, Future<bool>>{};
  final _cancelled = <String>{};
  final _loaded = <String>{};
  final _loading = <String, Future<bool>>{};

  String fileOf(ReaderFont f) => p.join(baseDir, f.file);
  String _part(ReaderFont f) => p.join(baseDir, '.${f.file}.download');

  bool isReady(ReaderFont f) => File(fileOf(f)).existsSync();
  bool isLoaded(ReaderFont f) => _loaded.contains(f.id);

  FontStatus status(ReaderFont f) =>
      _status[f.id] ??
      FontStatus(isReady(f) ? FontStage.ready : FontStage.absent);

  /// 下载；已经下好或正在下时返回那一次的结果。成功返回 true。
  Future<bool> install(ReaderFont f) {
    if (isReady(f)) return Future.value(true);
    return _jobs[f.id] ??= _install(f).whenComplete(() {
      _jobs.remove(f.id);
    });
  }

  void cancel(ReaderFont f) {
    if (_jobs.containsKey(f.id)) _cancelled.add(f.id);
  }

  /// 删掉（已经加载进引擎的这次运行里还能用，重启后才真正不用）
  Future<void> remove(ReaderFont f) async {
    cancel(f);
    for (final path in [fileOf(f), _part(f)]) {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    }
    _status.remove(f.id);
    notifyListeners();
  }

  void _set(ReaderFont f, FontStatus s) {
    _status[f.id] = s;
    notifyListeners();
  }

  Future<bool> _install(ReaderFont f) async {
    _cancelled.remove(f.id);
    await Directory(baseDir).create(recursive: true);
    try {
      _set(f, FontStatus(FontStage.downloading, total: f.bytes));
      await downloadResumable(
        urls: _urlsOf(f),
        part: File(_part(f)),
        expectedBytes: f.bytes,
        client: _client,
        cancelled: () => _cancelled.contains(f.id),
        onProgress: (have) => _set(
          f,
          FontStatus(FontStage.downloading, received: have, total: f.bytes),
        ),
      );
      if (_cancelled.remove(f.id)) {
        _set(f, const FontStatus(FontStage.absent));
        return false;
      }
      _set(
        f,
        FontStatus(FontStage.verifying, received: f.bytes, total: f.bytes),
      );
      final part = _part(f);
      if (await sha256OfFile(part) != f.sha256) {
        await File(part).delete();
        throw const DownloadError('下载的文件不完整，请重新下载');
      }
      await File(part).rename(fileOf(f));
      _set(f, const FontStatus(FontStage.ready));
      return true;
    } on DownloadError catch (e) {
      _set(f, FontStatus(FontStage.failed, error: e.message));
      return false;
    } catch (e) {
      _set(f, FontStatus(FontStage.failed, error: '$e'));
      return false;
    }
  }

  /// 加载进引擎（每次运行只加载一次）。没下载或加载失败返回 false。
  Future<bool> ensureLoaded(ReaderFont f) {
    if (_loaded.contains(f.id)) return Future.value(true);
    if (!isReady(f)) return Future.value(false);
    return _loading[f.id] ??= () async {
      try {
        final bytes = await File(fileOf(f)).readAsBytes();
        await (loader ?? _engineLoad)(f.family, bytes);
        _loaded.add(f.id);
        notifyListeners();
        return true;
      } catch (_) {
        return false;
      } finally {
        // 移除的就是这个 Future 自己，不用等
        unawaited(_loading.remove(f.id));
      }
    }();
  }

  static Future<void> _engineLoad(String family, Uint8List bytes) {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    return loader.load();
  }
}

final fontStoreProvider = Provider<FontStore>((ref) {
  final s = FontStore(p.join(ref.watch(appPathsProvider).base, 'fonts'));
  ref.onDispose(s.dispose);
  return s;
});
