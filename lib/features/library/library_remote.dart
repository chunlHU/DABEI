import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/app_info.dart';
import '../../data/app_paths.dart';
import '../../data/database.dart';
import '../../data/download.dart';
import '../../data/providers.dart';
import '../bookshelf/import/fingerprint.dart';
import '../bookshelf/import/import_service.dart';
import 'library_catalog.dart';

/// 在线书库：官网 /library/ 下的书目 catalog.json、封面 covers/ 和书 books/（书库后台上传）。
///
/// - 书目和封面：打开书库页时最多每 [remoteLibraryInterval] 读一次（下拉刷新马上读），
///   存在手机的缓存文件夹里，没网时也能看；
/// - 书：用户点“下载”才下，下完核对大小和 SHA-256，再像导入一本 EPUB 一样放进书架。
/// 只连 [libraryBaseUrl] 这一个地址，不带任何用户信息。
const remoteLibraryInterval = Duration(hours: 6);

const _maxCatalog = 1024 * 1024;
const _maxCover = 5 * 1024 * 1024;

/// 一本书最大多少字节：书目里写得更大的不认（书库后台一次最多传 80 MB）
const maxLibraryBookBytes = 200 * 1024 * 1024;

final _id = RegExp(r'^[a-z0-9][a-z0-9-]{0,47}$');
final _hex = RegExp(r'^[0-9a-f]{64}$');

/// 书库文件夹下某个文件的地址
String libraryUrl(String path) => '$libraryBaseUrl$path';

/// 解析在线书目。格式不对时返回 null（保留手机上旧的书目）。
///
/// 每本书都按书库后台的规矩核对：编号只有小写字母、数字和 `-`，
/// 书和封面只能是 `books/<编号>.epub`、`covers/<编号>.jpg|png`，
/// 有书的必须带大小和校验值；不合规矩的书跳过，文件不合规矩的当作“即将上架”。
List<LibraryBook>? parseRemoteCatalog(String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (root is! Map || root['books'] is! List) return null;
  final out = <LibraryBook>[];
  final seen = <String>{};
  for (final e in root['books'] as List) {
    if (e is! Map) continue;
    final id = e['id'];
    final title = _text(e['title']);
    final author = _text(e['author']);
    if (id is! String || !_id.hasMatch(id) || !seen.add(id)) continue;
    if (title == null || author == null) continue;
    final size = e['size'];
    final sha = e['sha256'];
    final fileOk =
        e['file'] == 'books/$id.epub' &&
        size is int &&
        size > 0 &&
        size <= maxLibraryBookBytes &&
        sha is String &&
        _hex.hasMatch(sha);
    final cover = e['cover'];
    final coverOk =
        cover is String && RegExp('^covers/$id\\.(jpg|png)\$').hasMatch(cover);
    final updated = e['updatedAt'];
    out.add(
      LibraryBook(
        id: id,
        title: title,
        author: author,
        cover: coverOk ? cover : null,
        intro: _text(e['intro']) ?? '',
        era: _text(e['era']),
        extent: _text(e['extent']),
        file: fileOk ? 'books/$id.epub' : null,
        tags: _texts(e['tags']),
        highlights: _texts(e['highlights']),
        lang: e['lang'] == 'en' ? 'en' : 'zh',
        remote: true,
        size: fileOk ? size : null,
        sha256: fileOk ? sha : null,
        updatedAt: updated is int ? updated : 0,
      ),
    );
  }
  return out;
}

String? _text(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

List<String> _texts(Object? v) => [
  if (v is List)
    for (final t in v) ?_text(t),
];

/// 读书库文件夹下的一个文件；连不上、不是 200、超过 [maxBytes] 时返回 null。
typedef LibraryFetcher = Future<Uint8List?> Function(String url, int maxBytes);

/// 用系统自带的 HTTP 读（不引入第三方库，不带 Cookie 或任何用户信息）
Future<Uint8List?> fetchLibraryFile(String url, int maxBytes) async {
  final uri = Uri.parse(url);
  if (uri.scheme != 'https' || uri.host != Uri.parse(libraryBaseUrl).host) {
    return null;
  }
  final http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..userAgent = 'dabeidushu/$appVersion';
  try {
    final req = await http.getUrl(uri);
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != HttpStatus.ok) return null;
    final out = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 20))) {
      out.add(chunk);
      if (out.length > maxBytes) return null;
    }
    return out.takeBytes();
  } on Object {
    return null;
  } finally {
    http.close(force: true);
  }
}

