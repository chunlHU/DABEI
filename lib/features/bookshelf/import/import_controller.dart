import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../app/strings.dart';
import '../../../data/app_paths.dart';
import '../../../data/providers.dart';
import '../../../platform/import_channel.dart';
import '../../../platform/platform_info.dart';
import '../../epub/zip_reader.dart';
import '../../pdf/engine/pdf_engine.dart';
import '../library.dart';
import 'archive_import.dart';
import 'import_service.dart';

enum ImportTaskStatus { waiting, copying, done, failed }

/// 导入队列里的一个文件。
class ImportTask {
  const ImportTask({
    required this.id,
    required this.name,
    this.copied = 0,
    this.total = 0,
    this.status = ImportTaskStatus.waiting,
  });

  final int id;
  final String name;
  final int copied;
  final int total;
  final ImportTaskStatus status;

  double? get progress => total > 0 ? (copied / total).clamp(0, 1) : null;

  ImportTask copyWith({
    int? copied,
    int? total,
    ImportTaskStatus? status,
    String? name,
  }) => ImportTask(
    id: id,
    name: name ?? this.name,
    copied: copied ?? this.copied,
    total: total ?? this.total,
    status: status ?? this.status,
  );
}

/// 导入完成后给用户的提示。[openBookId] 不为空时自动打开这本书（"用其他应用打开"的场景）。
class ImportNotice {
  const ImportNotice(
    this.serial,
    this.text, {
    this.openBookId,
    this.suggestedTags = const [],
    this.newPdfs = const [],
  });

  final int serial;
  final String text;
  final String? openBookId;

  /// 新导入的 EPUB 自带的分类：（书 id、书名、建议的标签）。导入后问用户要不要用
  final List<(String, String, List<String>)> suggestedTags;

  /// 新导入的 PDF：（书 id、书名）。导入后问用户是书籍还是文献
  final List<(String, String)> newPdfs;
}

class ImportState {
  const ImportState({this.tasks = const [], this.notice});

  final List<ImportTask> tasks;
  final ImportNotice? notice;

  bool get busy => tasks.isNotEmpty;
}

/// 导入队列：一个一个处理，不卡界面，每个文件显示复制进度。
class ImportController extends Notifier<ImportState> {
  int _seq = 0;
  int _noticeSerial = 0;
  final _queue =
      <({int id, Future<ImportSource> Function() open, String? temp})>[];
  final _outcomes = <ImportOutcome>[];
  final _failures = <String>[];
  bool _running = false;
  bool _openWhenDone = false;
  int _batchSize = 0;

  static const _hintKey = 'hint.deleteOriginal.shown';

  @override
  ImportState build() => const ImportState();

  /// 打开系统文件选择器并导入选中的文件。
  Future<void> pickAndImport() async {
    if (!ImportChannel.supported) {
      _notify(S.importUnsupportedPlatform);
      return;
    }
    final uris = await ImportChannel.pickFiles();
    await importUris(uris);
  }

  /// 导入 URI（选择器或"用其他应用打开"）。[openWhenDone] 为 true 且只有一个文件时，导入后直接打开。
  Future<void> importUris(List<String> uris, {bool openWhenDone = false}) =>
      importSources([
        for (final u in uris)
          (
            name: Uri.decodeFull(u).split('/').last,
            open: () => ImportChannel.open(u),
          ),
      ], openWhenDone: openWhenDone);

  /// 导入 App 自己临时存的文件（Wi-Fi 传书收到的）：导入完（成功或失败）就删掉
  Future<void> importTempFiles(List<({String path, String name})> files) =>
      importSources(
        [
          for (final f in files)
            (
              name: f.name,
              open: () async => FileImportSource(f.path, name: f.name),
            ),
        ],
        temps: [for (final f in files) f.path],
      );

