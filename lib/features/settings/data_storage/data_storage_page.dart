import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/app_info.dart';
import '../../../app/app_restart.dart';
import '../../../app/format.dart';
import '../../../app/strings.dart';
import '../../../app/tablet.dart';
import '../../../app/theme.dart';
import '../../../app/toast.dart';
import '../../../data/app_paths.dart';
import '../../../data/providers.dart';
import '../../../platform/import_channel.dart';
import '../../../platform/platform_info.dart';
import '../../../platform/share_channel.dart';
import '../../notes/note_export.dart';
import '../../notes/note_repository.dart';
import '../../notes/obsidian_export.dart' show vaultRoot;
import 'backup_service.dart';
import 'storage_usage.dart';

/// 各类数据占的空间（我的页面和数据与存储页共用；每次打开重新算）
final storageUsageProvider = FutureProvider.autoDispose<StorageUsage>(
  (ref) => measureStorage(ref.watch(appPathsProvider)),
);

/// 我的 → 数据与存储：各类数据占多少空间；导出全部笔记；完整备份；从备份恢复。
class DataStoragePage extends ConsumerStatefulWidget {
  const DataStoragePage({super.key});

  @override
  ConsumerState<DataStoragePage> createState() => _DataStoragePageState();
}

class _DataStoragePageState extends ConsumerState<DataStoragePage> {
  @override
  Widget build(BuildContext context) {
    final u = ref.watch(storageUsageProvider).value;
    final p = context.palette;
    String size(int Function(StorageUsage) f) =>
        u == null ? '' : formatBytes(f(u));
    return Scaffold(
      appBar: AppBar(title: Text(S.meDataStorage)),
      body: ListView(
        padding: tabletListPadding(
          context,
          const EdgeInsets.only(top: 8, bottom: 32),
        ),
        children: [
          _Group(
            children: [
              _Row(
                icon: Icons.menu_book_outlined,
                title: S.dataBooks,
                value: u == null
                    ? ''
                    : '${S.dataBooksCount(u.bookFiles)} · ${formatBytes(u.books)}',
              ),
              _Row(
                icon: Icons.edit_note_rounded,
                title: S.dataDatabase,
                value: size((u) => u.database),
              ),
              _Row(
                icon: Icons.mic_none_rounded,
                title: S.dataVoice,
                value: u == null
                    ? ''
                    : '${S.dataVoiceCount(u.voiceFiles)} · ${formatBytes(u.voice)}',
              ),
              _Row(
                icon: Icons.image_outlined,
                title: S.dataImages,
                value: size((u) => u.images),
              ),
              if (u != null && u.fonts > 0)
                _Row(
                  icon: Icons.font_download_outlined,
                  title: S.dataFonts,
                  value: size((u) => u.fonts),
                ),
              _Row(
                icon: Icons.sd_storage_outlined,
                title: S.dataTotal,
                value: size((u) => u.total),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(36, 8, 36, 0),
            child: Text(
              S.dataWhere,
              style: TextStyle(fontSize: 12, color: p.inkFaint),
            ),
          ),
          const SizedBox(height: 18),
          _Group(
            children: [
              _Row(
                icon: Icons.ios_share_rounded,
                title: S.dataExportNotes,
                subtitle: SharePlatform.shareSheetOnly
                    ? S.dataExportNotesSubIos
                    : S.dataExportNotesSub,
                onTap: _exportNotes,
              ),
              _Row(
                icon: Icons.backup_outlined,
                title: S.dataBackup,
                subtitle: SharePlatform.shareSheetOnly
                    ? S.dataBackupSubIos
                    : S.dataBackupSub,
                onTap: _backup,
              ),
              _Row(
                icon: Icons.settings_backup_restore_rounded,
                title: S.dataRestore,
                subtitle: S.dataRestoreSub,
                onTap: _restore,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------- 导出全部笔记 ----------------

  Future<void> _exportNotes() async {
    final toast = Toaster.of(context);
    final all = await ref.read(noteRepositoryProvider).watchSearch('').first;
    if (all.isEmpty) {
      unawaited(toast.show(S.dataNoNotes));
      return;
    }
    if (!mounted) return;
    await exportNotes(context, ref, all);
  }

  // ---------------- 完整备份 ----------------

  Future<void> _backup() async {
    final toast = Toaster.of(context);
    if (!SharePlatform.supported) {
      unawaited(toast.show(S.shareUnsupported));
      return;
    }
    final paths = ref.read(appPathsProvider);
    final service = BackupService(
      db: ref.read(appDatabaseProvider),
      paths: paths,
    );
    // 临时文件 + 存进"下载"（iOS：存到"文件"里）的一份，大约要两倍的空间
    if (!await _enoughSpace(paths, await service.estimateSize() * 2)) {
      unawaited(toast.show(S.dataNoSpace));
      return;
    }
    final now = DateTime.now();
    final name = '${S.backupFilePrefix}-${_stamp(now)}.zip';
    final file = File(p.join(Directory.systemTemp.path, name));
    Future<void> create() => service.create(
      file.path,
      appVersion: appVersion,
      now: now,
      readme: (i) => S.backupReadme(
        _dateText(i.createdAt),
        i.books,
        i.notes,
        i.voices,
        vaultRoot,
      ),
    );
    if (SharePlatform.shareSheetOnly) {
      // iOS：没有"下载"文件夹，做好后直接弹分享面板，由用户选"存储到文件"（本机或 iCloud 云盘）、
      // 隔空投送到电脑等；面板关掉后再删临时文件
      try {
        await _withBusy(S.backupWorking, create);
        await SharePlatform.share(
          file.path,
          mime: 'application/zip',
          title: S.backupSend,
        );
      } catch (_) {
        unawaited(toast.show(S.backupFailed));
      } finally {
        _delete(file);
      }
      return;
    }
    String? uri;
    try {
      uri = await _withBusy(S.backupWorking, () async {
        await create();
        return SharePlatform.save(file.path, name, mime: 'application/zip');
      });
    } catch (_) {
      unawaited(toast.show(S.backupFailed));
      return;
    } finally {
      _delete(file);
    }
    if (uri == null) {
      unawaited(toast.show(S.backupFailed));
      return;
    }
    if (!mounted) return;
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.backupDoneTitle),
        content: Text(S.backupDoneBody(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.backupSend),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.confirm),
          ),
        ],
      ),
    );
    if (send == true) {
      await SharePlatform.share(
        uri,
        mime: 'application/zip',
        title: S.backupSend,
      );
    }
  }

  // ---------------- 从备份恢复 ----------------

  Future<void> _restore() async {
    final toast = Toaster.of(context);
    final restart = AppRestart.maybeOf(context);
    if (!ImportChannel.supported || restart == null) {
      unawaited(toast.show(S.restoreUnsupported));
      return;
    }
    final uri = await ImportChannel.pickBackup();
    if (uri == null || !mounted) return;
    final paths = ref.read(appPathsProvider);
    final db = ref.read(appDatabaseProvider);
    final zip = File(p.join(Directory.systemTemp.path, 'dabei_restore.zip'));
    final BackupInfo info;
    try {
      info = await _withBusy(S.restoreReading, () async {
        final src = await ImportChannel.open(uri);
        // 复制过来一份 + 解压出来一份
        if (!await _enoughSpace(paths, src.size * 2)) throw const _NoSpace();
        await src.copyTo(zip.path);
        return BackupService.inspect(zip.path);
      });
    } catch (e) {
      _delete(zip);
      unawaited(toast.show(_errorText(e)));
      return;
    } finally {
      ImportChannel.discardPicked(uri);
    }
    if (!mounted) return _delete(zip);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.restoreConfirmTitle(_dateText(info.createdAt))),
        content: Text(S.restoreConfirmBody(info.books, info.notes)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.restoreAction),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return _delete(zip);
    try {
      await _withBusy(
        S.restoreWorking,
        () => BackupService(db: db, paths: paths).prepareRestore(zip.path),
      );
    } catch (e) {
      unawaited(toast.show(_errorText(e)));
      return;
    } finally {
      _delete(zip);
    }
    // 换数据库：整个 App 重新来过（关掉数据库 → 换文件 → 重新打开，回到书架）
    await restart.run(
      busyText: S.restoreWorking,
      work: () async {
        await db.closeOnce();
        BackupService.commitRestore(paths);
      },
      message: () => S.restoreDone,
      failed: () => S.restoreFailed,
    );
  }

  // ---------------- 小工具 ----------------

  /// 做 [work] 时显示一个关不掉的"正在……"
  Future<T> _withBusy<T>(String text, Future<T> Function() work) async {
    final nav = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 18),
                Expanded(child: Text(text)),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      return await work();
    } finally {
      nav.pop();
    }
  }

  /// 剩余空间够不够 [need]（再留 20 MB）；读不到剩余空间时当作够
  static Future<bool> _enoughSpace(AppPaths paths, int need) async {
    final free = await PlatformInfo.freeSpace(paths.base);
    return free == null || free < 0 || free >= need + (20 << 20);
  }

  static String _errorText(Object e) => switch (e) {
    _NoSpace() => S.dataNoSpace,
    BackupError(problem: BackupProblem.notBackup) => S.restoreNotBackup,
    BackupError(problem: BackupProblem.tooNew) => S.restoreTooNew,
    BackupError(problem: BackupProblem.corrupt) => S.restoreCorrupt,
    _ => S.restoreFailed,
  };

  static void _delete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // 临时文件，删不掉也没关系
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// 文件名里的时间：2026-11-25-1430
  static String _stamp(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}';

  /// 给人看的时间：2026-11-25 14:30
  static String _dateText(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';
}

class _NoSpace implements Exception {
  const _NoSpace();
}

/// 一组行（和"我的"页面一样的圆角卡片）
class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const Divider(height: hairlineWidth, indent: 52),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.value = '',
    this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: p.accent),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(fontSize: 15, color: p.ink)),
                  if (subtitle case final s?)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        s,
                        style: TextStyle(fontSize: 12, color: p.inkFaint),
                      ),
                    ),
                ],
              ),
            ),
            if (value.isNotEmpty)
              Text(value, style: TextStyle(fontSize: 13, color: p.inkFaint)),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, color: p.inkFaint),
            ] else
              const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
