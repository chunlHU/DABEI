import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../bookshelf/import/fingerprint.dart';
import '../bookshelf/import/import_service.dart';

/// 大备书库里的一本书（assets/library/catalog.json）。
///
/// 现在都是内置在安装包里的书；以后在线书库的书目用同样的字段，再加下载地址和校验值。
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
  });

  factory LibraryBook.fromJson(Map<String, Object?> j) => LibraryBook(
    id: j['id']! as String,
    title: j['title']! as String,
    author: j['author']! as String,
    cover: j['cover']! as String,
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

  /// 封面图片（assets/library/ 下的路径）
  final String cover;
  final String intro;

  /// 成书年代
  final String? era;

  /// 篇幅（"二十篇 · 五百零一章"）
  final String? extent;

  /// EPUB 文件（assets/library/ 下的路径）；还没上架的书为 null
  final String? file;
  final List<String> tags;

  /// 这一版精排的特点
  final List<String> highlights;

  /// 正文的语言：zh 中文、en 英文（以后会有英文原版书）
  final String lang;

  bool get available => file != null;
  String get coverAsset => '$libraryAssets/$cover';
  String? get fileAsset => file == null ? null : '$libraryAssets/$file';
}

const libraryAssets = 'assets/library';

List<LibraryBook> parseLibraryCatalog(String json) => [
  for (final b in (jsonDecode(json) as Map)['books'] as List)
    LibraryBook.fromJson((b as Map).cast()),
];

/// 书目
final libraryCatalogProvider = FutureProvider<List<LibraryBook>>(
  (ref) async => parseLibraryCatalog(
    await rootBundle.loadString('$libraryAssets/catalog.json'),
  ),
);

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

/// 这本书在书架上的编号；不在书架上（或还没上架）为 null
final libraryShelfIdProvider = Provider.family<String?, LibraryBook>((
  ref,
  book,
) {
  final asset = book.fileAsset;
  if (asset == null) return null;
  final fp = ref.watch(_libraryFingerprintProvider(asset)).value;
  final shelf = ref.watch(shelfProvider).value;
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
  if (asset == null) throw StateError('${book.id} 还没上架');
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

/// 用 App 的书架、文件夹放进书架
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