  /// 测试也直接用这个入口。[temps] 和 [sources] 一一对应：导入后要删掉的临时文件。
  Future<void> importSources(
    List<({String name, Future<ImportSource> Function() open})> sources, {
    bool openWhenDone = false,
    List<String?>? temps,
  }) async {
    if (sources.isEmpty) return;
    if (!_running) {
      _outcomes.clear();
      _failures.clear();
      _batchSize = 0;
      _openWhenDone = openWhenDone;
    }
    _batchSize += sources.length;
    final added = <ImportTask>[];
    for (final (i, s) in sources.indexed) {
      final id = ++_seq;
      _queue.add((id: id, open: s.open, temp: temps?[i]));
      added.add(ImportTask(id: id, name: s.name));
    }
    state = ImportState(
      tasks: [...state.tasks, ...added],
      notice: state.notice,
    );
    if (!_running) await _drain();
  }

  Future<void> _drain() async {
    _running = true;
    final service = ImportService(
      repo: ref.read(bookRepositoryProvider),
      paths: ref.read(appPathsProvider),
      pdfCover: pdfCoverPng,
      freeSpace: () => PlatformInfo.freeSpace(ref.read(appPathsProvider).base),
    );
    while (_queue.isNotEmpty) {
      final job = _queue.removeAt(0);
      _update(job.id, (t) => t.copyWith(status: ImportTaskStatus.copying));
      String? tmp;
      var name = _task(job.id)?.name ?? '';
      try {
        var src = await job.open();
        name = src.name;
        _update(job.id, (t) => t.copyWith(name: src.name, total: src.size));
        if (src.size < 0) {
          // 少数应用不提供文件大小：先复制到临时文件再导入
          tmp = p.join(
            ref.read(appPathsProvider).base,
            'import_tmp',
            const Uuid().v4(),
          );
          Directory(p.dirname(tmp)).createSync(recursive: true);
          await src.copyTo(tmp);
          src = FileImportSource(tmp, name: src.name);
        }
        final head = await src.read(0, src.size < 8 ? src.size : 8);
        switch (archiveKindOf(src.name, head)) {
          case ArchiveKind.unsupported:
            throw ImportError(S.importErrorArchiveFormat);
          case ArchiveKind.zip:
            // 压缩包：里面的书一本一本解出来导入，算进这一批的数量里
            await _runArchive(job.id, src, service);
          case null:
            final outcome = await service.run(
              src,
              onProgress: (c, total) =>
                  _update(job.id, (t) => t.copyWith(copied: c, total: total)),
            );
            _outcomes.add(outcome);
        }
        _update(job.id, (t) => t.copyWith(status: ImportTaskStatus.done));
      } catch (e) {
        _failures.add(
          '《${_stripExt(name)}》${e is ImportError ? e.message : '${S.importErrorGeneric}：$e'}',
        );
        _update(job.id, (t) => t.copyWith(status: ImportTaskStatus.failed));
      } finally {
        for (final t in [tmp, job.temp]) {
          if (t == null) continue;
          try {
            File(t).deleteSync();
          } catch (_) {}
        }
      }
    }
    _running = false;
    await _finishBatch();
  }

