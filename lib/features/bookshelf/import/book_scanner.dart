import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../../../platform/import_channel.dart';
import 'import_service.dart';
import 'title_parser.dart';

/// 扫描导入：在手机存储（或选的文件夹）里找书，按格式分组，标出已经在书架上的，用户勾选后导入。
///
/// 只看文件名和大小，不读内容（几千个文件也几秒扫完）；导入时照常按内容指纹去重。

/// 扫描找哪些扩展名（和导入支持的一样）
const scanExtensions = {
  'txt', 'epub', 'pdf', 'mobi', 'azw3', 'azw', 'prc', 'html', 'htm', //
};

/// 分组：EPUB、TXT、PDF、MOBI / AZW3、网页
enum ScanGroup { epub, txt, pdf, mobi, html }

ScanGroup? scanGroupOf(String name) =>
    switch (p.extension(name).toLowerCase()) {
      '.epub' => ScanGroup.epub,
      '.txt' => ScanGroup.txt,
      '.pdf' => ScanGroup.pdf,
      '.mobi' || '.azw3' || '.azw' || '.prc' => ScanGroup.mobi,
      '.html' || '.htm' => ScanGroup.html,
      _ => null,
    };

/// 太小的 TXT（20 KB 以下，多半是说明、日志、歌词）默认不勾
const smallTxtBytes = 20 * 1024;

/// 扫到的一个文件。[path] 是本地路径（有"所有文件访问权限"时），[uri] 是选的文件夹里的地址（没有权限时）。
class FoundBook {
  const FoundBook({
    required this.name,
    required this.folder,
    required this.size,
    required this.modified,
    this.path,
    this.uri,
    this.onShelf = false,
  });

  final String name;

  /// 所在的文件夹（相对扫描的根目录，显示用）
  final String folder;
  final int size;
  final DateTime modified;
  final String? path;
  final String? uri;

  /// 书架上已经有了（同样大小，或者书名一样）
  final bool onShelf;

  ScanGroup get group => scanGroupOf(name) ?? ScanGroup.txt;

  /// 默认勾不勾：书架上已有的、太小的 TXT 不勾；网页也不勾（手机里有很多不是文章的网页文件，要用户自己挑）
  bool get suggested =>
      !onShelf &&
      group != ScanGroup.html &&
      !(group == ScanGroup.txt && size >= 0 && size < smallTxtBytes);

  /// 从哪里来（微信、QQ、下载……），显示成一个小标签；认不出时为 null
  String? get source {
    final f = folder.toLowerCase();
    if (f.contains('weixin') || f.contains('tencent/micromsg')) return 'wechat';
    if (f.contains('qqfile_recv') || f.contains('/qq') || f == 'download/qq') {
      return 'qq';
    }
    if (f.startsWith('download')) return 'download';
    return null;
  }

  FoundBook withOnShelf(bool v) => FoundBook(
    name: name,
    folder: folder,
    size: size,
    modified: modified,
    path: path,
    uri: uri,
    onShelf: v,
  );

  /// 导入用的来源
  Future<ImportSource> open() async =>
      path != null ? FileImportSource(path!) : ImportChannel.open(uri!);
}

/// 扫描本地文件夹 [root]（含子文件夹）。在后台 Isolate 里跑，不卡界面。
/// 跳过隐藏文件夹、Android/data、Android/obb（别的 App 的私有文件，读不了也不该读）、相机照片。
Future<List<FoundBook>> scanFolder(String root, {int limit = 3000}) =>
    Isolate.run(() => scanFolderSync(root, limit: limit));

List<FoundBook> scanFolderSync(String root, {int limit = 3000}) {
  final out = <FoundBook>[];
  final skip = {'android/data', 'android/obb', 'dcim'};
  void walk(Directory dir, String rel, int depth) {
    if (depth > 10 || out.length >= limit) return;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    for (final e in entries) {
      if (out.length >= limit) return;
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue;
      final path = rel.isEmpty ? name : '$rel/$name';
      if (e is Directory) {
        if (skip.contains(path.toLowerCase())) continue;
        walk(e, path, depth + 1);
      } else if (e is File) {
        final ext = p.extension(name).toLowerCase();
        if (ext.isEmpty || !scanExtensions.contains(ext.substring(1))) continue;
        try {
          final st = e.statSync();
          out.add(
            FoundBook(
              name: name,
              folder: rel,
              size: st.size,
              modified: st.modified,
              path: e.path,
            ),
          );
        } on FileSystemException {
          continue;
        }
      }
    }
  }

  walk(Directory(root), '', 0);
  return out;
}

/// 选的文件夹（系统文件夹选择器，没有"所有文件访问权限"时）里的书
Future<List<FoundBook>> scanPickedFolder(String uri) async => [
  for (final e in await ImportChannel.listFolder(uri, scanExtensions))
    FoundBook(
      name: e.name,
      folder: p.posix.dirname(e.path) == '.' ? '' : p.posix.dirname(e.path),
      size: e.size,
      modified: e.modified,
      uri: e.uri,
    ),
];

/// 书架上的一本书（标"已在书架"用）
typedef ShelfBookKey = ({String title, int size});

/// 标出书架上已经有的：大小一样，或者文件名解析出的书名和书架上的书名一样。
List<FoundBook> markOnShelf(List<FoundBook> found, List<ShelfBookKey> shelf) {
  final sizes = {for (final b in shelf) b.size};
  final titles = {for (final b in shelf) _norm(b.title)};
  return [
    for (final f in found)
      f.withOnShelf(
        (f.size > 0 && sizes.contains(f.size)) ||
            titles.contains(_norm(parseTxtFileName(f.name).title)),
      ),
  ];
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[\s　《》<>「」『』"“”·•_\-—]'), '');

/// 按格式分组（组内按 [sort] 排），没有书的组不出现
Map<ScanGroup, List<FoundBook>> groupFound(
  List<FoundBook> found, {
  ScanSort sort = ScanSort.name,
}) {
  final out = <ScanGroup, List<FoundBook>>{};
  for (final g in ScanGroup.values) {
    final list = found.where((f) => f.group == g).toList()
      ..sort(switch (sort) {
        ScanSort.name => (a, b) => a.name.compareTo(b.name),
        ScanSort.size => (a, b) => b.size.compareTo(a.size),
        ScanSort.time => (a, b) => b.modified.compareTo(a.modified),
      });
    if (list.isNotEmpty) out[g] = list;
  }
  return out;
}

enum ScanSort { name, size, time }