final libraryFetcherProvider = Provider<LibraryFetcher>(
  (ref) => fetchLibraryFile,
);

/// 测试里替换“现在”
final libraryClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

const _lastFetchKey = 'library.lastFetch';
const _downloadedKey = 'library.downloaded';

Future<String?> _getSetting(AppDatabase db, String key) async =>
    (await (db.select(
      db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

Future<void> _setSetting(AppDatabase db, String key, String value) => db
    .into(db.settings)
    .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

/// 在线书目和封面存在手机上的文件夹（缓存，可以随时删，不进备份）
String remoteLibraryDir(AppPaths paths) =>
    p.join(paths.base, AppPaths.cacheDir, 'library');

/// 在线书目：先用手机上存的那份，书库页打开时到时间了再去官网读新的。
class RemoteLibraryController extends AsyncNotifier<List<LibraryBook>> {
  bool _refreshing = false;

  String get _dir => remoteLibraryDir(ref.read(appPathsProvider));

  @override
  Future<List<LibraryBook>> build() async {
    final f = File(p.join(_dir, 'catalog.json'));
    try {
      if (!f.existsSync()) return const [];
      final books = parseRemoteCatalog(await f.readAsString()) ?? const [];
      return [for (final b in books) b.withLocalCover(_coverIfSaved(b))];
    } on FileSystemException {
      return const [];
    }
  }

  String _coverPath(LibraryBook b) =>
      p.join(_dir, 'covers', '${b.id}-${b.updatedAt}${p.extension(b.cover!)}');

  String? _coverIfSaved(LibraryBook b) {
    if (b.cover == null) return null;
    final path = _coverPath(b);
    return File(path).existsSync() ? path : null;
  }

  /// 书库页打开时调用：离上次读书目不到 [remoteLibraryInterval] 就不读
  Future<void> refreshIfStale() async {
    final db = ref.read(appDatabaseProvider);
    final last = int.tryParse(await _getSetting(db, _lastFetchKey) ?? '') ?? 0;
    final now = ref.read(libraryClockProvider)().millisecondsSinceEpoch;
    if ((now - last).abs() < remoteLibraryInterval.inMilliseconds) return;
    await refresh();
  }

  /// 去官网读书目和新封面；读不到时返回 false，手机上的书目不变。
  Future<bool> refresh() async {
    if (_refreshing) return true;
    _refreshing = true;
    try {
      final fetch = ref.read(libraryFetcherProvider);
      final db = ref.read(appDatabaseProvider);
      final bytes = await fetch(libraryUrl('catalog.json'), _maxCatalog);
      if (!ref.mounted) return false;
      final text = bytes == null
          ? null
          : utf8.decode(bytes, allowMalformed: true);
      final books = text == null ? null : parseRemoteCatalog(text);
      if (books == null) return false;
      // 读到了就记下时间：书目坏了也别一直重试，下一个 6 小时再来
      await _setSetting(
        db,
        _lastFetchKey,
        '${ref.read(libraryClockProvider)().millisecondsSinceEpoch}',
      );
      final covers = Directory(p.join(_dir, 'covers'))
        ..createSync(recursive: true);
      await _write(File(p.join(_dir, 'catalog.json')), utf8.encode(text!));
      final keep = <String>{};
      final out = <LibraryBook>[];
      for (final b in books) {
        String? local;
        if (b.cover != null) {
          final path = _coverPath(b);
          keep.add(p.basename(path));
          if (File(path).existsSync()) {
            local = path;
          } else {
            final img = await fetch(libraryUrl(b.cover!), _maxCover);
            if (img != null && _looksLikeImage(img)) {
              await _write(File(path), img);
              local = path;
            }
          }
        }
        out.add(b.withLocalCover(local));
      }
      // 书目里没有了的、换过的旧封面删掉
      for (final f in covers.listSync().whereType<File>()) {
        if (!keep.contains(p.basename(f.path))) {
          try {
            f.deleteSync();
          } on FileSystemException {
            // 删不掉下次再删
          }
        }
      }
      if (ref.mounted) state = AsyncData(out);
      return true;
    } on FileSystemException {
      return false;
    } finally {
      _refreshing = false;
    }
  }
}

/// 先写临时文件再改名：写到一半退出也不会留下半个文件
Future<void> _write(File f, List<int> bytes) async {
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsBytes(bytes, flush: true);
  await tmp.rename(f.path);
}

/// JPG 或 PNG（看文件头）：防止把出错页当封面存下来
bool _looksLikeImage(Uint8List b) =>
    (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) ||
    (b.length > 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47);

final remoteLibraryProvider =
    AsyncNotifierProvider<RemoteLibraryController, List<LibraryBook>>(
      RemoteLibraryController.new,
    );

/// 下载过的在线书：编号 → 文件指纹（认出书架上是不是已经有这本书；删掉了再下载也认得）
class LibraryDownloaded extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() async {
    final raw = await _getSetting(
      ref.read(appDatabaseProvider),
      _downloadedKey,
    );
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map).cast<String, String>();
    } on Object {
      return const {};
    }
  }

  Future<void> remember(String id, String fingerprint) async {
    final next = {...?state.value, id: fingerprint};
    await _setSetting(
      ref.read(appDatabaseProvider),
      _downloadedKey,
      jsonEncode(next),
    );
    state = AsyncData(next);
  }
}

