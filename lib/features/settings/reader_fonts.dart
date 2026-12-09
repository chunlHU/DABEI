import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/download.dart';
import 'font_file.dart';

/// 字体分组（字体页上的分类）；mine 是用户自己添加的
enum FontGroup { song, kai, hei, other, mine }

/// 可以下载的正文字体（第一次选用时下载，不打包进安装包）。都允许免费使用：
/// SIL OFL 1.1、IPA 开源字体，公有领域（PD），或者作者声明免费商用（Free：汇文正楷、汇文仿宋在字体文件里写明，
/// 京华老宋体是作者公开免费发布）。方正、汉仪、仓耳等商业字体需要授权，不能放进来；
/// 别的字体用户自己有文件的，可以在字体页"添加字体"。
///
/// 下载地址：npm 上原样打包的字体文件，依次试国内镜像（npmmirror）、unpkg、jsDelivr；下载后核对 SHA-256。
class ReaderFont {
  const ReaderFont({
    required this.id,
    required this.name,
    required this.package,
    required this.version,
    required this.file,
    required this.bytes,
    required this.sha256,
    required this.style,
    required this.group,
    this.license = 'OFL',
    this.user = false,
  });

  /// 用户自己添加的字体（文件在 `fonts/user/` 下，不用下载）
  const ReaderFont.user({
    required this.id,
    required this.name,
    required this.file,
    required this.bytes,
  }) : package = '',
       version = '',
       sha256 = '',
       style = '',
       group = FontGroup.mine,
       license = 'mine',
       user = true;

  final bool user;

  final FontGroup group;

  /// 许可证：OFL（SIL Open Font License 1.1）、IPA（IPA Font License 1.0）、PD（公有领域）、
  /// Free（作者声明免费商用）、mine（用户自己添加）
  final String license;

  /// 存在设置里的编号
  final String id;

  /// 全名（思源宋体）
  final String name;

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

  List<String> get urls {
    // 有的字体文件名是中文
    final f = Uri.encodeComponent(file);
    return [
      'https://registry.npmmirror.com/$package/$version/files/$f',
      'https://unpkg.com/$package@$version/$f',
      'https://cdn.jsdelivr.net/npm/$package@$version/$f',
    ];
  }
}

