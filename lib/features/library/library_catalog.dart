import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../bookshelf/import/fingerprint.dart';
import '../bookshelf/import/import_service.dart';
import 'library_remote.dart';

/// 大备书库里的一本书。
///
/// 两种来源，字段一样：安装包里自带的（assets/library/catalog.json），
/// 和官网上的在线书库（[remote]，书目和封面见 library_remote.dart，书点了“下载”才下）。
class LibraryBook {
  const LibraryBook({
    required this.id,
    required this.title,
    required this.author,
    required this.cover,
    required this.intro,
    this.era,
    this.extent,
    this.file,
    this.tags = const [],
    this.highlights = const [],
    this.lang = 'zh',
    this.remote = false,
    this.size,
    this.sha256,
    this.updatedAt = 0,
    this.localCover,
  });

  factory LibraryBook.fromJson(Map<String, Object?> j) => LibraryBook(
    id: j['id']! as String,
    title: j['title']! as String,
    author: j['author']! as String,
    cover: j['cover'] as String?,
    intro: j['intro']! as String,
    era: j['era'] as String?,
    extent: j['extent'] as String?,
    file: j['file'] as String?,
    tags: [...?(j['tags'] as List?)?.cast<String>()],
    highlights: [...?(j['highlights'] as List?)?.cast<String>()],
    lang: j['lang'] as String? ?? 'zh',
  );

  final String id;
  final String title;
  final String author;

  /// 封面图片：自带的书是 assets/library/ 下的路径，在线的书是书库文件夹下的路径；没有时为 null
  final String? cover;
  final String intro;

  /// 成书年代
  final String? era;

  /// 篇幅（"二十篇 · 五百零一章"）
  final String? extent;

  /// EPUB 文件：自带的书是 assets/library/ 下的路径，在线的书是书库文件夹下的路径；
  /// 还没上架的书为 null
  final String? file;
  final List<String> tags;

  /// 这一版精排的特点
  final List<String> highlights;

  /// 正文的语言：zh 中文、en 英文原版
  final String lang;

  /// 在线书库的书（要下载）
  final bool remote;

  /// 在线的书：文件大小（字节）和 SHA-256，下载完核对
  final int? size;
  final String? sha256;

  /// 在线的书：书库后台最后一次改它的时间（毫秒），换了封面时用来换掉缓存
  final int updatedAt;

  /// 在线的书：已经存到手机上的封面文件
  final String? localCover;

  bool get available => file != null;
  String? get coverAsset =>
      remote || cover == null ? null : '$libraryAssets/$cover';
  String? get fileAsset =>
      remote || file == null ? null : '$libraryAssets/$file';

  LibraryBook withLocalCover(String? path) => LibraryBook(
    id: id,
    title: title,
    author: author,
    cover: cover,
    intro: intro,
    era: era,
    extent: extent,
    file: file,
    tags: tags,
    highlights: highlights,
    lang: lang,
    remote: remote,
    size: size,
    sha256: sha256,
    updatedAt: updatedAt,
    localCover: path,
  );
}

const libraryAssets = 'assets/library';

List<LibraryBook> parseLibraryCatalog(String json) => [
  for (final b in (jsonDecode(json) as Map)['books'] as List)
    LibraryBook.fromJson((b as Map).cast()),
];

/// 安装包里自带的书目
final builtInLibraryProvider = FutureProvider<List<LibraryBook>>(
  (ref) async => parseLibraryCatalog(
    await rootBundle.loadString('$libraryAssets/catalog.json'),
  ),
);

/// 书库的全部书目：自带的在前，在线书库多出来的接在后面。
/// 同一本书（编号相同）两边都有时用自带的，不用联网；自带的还没上架、在线的已经上架时用在线的。
List<LibraryBook> mergeLibrary(
  List<LibraryBook> builtIn,
  List<LibraryBook> remote,
) {
  final online = {for (final b in remote) b.id: b};
  final ids = {for (final b in builtIn) b.id};
  return [
    for (final b in builtIn)
      if (!b.available && (online[b.id]?.available ?? false))
        online[b.id]!
      else
        b,
    for (final b in remote)
      if (!ids.contains(b.id)) b,
  ];
}

/// 书目（读这个不会联网：在线书目用上次存在手机上的，书库页打开时才去刷新）
final libraryCatalogProvider = FutureProvider<List<LibraryBook>>((ref) async {
  final builtIn = await ref.watch(builtInLibraryProvider.future);
  final remote = ref.watch(remoteLibraryProvider).value ?? const [];
  return mergeLibrary(builtIn, remote);
});

/// 内置 EPUB 的文件指纹（和导入时算的一样，用来认出书架上是不是已经有这本书）
final _libraryFingerprintProvider = FutureProvider.family<String, String>((
  ref,
  asset,
) async {
  final bytes = (await rootBundle.load(asset)).buffer.asUint8List();
  return quickFingerprint(
    bytes.length,
    (offset, length) async => bytes.sublist(offset, offset + length),
  );
});

/// 这本书在书架上的编号；不在书架上（或还没上架）为 null。
/// 自带的书看内置文件的指纹；在线的书看下载时记下的指纹。
final libraryShelfIdProvider = Provider.family<String?, LibraryBook>((
  ref,
  book,
) {
  if (!book.available) return null;
  final asset = book.fileAsset;
  final fp = asset != null
      ? ref.watch(_libraryFingerprintProvider(asset)).value
      : ref.watch(libraryDownloadedProvider).value?[book.id];
  // 含隐藏书单里的书：不然会当成没加过，再加一次
  final shelf = ref.watch(allShelfProvider).value;
  if (fp == null || shelf == null) return null;
  for (final i in shelf) {
    if (i.book.fingerprint == fp && !i.missingFile) return i.book.id;
  }
  return null;
});

/// 把内置的书放进书架（和导入一本 EPUB 一样：封面、目录、进度、笔记都照常），返回书的编号。
/// 以前删掉过的话，原来的进度和笔记会回来。
Future<String> addLibraryBook(
  LibraryBook book, {
  required AppPaths paths,
  required ImportService service,
  AssetBundle? bundle,
}) async {
  final asset = book.fileAsset;
  if (asset == null) throw StateError('${book.id} 不是自带的书');
  final data = await (bundle ?? rootBundle).load(asset);
  final dir = Directory(p.join(paths.base, 'import_tmp'))
    ..createSync(recursive: true);
  final tmp = File(p.join(dir.path, '${book.id}.epub'));
  await tmp.writeAsBytes(data.buffer.asUint8List(), flush: true);
  try {
    final outcome = await service.run(
      FileImportSource(tmp.path, name: '${book.title}.epub'),
    );
    return outcome.bookId;
  } finally {
    try {
      tmp.deleteSync();
    } on FileSystemException {
      // 临时文件删不掉不要紧，下次覆盖
    }
  }
}

/// 用 App 的书架、文件夹放进书架（自带的书）
final libraryAdderProvider = Provider<Future<String> Function(LibraryBook)>(
  (ref) =>
      (book) => addLibraryBook(
        book,
        paths: ref.read(appPathsProvider),
        service: ImportService(
          repo: ref.read(bookRepositoryProvider),
          paths: ref.read(appPathsProvider),
        ),
      ),
);