final libraryDownloadedProvider =
    AsyncNotifierProvider<LibraryDownloaded, Map<String, String>>(
      LibraryDownloaded.new,
    );

/// 把书下载到 [part]（大小是 [size]）；[onProgress] 报告下了多少字节
typedef LibraryDownload = Future<void> Function(
  String url,
  File part,
  int size,
  void Function(int received) onProgress,
);

/// 校验值不对（文件被改过或者没下完整）
class LibraryChecksumError implements Exception {
  const LibraryChecksumError();
}

/// 下载一本在线的书、核对大小和校验值、放进书架，返回书的编号和文件指纹。
/// 下到一半断了的话，下次接着下（临时文件按校验值命名，书换了就重新下）。
Future<(String, String)> downloadLibraryBook(
  LibraryBook book, {
  required AppPaths paths,
  required ImportService service,
  required LibraryDownload download,
  void Function(int received)? onProgress,
}) async {
  final file = book.file;
  final size = book.size;
  final sha = book.sha256;
  if (!book.remote || file == null || size == null || sha == null) {
    throw StateError('${book.id} 不能下载');
  }
  final dir = Directory(p.join(paths.base, 'import_tmp', 'library'))
    ..createSync(recursive: true);
  final part = File(
    p.join(dir.path, '${book.id}-${sha.substring(0, 12)}.part'),
  );
  await download(libraryUrl(file), part, size, onProgress ?? (_) {});
  if (!part.existsSync() || part.lengthSync() != size) {
    throw const DownloadError('下载中断了，请重试（已下载的部分会保留）');
  }
  if (await sha256OfFile(part.path) != sha) {
    part.deleteSync();
    throw const LibraryChecksumError();
  }
  final epub = File(p.join(dir.path, '${book.id}.epub'));
  await part.rename(epub.path);
  try {
    final fingerprint = await fingerprintOfFile(epub.path);
    final outcome = await service.run(
      FileImportSource(epub.path, name: '${book.title}.epub'),
    );
    return (outcome.bookId, fingerprint);
  } finally {
    try {
      epub.deleteSync();
    } on FileSystemException {
      // 临时文件删不掉不要紧，下次覆盖
    }
  }
}

final libraryDownloadProvider = Provider<LibraryDownload>(
  (ref) =>
      (url, part, size, onProgress) => downloadResumable(
        urls: [url],
        part: part,
        expectedBytes: size,
        client: HttpClient.new,
        onProgress: onProgress,
        cancelled: () => false,
      ),
);

/// 正在下载的书：编号 → 进度（0～1）。离开详情面板再回来也看得到进度。
class LibraryDownloads extends Notifier<Map<String, double>> {
  @override
  Map<String, double> build() => const {};

  /// 下载并放进书架，返回书的编号；已经在下载的书返回 null
  Future<String?> start(LibraryBook book) async {
    if (state.containsKey(book.id)) return null;
    state = {...state, book.id: 0};
    final paths = ref.read(appPathsProvider);
    try {
      final (id, fp) = await downloadLibraryBook(
        book,
        paths: paths,
        service: ImportService(
          repo: ref.read(bookRepositoryProvider),
          paths: paths,
        ),
        download: ref.read(libraryDownloadProvider),
        onProgress: (n) {
          if (state.containsKey(book.id) && book.size! > 0) {
            state = {...state, book.id: n / book.size!};
          }
        },
      );
      await ref.read(libraryDownloadedProvider.notifier).remember(book.id, fp);
      return id;
    } finally {
      state = {...state}..remove(book.id);
    }
  }
}

final libraryDownloadsProvider =
    NotifierProvider<LibraryDownloads, Map<String, double>>(
      LibraryDownloads.new,
    );