/// 按分组排好：宋体、楷体、黑体、其他（每组里最常用的在前面）
const readerFonts = [
  ReaderFont(
    id: 'song',
    name: '思源宋体',
    package: '@fontpkg/source-han-serif-sc',
    version: '2.3.3',
    file: 'SourceHanSerifSC-Regular.otf',
    bytes: 24543232,
    sha256: 'ff80afff645eff9777f61f5969589eda3a439cb0e4bd0d0760c7b5124b5bbb67',
    style: '端正典雅，像纸书',
    group: FontGroup.song,
  ),
  ReaderFont(
    id: 'zhisong',
    name: '霞鹜新致宋',
    package: '@fontpkg/lxgw-neo-zhi-song',
    version: '0.910.0',
    file: 'LXGWNeoZhiSong.ttf',
    bytes: 7685120,
    sha256: 'ccd3831c4bd0ec3675013ec2544b73f78269392c877d9ebcf126f2743b635868',
    style: '清朗的明朝体，屏幕上耐看',
    group: FontGroup.song,
    license: 'IPA',
  ),
  ReaderFont(
    id: 'mingxin',
    name: '霞鹜铭心宋',
    package: '@fontpkg/lxgw-heart-serif',
    version: '0.910.0',
    file: 'LXGWHeartSerif.ttf',
    bytes: 10732088,
    sha256: 'ede5a136ee0c525988d156dc04a8fd09d578e3c94146671917d4558a2efee290',
    style: '秀气的老式宋体，有书卷气',
    group: FontGroup.song,
    license: 'IPA',
  ),
  ReaderFont(
    id: 'huiwenming',
    name: '汇文明朝体',
    package: '@fontpkg/huiwen-mincho',
    version: '1.0.0',
    file: 'Huiwen-mincho.otf',
    bytes: 24426256,
    sha256: '1ea5d0450c0d034c3e4077f2b533d74fbd1bf1f14d938477389338e64d3d8d9c',
    style: '仿老铅字的明朝体，古雅',
    group: FontGroup.song,
    license: 'PD',
  ),
  ReaderFont(
    id: 'jinghua',
    name: '京华老宋体',
    package: '@fontpkg/king-hwa-old-song',
    version: '2.2.0',
    file: '京華老宋体v2.002.ttf',
    bytes: 36587506,
    sha256: '35d92af5ac4e9485e8e7749098e67211da5885d2697d95aea979fe4acd19ee2a',
    style: '老派铅字宋体，古朴厚重',
    group: FontGroup.song,
    license: 'Free',
  ),
  ReaderFont(
    id: 'kai',
    name: '霞鹜文楷',
    package: '@fontpkg/lxgw-wen-kai',
    version: '1.520.0',
    file: 'LXGWWenKai-Regular.ttf',
    bytes: 24744500,
    sha256: '8d6ba638ac9553413354cfaab97637c1cd778444e259441ea1e5f8fb2c697fba',
    style: '温润的手写楷书，适合小说散文',
    group: FontGroup.kai,
  ),
  ReaderFont(
    id: 'zhenkai',
    name: '霞鹜臻楷',
    package: '@fontpkg/lxgw-zhen-kai',
    version: '0.60.0',
    file: 'LXGWZhenKai.ttf',
    bytes: 3881034,
    sha256: '457955ce330f2945428f92b4621c72d72435cf9028a82ac138283cfe5e1f553f',
    style: '更厚实的楷书，屏幕上清楚',
    group: FontGroup.kai,
  ),
  ReaderFont(
    id: 'zhengkai',
    name: '寒蝉正楷',
    package: '@fontpkg/chill-kai',
    version: '2.0.1',
    file: 'ChillKai.ttf',
    bytes: 35027008,
    sha256: '33a4f5120f80e45c2188445fe710e4cdbf7c7ed6d89fb901a188f164b6c407fc',
    style: '规整的正楷，像教科书',
    group: FontGroup.kai,
  ),
  ReaderFont(
    id: 'huiwenkai',
    name: '汇文正楷',
    package: '@fontpkg/huiwen-zheng-kai',
    version: '1.0.0',
    file: '汇文正楷.ttf',
    bytes: 14432292,
    sha256: 'f1a7841e27ab270ad4b324a4e0591122505199066cb671f0006f7cd9beaab33d',
    style: '老式铅印的正楷，端庄',
    group: FontGroup.kai,
    license: 'Free',
  ),
  ReaderFont(
    id: 'hei',
    name: '思源黑体',
    package: '@fontpkg/source-han-sans-sc',
    version: '2.5.3',
    file: 'SourceHanSansSC-Regular.otf',
    bytes: 16529732,
    sha256: 'f30df21e628fa1a05ae033b84f9a14169ba714fa6015137e7a6a36b7a2ef8543',
    style: '简洁的黑体，干净利落',
    group: FontGroup.hei,
  ),
  ReaderFont(
    id: 'xihei',
    name: '霞鹜新晰黑',
    package: '@fontpkg/lxgw-neo-xi-hei',
    version: '1.110.0',
    file: 'LXGWNeoXiHei.ttf',
    bytes: 5470824,
    sha256: 'e8a78acfc94904273fb1ce690a44b6992c0c010f17a700c83028d26d55eec87e',
    style: '字面开阔的黑体，长时间看不累',
    group: FontGroup.hei,
    license: 'IPA',
  ),
  ReaderFont(
    id: 'shangzhi',
    name: '霞鹜尚智黑',
    package: '@fontpkg/lxgw-fasmart-gothic',
    version: '1.110.0',
    file: 'LXGWFasmartGothic.ttf',
    bytes: 4847272,
    sha256: 'fa73da7f3402866edc03ec436dbb641fa95b0f5bac72ea4da9eb1472f264cd07',
    style: '略带人文笔意的黑体',
    group: FontGroup.hei,
    license: 'IPA',
  ),
  ReaderFont(
    id: 'duanhei',
    name: '寒蝉端黑',
    package: '@fontpkg/chill-duan-sans',
    version: '1.300.2',
    file: 'ChillDuanSans_Regular.otf',
    bytes: 7457912,
    sha256: '7da8f5746bf51eb9fcee11585a39ca88b96a8421ed9b26ff89a3cfe98751740e',
    style: '端正挺拔的黑体，略带书法笔意',
    group: FontGroup.hei,
  ),
  ReaderFont(
    id: 'yinghei',
    name: '未来荧黑',
    package: '@fontpkg/glow-sans-sc',
    version: '0.93.2',
    file: 'GlowSansSC-Normal-Regular.otf',
    bytes: 9119372,
    sha256: 'ca7d34947401b2fa6dd4fd46676d970a8cc47a40ee60c022eb7dd5068bee67ff',
    style: '笔画利落的现代黑体，小字也清楚',
    group: FontGroup.hei,
  ),
  ReaderFont(
    id: 'fang',
    name: '朱雀仿宋',
    package: '@fontpkg/zhuque-fangsong-technical-preview',
    version: '0.212.0',
    file: 'ZhuqueFangsong-Regular.ttf',
    bytes: 8824084,
    sha256: '558c62730844fe54ba220146ed62f859d4e2880188d92d985f8921c6e3743bc4',
    style: '清秀的仿宋，古典气息',
    group: FontGroup.other,
  ),
  ReaderFont(
    id: 'huiwenfang',
    name: '汇文仿宋',
    package: '@fontpkg/huiwen-fangsong',
    version: '1.0.0',
    file: '汇文仿宋.ttf',
    bytes: 15920304,
    sha256: '6b322a1205a41c95d3bd86f5ddf7d5768d3f3daba1aec5e04f4763975ffd6dd9',
    style: '老式铅印的仿宋，旧书味道',
    group: FontGroup.other,
    license: 'Free',
  ),
  ReaderFont(
    id: 'yuanhei',
    name: '寒蝉圆黑',
    package: '@fontpkg/chill-round-f',
    version: '3.0.0',
    file: 'ChillRoundF.ttf',
    bytes: 6168772,
    sha256: '7dae804b344f7bc1a1c8426b9515e9b54d7baac3e123263d0bae94d0a305a732',
    style: '圆润柔和的圆体',
    group: FontGroup.other,
  ),
  ReaderFont(
    id: 'xiaolai',
    name: '小赖字体',
    package: '@fontpkg/xiaolai-sc',
    version: '3.11.0',
    file: 'XiaolaiSC-Regular.ttf',
    bytes: 21852344,
    sha256: 'e33746183dcf4934a673b466785d280033ffe2ad8ab3fe24241636ce16755a2e',
    style: '铅笔手写的感觉，适合随笔',
    group: FontGroup.other,
  ),
  ReaderFont(
    id: 'manhei',
    name: '霞鹜漫黑',
    package: '@fontpkg/lxgw-marker-gothic',
    version: '0.200.0',
    file: 'LXGWMarkerGothic-Regular.ttf',
    bytes: 2742208,
    sha256: '5a7a9babea09e3dd12814d487010962c3b3a9b51a538c496bec662d7ab65789c',
    style: '像马克笔写的，活泼',
    group: FontGroup.other,
  ),
  ReaderFont(
    id: 'deyi',
    name: '得意黑',
    package: '@fontpkg/smiley-sans',
    version: '2.0.4',
    file: 'SmileySans-Oblique.ttf',
    bytes: 2629764,
    sha256: 'b447d7e781f08bc95c4c9f23ba71ed2b8ebb639aa7184485c71c4ca5afcd25c4',
    style: '窄长的斜体黑，有设计感',
    group: FontGroup.other,
  ),
];

