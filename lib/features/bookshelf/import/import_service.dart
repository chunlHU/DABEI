import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/strings.dart';
import '../../../data/app_paths.dart';
import '../../../data/book_repository.dart';
import '../../../data/database.dart';
import '../../epub/epub_metadata.dart';
import '../../epub/zip_reader.dart';
import '../../html/html_to_epub.dart';
import '../../mobi/mobi_reader.dart';
import '../../mobi/mobi_to_epub.dart';
import '../../txt/txt_reader.dart';
import 'fingerprint.dart';
import 'title_parser.dart';

/// 一个待导入的文件。安卓上是 content:// URI（见 lib/platform/import_channel.dart），
/// 测试里是本地文件。
abstract class ImportSource {
  String get name;
  int get size;

  Future<Uint8List> read(int offset, int length);

  /// 以流的方式复制到 [path]（不一次性读进内存）。
  Future<void> copyTo(
    String path, {
    void Function(int copied, int total)? onProgress,
  });
}

/// 本地文件（测试用；iOS 以后从沙盒外复制进来时也可以用）。
class FileImportSource implements ImportSource {
  FileImportSource(this.path, {String? name})
    : name = name ?? p.basename(path),
      size = File(path).lengthSync();

  final String path;
  @override
  final String name;
  @override
  final int size;