  /// 导入 zip 里的书（[src] 是压缩包）。不是本地文件的先复制一份（zip 要随机读目录）。
  /// 包本身坏了、没有书时抛 [ImportError]；里面某一本失败只记下这一本，接着导下一本。
  Future<void> _runArchive(
    int id,
    ImportSource src,
    ImportService service,
  ) async {
    final base = ref.read(appPathsProvider).base;
    final dir = p.join(base, 'import_tmp');
    Directory(dir).createSync(recursive: true);
    String? copied;
    try {
      final String zipPath;
      if (src is FileImportSource) {
        zipPath = src.path;
      } else {
        zipPath = copied = p.join(dir, '${const Uuid().v4()}.zip');
        await src.copyTo(
          zipPath,
          onProgress: (c, total) =>
              _update(id, (t) => t.copyWith(copied: c, total: total)),
        );
      }
      final List<ZipEntry> books;
      try {
        final zip = await ZipReader.open(zipPath);
        try {
          books = booksInZip(zip);
        } finally {
          await zip.close();
        }
      } on FormatException {
        throw ImportError(S.importErrorArchiveBroken);
      }
      if (books.isEmpty) throw ImportError(S.importErrorArchiveEmpty);
      // 一个压缩包算成里面那几本：导完的提示按本数说
      _batchSize += books.length - 1;
      final archive = p.basenameWithoutExtension(src.name);
      for (final (i, e) in books.indexed) {
        final book = archiveEntryBaseName(e.name);
        _update(
          id,
          (t) => t.copyWith(
            name: S.importArchiveItem(
              archive,
              '$book（${i + 1}/${books.length}）',
            ),
            copied: 0,
            total: e.size,
          ),
        );
        final out = p.join(dir, '${const Uuid().v4()}${p.extension(book)}');
        try {
          if (e.encrypted) throw ImportError(S.importErrorArchivePassword);
          if (e.size > ImportService.maxBytes) {
            throw ImportError(S.importErrorTooLarge);
          }
          // 解出来一份、导入时再复制一份
          final free = await PlatformInfo.freeSpace(base);
          if (free != null && free < e.size * 2 + (32 << 20)) {
            throw ImportError(S.importErrorNoSpace);
          }
          try {
            await extractZipEntry(
              zipPath,
              e.name,
              out,
              maxBytes: ImportService.maxBytes,
            );
          } on FormatException {
            throw ImportError(S.importErrorArchiveBroken);
          }
          _outcomes.add(
            await service.run(
              FileImportSource(out, name: book),
              onProgress: (c, total) =>
                  _update(id, (t) => t.copyWith(copied: c, total: total)),
            ),
          );
        } catch (err) {
          _failures.add(
            '《${_stripExt(book)}》${err is ImportError ? err.message : '${S.importErrorGeneric}：$err'}',
          );
        } finally {
          try {
            File(out).deleteSync();
          } catch (_) {}
        }
      }
    } finally {
      if (copied != null) {
        try {
          File(copied).deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _finishBatch() async {
    final repo = ref.read(bookRepositoryProvider);
    final added = _outcomes.whereType<Imported>().length;
    final present = _outcomes.whereType<AlreadyOnShelf>().toList();
    final restored = _outcomes.whereType<Restored>().toList();
    String text;
    if (_batchSize == 1) {
      if (_failures.isNotEmpty) {
        text = _failures.single;
      } else {
        final o = _outcomes.single;
        text = switch (o) {
          Imported() => S.importDoneOne(o.title),
          AlreadyOnShelf() => S.importAlreadyOnShelf(o.title),
          Restored() => S.importRestored(o.title),
        };
      }
    } else {
      text = S.importDoneMany(
        added,
        present.length + restored.length,
        _failures.length,
      );
      if (_failures.isNotEmpty) text += '\n${_failures.join('\n')}';
    }
    // 第一次导入新书时提示：书已复制到 App 内，原文件可以删除
    if (added > 0 && await repo.getSetting(_hintKey) == null) {
      text += '\n${S.importHintDeleteOriginal}';
      await repo.setSetting(_hintKey, 'true');
    }
    final open = _openWhenDone && _batchSize == 1 && _outcomes.length == 1
        ? _outcomes.single.bookId
        : null;
    final suggested = [
      for (final o in _outcomes.whereType<Imported>())
        if (tagsFromSubjects(o.subjects) case final t when t.isNotEmpty)
          (o.bookId, o.title, t),
    ];
    final pdfs = [
      for (final o in _outcomes.whereType<Imported>())
        if (o.isPdf) (o.bookId, o.title),
    ];
    state = ImportState(
      tasks: const [],
      notice: ImportNotice(
        ++_noticeSerial,
        text,
        openBookId: open,
        suggestedTags: suggested,
        newPdfs: pdfs,
      ),
    );
  }

  void _notify(String text) {
    state = ImportState(
      tasks: state.tasks,
      notice: ImportNotice(++_noticeSerial, text),
    );
  }

  ImportTask? _task(int id) {
    for (final t in state.tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _update(int id, ImportTask Function(ImportTask) f) {
    state = ImportState(
      tasks: [for (final t in state.tasks) t.id == id ? f(t) : t],
      notice: state.notice,
    );
  }

  static String _stripExt(String name) => name.replaceAll(
    RegExp(r'\.(txt|epub|pdf|mobi|azw3?|prc)$', caseSensitive: false),
    '',
  );
}

final importControllerProvider =
    NotifierProvider<ImportController, ImportState>(ImportController.new);