/// 没下载时也放在快捷选项里的几种（宋、楷、仿宋）
const _quickIds = {'song', 'kai', 'fang'};

/// 阅读设置面板、界面字体、卡片字体里一排快捷选项：下载过的、正在用的，再加上常用的几种；
/// 其余的到"正文字体"页里按分类挑
List<ReaderFont> quickFonts(FontStore store, [String? current]) => [
  for (final f in allFonts)
    if (_quickIds.contains(f.id) || f.id == current || store.isReady(f)) f,
];

/// 用户自己添加的字体（由 [FontStore] 读出来、更新；设置里存的字体编号也可能是它们）
List<ReaderFont> userFonts = const [];

/// 可下载的 + 自己添加的
List<ReaderFont> get allFonts => [...readerFonts, ...userFonts];

ReaderFont? readerFontOf(String? id) => id == null
    ? null
    : readerFonts.where((f) => f.id == id).firstOrNull ??
          userFonts.where((f) => f.id == id).firstOrNull;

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
       _urlsOf = urlsOf ?? ((f) => f.urls) {
    _readUserIndex();
  }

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
    if (isReady(f) || f.user) return Future.value(isReady(f));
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
    if (f.user) {
      userFonts = [
        for (final u in userFonts)
          if (u.id != f.id) u,
      ];
      await _writeUserIndex();
    }
    notifyListeners();
  }

  // ---------------- 自己添加的字体 ----------------

  /// 自己添加的字体放在这里，`fonts.json` 记着名字（字体文件本身的名字可能是乱码或英文）
  String get _userDir => p.join(baseDir, 'user');
  File get _userIndex => File(p.join(_userDir, 'fonts.json'));

  /// 能添加的字体文件最大多少（一般的中文字体 5～40 MB）
  static const maxUserFontBytes = 80 << 20;

  void _readUserIndex() {
    try {
      final list = jsonDecode(_userIndex.readAsStringSync()) as List;
      userFonts = [
        for (final m in list.cast<Map<String, dynamic>>())
          ReaderFont.user(
            id: m['id'] as String,
            name: m['name'] as String,
            file: m['file'] as String,
            bytes: (m['bytes'] as num).toInt(),
          ),
      ];
    } catch (_) {
      userFonts = const [];
    }
  }

  Future<void> _writeUserIndex() async {
    await Directory(_userDir).create(recursive: true);
    await _userIndex.writeAsString(
      jsonEncode([
        for (final f in userFonts)
          {'id': f.id, 'name': f.name, 'file': f.file, 'bytes': f.bytes},
      ]),
    );
  }

  /// 添加一个字体文件（[source] 是复制到本机的临时文件，[fallbackName] 是原来的文件名）。
  /// 不是字体、太大、加载不进来时抛 [FontFileError]；同一个文件加过了，返回原来那个。
  Future<ReaderFont> addUserFont(String source, {String? fallbackName}) async {
    final file = File(source);
    final size = await file.length();
    if (size > maxUserFontBytes) throw const FontFileError.tooLarge();
    final bytes = await file.readAsBytes();
    final info = FontFileInfo.parse(bytes);
    if (info == null) throw const FontFileError.notFont();
    final id = 'u${sha256.convert(bytes).toString().substring(0, 12)}';
    final had = userFonts.where((f) => f.id == id).firstOrNull;
    if (had != null && isReady(had)) return had;
    var name = info.name ?? '';
    if (name.isEmpty && fallbackName != null) {
      name = p.basenameWithoutExtension(fallbackName);
    }
    if (name.isEmpty) name = id;
    final f = ReaderFont.user(
      id: id,
      name: name,
      file: 'user/$id${info.extension}',
      bytes: size,
    );
    await Directory(_userDir).create(recursive: true);
    await file.copy(fileOf(f));
    // 加载一次试试：文件头像字体、内容坏了的，在这里发现
    if (!await ensureLoaded(f)) {
      await File(fileOf(f)).delete();
      throw const FontFileError.notFont();
    }
    userFonts = [
      for (final u in userFonts)
        if (u.id != id) u,
      f,
    ];
    await _writeUserIndex();
    notifyListeners();
    return f;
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

/// 添加字体失败的原因
class FontFileError implements Exception {
  const FontFileError.notFont() : tooLarge = false;
  const FontFileError.tooLarge() : tooLarge = true;

  /// true：文件太大；false：不是能用的字体文件
  final bool tooLarge;
}

final fontStoreProvider = Provider<FontStore>((ref) {
  final s = FontStore(p.join(ref.watch(appPathsProvider).base, 'fonts'));
  ref.onDispose(s.dispose);
  return s;
});