  @override
  Future<Uint8List> read(int offset, int length) async {
    final raf = await File(path).open();
    try {
      await raf.setPosition(offset);
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> copyTo(
    String dest, {
    void Function(int, int)? onProgress,
  }) async {
    await File(path).copy(dest);
    onProgress?.call(size, size);
  }
}

/// 导入结果。
sealed class ImportOutcome {
  const ImportOutcome(this.bookId, this.title);

  final String bookId;
  final String title;
}

/// 新导入的书
class Imported extends ImportOutcome {
  const Imported(
    super.bookId,
    super.title, {
    this.subjects = const [],
    this.isPdf = false,
  });

  /// EPUB 自带的分类（导入后问用户要不要当标签用）
  final List<String> subjects;

  /// PDF 既可能是书也可能是论文，导入后问用户是哪一种
  final bool isPdf;
}

/// 同一个文件已经在书架上
class AlreadyOnShelf extends ImportOutcome {
  const AlreadyOnShelf(super.bookId, super.title);
}

/// 以前删除过、或其他设备同步过来但本机没有文件的书，重新关联上了文件，进度和笔记都还在
class Restored extends ImportOutcome {
  const Restored(super.bookId, super.title);
}

/// 导入失败，[message] 直接给用户看。
class ImportError implements Exception {
  const ImportError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 导入的文件格式。MOBI / AZW3、网页（HTML）导入时转成 EPUB，书架上存的格式是 epub；
/// PDF 原样存。网页的资源类型记成"网页"。
enum BookFormat { txt, epub, mobi, pdf, html }

const _htmlExtensions = {'.html', '.htm', '.xhtml', '.shtml'};

/// 文件开头像网页：`<!doctype html`、`<html`（前面可以有 BOM 和空白）
bool _looksLikeHtml(Uint8List head) {
  final s = String.fromCharCodes(head.take(512)).trimLeft().toLowerCase();
  final t = s.startsWith('\u00ef\u00bb\u00bf') ? s.substring(3).trimLeft() : s;
  return t.startsWith('<!doctype html') || t.startsWith('<html');
}

const _mobiExtensions = {'.mobi', '.azw3', '.azw', '.prc'};

/// 根据扩展名和文件开头判断格式；不支持时返回 null。
BookFormat? detectFormat(String name, Uint8List head) {
  final ext = p.extension(name).toLowerCase();
  if (ext == '.txt') return BookFormat.txt;
  if (ext == '.epub') return BookFormat.epub;
  if (_mobiExtensions.contains(ext)) return BookFormat.mobi;
  if (ext == '.pdf') return BookFormat.pdf;
  if (_htmlExtensions.contains(ext)) return BookFormat.html;
  if (head.length >= 5 && String.fromCharCodes(head.sublist(0, 5)) == '%PDF-') {
    return BookFormat.pdf;
  }
  // PalmDB 文件第 60–67 字节是 "BOOKMOBI"
  if (head.length >= 68 &&
      String.fromCharCodes(head.sublist(60, 68)) == 'BOOKMOBI') {
    return BookFormat.mobi;
  }
  final isZip =
      head.length >= 4 &&
      head[0] == 0x50 &&
      head[1] == 0x4B &&
      head[2] == 3 &&
      head[3] == 4;
  if (isZip) return BookFormat.epub;
  if (_looksLikeHtml(head)) return BookFormat.html;
  // 没有扩展名或扩展名不认识：内容像文本就按 TXT 处理（UTF-16 有 BOM，其余编码不会出现 0 字节）
  final utf16 =
      head.length >= 2 &&
      ((head[0] == 0xFF && head[1] == 0xFE) ||
          (head[0] == 0xFE && head[1] == 0xFF));
  if (utf16 || !head.contains(0)) return BookFormat.txt;
  return null;
}

/// 导入一本书：算指纹 → 去重 → 复制到 App 私有目录 → 解析书名作者封面 → 写库。
class ImportService {
  ImportService({
    required this.repo,
    required this.paths,
    this.pdfCover,
    this.freeSpace,
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v4;

  final BookRepository repo;
  final AppPaths paths;

  /// PDF 第一页渲染成 PNG 做封面（用手机自带的 PDF 渲染；测试里没有，传 null 就用文字封面）
  final Future<Uint8List?> Function(String pdfPath)? pdfCover;

  /// 手机还剩多少空间（字节）；拿不到时返回 null（不检查）
  final Future<int?> Function()? freeSpace;

  /// 单个文件最大 1 GB
  static const maxBytes = 1 << 30;
  final DateTime Function() _now;
  final String Function() _newId;

  Future<ImportOutcome> run(
    ImportSource src, {
    void Function(int copied, int total)? onProgress,
  }) async {
    if (src.size == 0) throw ImportError(S.importErrorEmpty);
    if (src.size > maxBytes) throw ImportError(S.importErrorTooLarge);
    final head = await src.read(0, src.size < 4096 ? src.size : 4096);
    // KFX：亚马逊的新格式，基本都有 DRM，不支持
    if (p.extension(src.name).toLowerCase() == '.kfx' ||
        (head.length >= 4 &&
            String.fromCharCodes(head.sublist(0, 4)) == 'CONT')) {
      throw ImportError(S.importErrorKfx);
    }
    final format = detectFormat(src.name, head);
    if (format == null) throw ImportError(S.importErrorFormat);

    final fingerprint = await quickFingerprint(src.size, src.read);
    final existing = await repo.byFingerprint(fingerprint);
    if (existing != null) {
      final file = existing.filePath == null
          ? null
          : File(paths.abs(existing.filePath!));
      final hasFile = file != null && file.existsSync();
      if (existing.deletedAt == null && hasFile) {
        return AlreadyOnShelf(existing.id, existing.title);
      }
      // 已删除，或本机没有文件：把文件补回来，保留原来的进度和笔记
      final rel = hasFile
          ? existing.filePath!
          : await _store(src, existing.id, format, onProgress);
      String? cover;
      if (existing.coverPath == null) {
        cover = switch (format) {
          BookFormat.txt => null,
          BookFormat.pdf => await _pdfCover(paths.abs(rel), existing.id),
          _ => (await _epubInfo(paths.abs(rel), existing.id)).cover,
        };
      }
      await repo.restore(existing.id, filePath: rel, coverPath: cover);
      return Restored(existing.id, existing.title);
    }

    final id = _newId();
    final rel = await _store(src, id, format, onProgress);
    try {
      final abs = paths.abs(rel);
      String title;
      String? author, cover, encoding;
      var subjects = const <String>[];
      if (format == BookFormat.txt) {
        encoding = (await TxtSource.open(abs)).encoding.id;
        final parsed = parseTxtFileName(src.name);
        title = parsed.title;
        author = parsed.author;
      } else if (format == BookFormat.pdf) {
        // PDF：书名作者从文件名来，第一页做封面
        final parsed = parseTxtFileName(src.name);
        title = parsed.title;
        author = parsed.author;
        cover = await _pdfCover(abs, id);
      } else {
        final info = await _epubInfo(abs, id);
        final parsed = parseTxtFileName(src.name);
        title = cleanMetaText(info.meta.title) ?? parsed.title;
        author = cleanMetaText(info.meta.author) ?? parsed.author;
        cover = info.cover;
        subjects = info.meta.subjects;
      }
      final now = _now().millisecondsSinceEpoch;
      await repo.insert(
        BooksCompanion.insert(
          id: id,
          fingerprint: fingerprint,
          // MOBI / AZW3 已经转成了 EPUB
          format: switch (format) {
            BookFormat.txt => 'txt',
            BookFormat.pdf => 'pdf',
            _ => 'epub',
          },
          title: title,
          author: Value(author),
          coverPath: Value(cover),
          filePath: Value(rel),
          fileSize: src.size,
          encoding: Value(encoding),
          kind: Value(format == BookFormat.html ? 'web' : null),
          addedAt: now,
          updatedAt: now,
        ),
      );
      return Imported(
        id,
        title,
        subjects: subjects,
        isPdf: format == BookFormat.pdf,
      );
    } catch (e) {
      await _deleteQuietly(paths.abs(rel));
      if (e is ImportError) rethrow;
      throw ImportError(switch (format) {
        BookFormat.epub => S.importErrorEpub,
        BookFormat.mobi => S.importErrorMobi,
        BookFormat.html => S.importErrorHtml,
        BookFormat.txt || BookFormat.pdf => '${S.importErrorGeneric}：$e',
      });
    }
  }

  /// 网盘同步下载下来的书籍文件，放回书架上的这本书（"本机未导入"的）。
  /// 按云端的文件名对上，不再比指纹：MOBI 导入时转成了 EPUB，传的是 EPUB，指纹和原书不同。
  /// 只补本机的文件和封面，不改修改时间（不算一次改动，不会再同步出去）。
  Future<void> attachFile(Book book, File file) async {
    final src = FileImportSource(file.path, name: 'book.${book.format}');
    final head = await src.read(0, src.size < 4096 ? src.size : 4096);
    final format = detectFormat(src.name, head);
    if (format == null || format == BookFormat.mobi) {
      throw ImportError(S.importErrorFormat);
    }
    final rel = await _store(src, book.id, format, null);
    String? cover;
    if (book.coverPath == null) {
      try {
        cover = switch (format) {
          BookFormat.txt => null,
          BookFormat.pdf => await _pdfCover(paths.abs(rel), book.id),
          _ => (await _epubInfo(paths.abs(rel), book.id)).cover,
        };
      } on ImportError {
        cover = null;
      }
    }
    await repo.attachFile(book.id, filePath: rel, coverPath: cover);
  }

  /// PDF 封面：第一页的图片存成 covers/{id}.png；做不出来返回 null（显示文字封面）
  Future<String?> _pdfCover(String abs, String id) async {
    final png = await pdfCover?.call(abs);
    if (png == null || png.isEmpty) return null;
    final dir = Directory(paths.abs(AppPaths.coversDir));
    if (!dir.existsSync()) await dir.create(recursive: true);
    final rel = p.join(AppPaths.coversDir, '$id.png');
    await File(paths.abs(rel)).writeAsBytes(png);
    return rel;
  }

  /// 复制进来；MOBI / AZW3 再在后台转成 EPUB（原文件不留）。返回书架上存的相对路径。
  Future<String> _store(
    ImportSource src,
    String id,
    BookFormat format,
    void Function(int, int)? onProgress,
  ) async {
    // 先看空间够不够：复制一份；MOBI / AZW3、网页转换时原文件和转出来的 EPUB 同时在
    final free = await freeSpace?.call();
    final need =
        (src.size *
                (format == BookFormat.mobi || format == BookFormat.html
                    ? 3
                    : 1.2))
            .ceil();
    if (free != null && free >= 0 && free < need + (20 << 20)) {
      throw ImportError(S.importErrorNoSpace);
    }
    final rel = await _copy(src, id, format, onProgress);
    if (format == BookFormat.html) return _convertHtml(rel, id, src.name);
    if (format != BookFormat.mobi) return rel;
    final epubRel = p.join(AppPaths.booksDir, '$id.epub');
    final from = paths.abs(rel), to = paths.abs(epubRel);
    try {
      await Isolate.run(() => convertMobiFile(from, to));
      return epubRel;
    } on MobiException catch (e) {
      await _deleteQuietly(to);
      throw ImportError(switch (e.problem) {
        MobiProblem.drm => S.importErrorDrm,
        MobiProblem.notMobi when e.detail == 'kfx' => S.importErrorKfx,
        _ => S.importErrorMobi,
      });
    } catch (_) {
      await _deleteQuietly(to);
      throw ImportError(S.importErrorMobi);
    } finally {
      await _deleteQuietly(from);
    }
  }

  /// 网页在后台转成 EPUB（原文件不留），返回 EPUB 的相对路径
  Future<String> _convertHtml(String rel, String id, String name) async {
    final epubRel = p.join(AppPaths.booksDir, '$id.epub');
    final from = paths.abs(rel), to = paths.abs(epubRel);
    final title = parseTxtFileName(name).title;
    try {
      await Isolate.run(() => convertHtmlFile(from, to, title));
      return epubRel;
    } catch (_) {
      await _deleteQuietly(to);
      throw ImportError(S.importErrorHtml);
    } finally {
      await _deleteQuietly(from);
    }
  }

  /// 复制到 books/{id}.{扩展名}，返回相对路径。先写到 .part 再改名，中途失败不会留下半个文件。
  Future<String> _copy(
    ImportSource src,
    String id,
    BookFormat format,
    void Function(int, int)? onProgress,
  ) async {
    final dir = Directory(paths.abs(AppPaths.booksDir));
    if (!dir.existsSync()) await dir.create(recursive: true);
    final rel = p.join(AppPaths.booksDir, '$id.${format.name}');
    final part = '${paths.abs(rel)}.part';
    try {
      await src.copyTo(part, onProgress: onProgress);
      if (File(part).lengthSync() != src.size) {
        throw ImportError(S.importErrorCopy);
      }
      await File(part).rename(paths.abs(rel));
      return rel;
    } on ImportError {
      await _deleteQuietly(part);
      rethrow;
    } catch (e) {
      await _deleteQuietly(part);
      throw ImportError('${S.importErrorCopy}（$e）');
    }
  }

  Future<({EpubMetadata meta, String? cover})> _epubInfo(
    String abs,
    String id,
  ) async {
    final ZipReader zip;
    try {
      zip = await ZipReader.open(abs);
    } on FormatException {
      throw ImportError(S.importErrorEpub);
    }
    try {
      final meta = readEpubMetadata(zip);
      String? cover;
      final entry = meta.coverEntry;
      final bytes = entry == null ? null : zip.read(entry);
      if (bytes != null && bytes.isNotEmpty) {
        final dir = Directory(paths.abs(AppPaths.coversDir));
        if (!dir.existsSync()) await dir.create(recursive: true);
        cover = p.join(AppPaths.coversDir, '$id.${meta.coverExtension}');
        await File(paths.abs(cover)).writeAsBytes(bytes);
      }
      return (meta: meta, cover: cover);
    } on FormatException {
      throw ImportError(S.importErrorEpub);
    } finally {
      await zip.close();
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }
}
