import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/format.dart';
import '../../../app/pills.dart';
import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../../../app/toast.dart';
import '../../../data/app_paths.dart';
import '../../../data/providers.dart';
import '../../../platform/import_channel.dart';
import '../../../platform/reader_platform.dart';
import 'book_scanner.dart';
import 'import_controller.dart';
import 'wifi_transfer.dart';

/// 书架的"+"：从本机导入、Wi-Fi 传书、扫描文件夹、智能扫描
Future<void> showImportMenu(
  BuildContext context,
  WidgetRef ref,
) => showSheet<void>(
  context,
  builder: (ctx) {
    final p = ctx.palette;
    Widget item(
      IconData icon,
      String title,
      String hint,
      FutureOr<void> Function() onTap,
    ) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: p.accent),
      title: Text(title),
      subtitle: Text(hint, style: TextStyle(fontSize: 12.5, color: p.inkFaint)),
      onTap: () {
        Navigator.pop(ctx);
        unawaited(Future.sync(onTap));
      },
    );
    return SheetFrame(
      title: S.importBooks,
      child: ListView(
        shrinkWrap: true,
        children: [
          item(
            Icons.phone_android_rounded,
            S.importFromDevice,
            S.importFromDeviceHint,
            () => ref.read(importControllerProvider.notifier).pickAndImport(),
          ),
          item(
            Icons.wifi_rounded,
            S.importWifi,
            S.importWifiHint,
            () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(builder: (_) => const WifiTransferPage()),
            ),
          ),
          // TODO(iOS)：iOS 看不到别的 App 的文件，扫描先只做安卓
          if (ImportChannel.scanSupported) ...[
            item(
              Icons.folder_open_rounded,
              S.importScanFolder,
              S.importScanFolderHint,
              () => _scanFolder(context),
            ),
            item(
              Icons.auto_awesome_rounded,
              S.importSmartScan,
              S.importSmartScanHint,
              () => _smartScan(context),
            ),
          ],
        ],
      ),
    );
  },
);

Future<void> _scanFolder(BuildContext context) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final access = await ImportChannel.storageAccess();
  if (access.granted && access.root != null) {
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => FolderBrowserPage(root: access.root!),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  // 没有权限：可以先去开，也可以直接用系统的文件夹选择器（但安卓 11 起选不了"下载"文件夹本身）
  final root = await _askStorage(context);
  if (root != null) {
    await nav.push(
      MaterialPageRoute<void>(builder: (_) => FolderBrowserPage(root: root)),
    );
  } else if (context.mounted) {
    await _pickFolderAndScan(context);
  }
}

Future<void> _smartScan(BuildContext context) async {
  final nav = Navigator.of(context, rootNavigator: true);
  var access = await ImportChannel.storageAccess();
  if (!access.granted || access.root == null) {
    if (!context.mounted) return;
    final root = await _askStorage(context);
    if (root == null) {
      if (context.mounted) await _pickFolderAndScan(context);
      return;
    }
    access = (granted: true, root: root);
  }
  final root = access.root!;
  await nav.push(
    MaterialPageRoute<void>(
      builder: (_) => ScanResultsPage(
        title: S.scanSmartTitle,
        scan: () => scanFolder(root),
      ),
    ),
  );
}

/// 讲清楚要什么权限、拿来干什么，用户同意后去系统设置里开。开了返回存储根目录；
/// 用户选了"用系统选择器"或者没开成，返回 null（没开成时提示一下）。
Future<String?> _askStorage(BuildContext context) async {
  final toast = Toaster.of(context);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.storageTitle),
      content: Text(S.storageBody, style: const TextStyle(height: 1.6)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(S.storagePickInstead),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(S.storageGo),
        ),
      ],
    ),
  );
  if (go != true) return null;
  await ImportChannel.requestStorageAccess();
  final access = await ImportChannel.storageAccess();
  if (access.granted && access.root != null) return access.root;
  unawaited(toast.show(S.storageDenied));
  return null;
}

Future<void> _pickFolderAndScan(BuildContext context) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final uri = await ImportChannel.pickFolder();
  if (uri == null) return;
  await nav.push(
    MaterialPageRoute<void>(
      builder: (_) => ScanResultsPage(
        title: S.scanTitle,
        scan: () => scanPickedFolder(uri),
      ),
    ),
  );
}

// ---------------- Wi-Fi 传书 ----------------

class WifiTransferPage extends ConsumerStatefulWidget {
  const WifiTransferPage({super.key});

  @override
  ConsumerState<WifiTransferPage> createState() => _WifiTransferPageState();
}

class _Received {
  _Received(this.name, this.received, this.total);

  final String name;
  int received;
  int total;
  bool done = false;
}

/// "电脑打不开？"：常见原因和办法，点开才显示
class _WifiHelp extends StatelessWidget {
  const _WifiHelp({required this.open, required this.onToggle});

  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: onToggle,
            style: TextButton.styleFrom(
              foregroundColor: pal.inkSoft,
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
            icon: Icon(
              open ? Icons.expand_less_rounded : Icons.help_outline_rounded,
              size: 18,
            ),
            label: Text(S.wifiHelpTitle),
          ),
          if (open)
            for (final (i, tip) in [
              ...S.wifiHelp,
              Platform.isIOS ? S.wifiHelpIos : S.wifiHelpXiaomi,
            ].indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${i + 1}. $tip',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: pal.inkSoft,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _WifiTransferPageState extends ConsumerState<WifiTransferPage> {
  WifiTransferServer? _server;
  String? _address;

  /// 其他可能打得开的地址（手机同时连着 Wi-Fi 和开着热点等）
  List<String> _others = const [];

  /// 打开过传书网页的电脑（地址）：显示"电脑已连上"
  String? _visitor;
  bool _showHelp = false;
  bool _starting = true;
  bool _noNetwork = false;
  bool _stopped = false;
  final _files = <String, _Received>{};

  String get _dir =>
      p.join(ref.read(appPathsProvider).base, 'import_tmp', 'wifi');

  @override
  void initState() {
    super.initState();
    _cleanStale();
    unawaited(_start());
  }

  /// 上次没导完就被关掉的 App 留下的临时文件（导入队列空着时才删，免得删掉正在导入的）
  void _cleanStale() {
    if (ref.read(importControllerProvider).busy) return;
    try {
      final d = Directory(_dir);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // 删不掉下次再删
    }
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _noNetwork = false;
      _stopped = false;
    });
    final all = await lanAddresses(system: await ImportChannel.wifiAddresses());
    if (!mounted) return;
    final address = all.firstOrNull;
    if (address == null) {
      setState(() {
        _starting = false;
        _noNetwork = true;
      });
      return;
    }
    final server = WifiTransferServer(
      saveDir: _dir,
      onProgress: (name, received, total) {
        if (!mounted) return;
        setState(() {
          final f = _files.putIfAbsent(
            name,
            () => _Received(name, received, total),
          );
          f
            ..received = received
            ..total = total;
        });
      },
      onReceived: (path, name) {
        unawaited(
          ref.read(importControllerProvider.notifier).importTempFiles([
            (path: path, name: name),
          ]),
        );
        if (mounted) setState(() => _files[name]?.done = true);
      },
      onVisit: (client) {
        if (mounted && _visitor == null) setState(() => _visitor = client);
      },
      onIdle: () {
        if (mounted) setState(() => _stopped = true);
        unawaited(ReaderPlatform.setKeepScreenOn(false));
      },
    );
    try {
      await server.start();
    } on SocketException {
      if (mounted) {
        setState(() {
          _starting = false;
          _noNetwork = true;
        });
      }
      return;
    }
    if (!mounted) {
      await server.stop();
      return;
    }
    _server = server;
    unawaited(ReaderPlatform.setKeepScreenOn(true));
    setState(() {
      _address = 'http://$address:${server.port}';
      _others = [for (final a in all.skip(1)) 'http://$a:${server.port}'];
      _starting = false;
    });
  }

  Future<void> _copy(String text) async {
    final toast = Toaster.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    unawaited(toast.show(S.wifiCopied));
  }

  @override
  void dispose() {
    unawaited(_server?.stop());
    unawaited(ReaderPlatform.setKeepScreenOn(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final text = Theme.of(context).textTheme;
    Widget step(int n, String s) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: pal.accentWash,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$n',
              style: TextStyle(fontSize: 12, color: pal.accent),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(s, style: const TextStyle(fontSize: 14, height: 1.45)),
          ),
        ],
      ),
    );
    final files = _files.values.toList().reversed.toList();
    return Scaffold(
      appBar: AppBar(title: Text(S.importWifi)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          step(1, S.wifiStep1),
          step(2, S.wifiStep2),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            decoration: BoxDecoration(
              color: pal.raised,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.hairline),
            ),
            child: _starting
                ? Center(
                    child: Text(
                      S.wifiStarting,
                      style: TextStyle(color: pal.inkSoft),
                    ),
                  )
                : _noNetwork || _stopped
                ? Column(
                    children: [
                      Text(
                        _noNetwork ? S.wifiNoNetwork : S.wifiStopped,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: pal.inkSoft, height: 1.5),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _start,
                        child: Text(_noNetwork ? S.wifiRetry : S.wifiRestart),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      SelectableText(
                        _address!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: AppWeights.semibold,
                          color: pal.accent,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => _copy(_address!),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(S.wifiCopy),
                      ),
                      if (_visitor != null)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: pal.accent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              S.wifiVisited,
                              style: TextStyle(fontSize: 13, color: pal.accent),
                            ),
                          ],
                        ),
                      if (_others.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          S.wifiOthers,
                          style: TextStyle(fontSize: 12.5, color: pal.inkSoft),
                        ),
                        for (final a in _others)
                          GestureDetector(
                            onTap: () => _copy(a),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                a,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: pal.ink,
                                  decoration: TextDecoration.underline,
                                  decorationColor: pal.hairline,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
          ),
          if (!_starting && !_noNetwork && !_stopped)
            _WifiHelp(
              open: _showHelp,
              onToggle: () => setState(() => _showHelp = !_showHelp),
            ),
          const SizedBox(height: 14),
          step(3, S.wifiStep3),
          Text(
            '${S.wifiFormats}\n${S.wifiKeepOpen}',
            style: TextStyle(fontSize: 12.5, color: pal.inkFaint, height: 1.6),
          ),
          const SizedBox(height: 22),
          Text(S.wifiReceived, style: text.titleSmall),
          const SizedBox(height: 8),
          if (files.isEmpty)
            Text(S.wifiNone, style: TextStyle(color: pal.inkFaint))
          else
            for (final f in files)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (f.done)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: pal.accent,
                          )
                        else
                          Text(
                            formatBytes(f.received),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: pal.inkSoft,
                            ),
                          ),
                      ],
                    ),
                    if (!f.done) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: f.total > 0 ? f.received / f.total : null,
                        minHeight: 3,
                      ),
                    ],
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

// ---------------- 选文件夹（有"所有文件访问权限"时） ----------------

/// 一层一层点进去选文件夹，然后扫描它（含子文件夹）。
class FolderBrowserPage extends StatefulWidget {
  const FolderBrowserPage({super.key, required this.root});

  final String root;

  @override
  State<FolderBrowserPage> createState() => _FolderBrowserPageState();
}

class _FolderBrowserPageState extends State<FolderBrowserPage> {
  late String _dir = widget.root;
  List<Directory> _subdirs = const [];

  @override
  void initState() {
    super.initState();
    _list();
  }

  void _list() {
    List<Directory> dirs;
    try {
      dirs =
          Directory(_dir)
              .listSync(followLinks: false)
              .whereType<Directory>()
              .where((d) => !p.basename(d.path).startsWith('.'))
              .toList()
            ..sort(
              (a, b) => p
                  .basename(a.path)
                  .toLowerCase()
                  .compareTo(p.basename(b.path).toLowerCase()),
            );
    } on FileSystemException {
      dirs = const [];
    }
    setState(() => _subdirs = dirs);
  }

  void _go(String dir) {
    _dir = dir;
    _list();
  }

  bool get _atRoot => p.equals(_dir, widget.root);

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final rel = _atRoot ? '' : p.relative(_dir, from: widget.root);
    return PopScope(
      canPop: _atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(p.dirname(_dir));
      },
      child: Scaffold(
        appBar: AppBar(title: Text(S.folderPickTitle)),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  rel.isEmpty ? S.folderRoot : '${S.folderRoot} / $rel',
                  style: TextStyle(fontSize: 13, color: pal.inkSoft),
                ),
              ),
            ),
            Expanded(
              child: _subdirs.isEmpty
                  ? Center(
                      child: Text(
                        S.folderEmpty,
                        style: TextStyle(color: pal.inkFaint),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _subdirs.length,
                      itemBuilder: (_, i) => ListTile(
                        leading: Icon(Icons.folder_rounded, color: pal.inkSoft),
                        title: Text(p.basename(_subdirs[i].path)),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: pal.inkFaint,
                        ),
                        onTap: () => _go(_subdirs[i].path),
                      ),
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final dir = _dir;
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ScanResultsPage(
                            title: rel.isEmpty ? S.scanTitle : p.basename(dir),
                            scan: () => scanFolder(dir),
                          ),
                        ),
                      );
                    },
                    child: Text(S.folderScanHere),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- 扫描结果 ----------------

/// 扫到的书：按格式分组，每组可以全选；已在书架的标出来（默认不勾），太小的 TXT 默认不勾。
class ScanResultsPage extends ConsumerStatefulWidget {
  const ScanResultsPage({
    super.key,
    required this.title,
    required this.scan,
    this.limit = 3000,
  });

  final String title;
  final Future<List<FoundBook>> Function() scan;

  /// [scanFolder] 最多列出的文件数，到了这个数就提示"只列出了前几个"
  final int limit;

  @override
  ConsumerState<ScanResultsPage> createState() => _ScanResultsPageState();
}

class _ScanResultsPageState extends ConsumerState<ScanResultsPage> {
  List<FoundBook>? _found;
  Object? _error;
  final _checked = <FoundBook>{};
  ScanSort _sort = ScanSort.name;
  bool _hideOnShelf = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      final found = await widget.scan();
      final shelf = await ref.read(bookRepositoryProvider).watchShelf().first;
      final marked = markOnShelf(found, [
        for (final s in shelf) (title: s.book.title, size: s.book.fileSize),
      ]);
      if (!mounted) return;
      setState(() {
        _found = marked;
        _checked.addAll(marked.where((f) => f.suggested));
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _import() async {
    final list = [
      for (final f in _found!)
        if (_checked.contains(f)) f,
    ];
    if (list.isEmpty) return;
    final importer = ref.read(importControllerProvider.notifier);
    Navigator.of(context).popUntil((r) => r.isFirst);
    await importer.importSources([
      for (final f in list) (name: f.name, open: f.open),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.palette;
    final found = _found;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (found != null && found.isNotEmpty)
            PopupMenuButton<ScanSort>(
              icon: const Icon(Icons.sort_rounded),
              initialValue: _sort,
              onSelected: (v) => setState(() => _sort = v),
              itemBuilder: (_) => [
                for (final (v, label) in [
                  (ScanSort.name, S.scanSortName),
                  (ScanSort.size, S.scanSortSize),
                  (ScanSort.time, S.scanSortTime),
                ])
                  PopupMenuItem(value: v, child: Text(label)),
              ],
            ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Text(
                '${S.scanFailed}：$_error',
                style: TextStyle(color: pal.inkSoft),
              ),
            )
          : found == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(height: 14),
                  Text(S.scanScanning, style: TextStyle(color: pal.inkSoft)),
                ],
              ),
            )
          : found.isEmpty
          ? Center(
              child: Text(S.scanEmpty, style: TextStyle(color: pal.inkSoft)),
            )
          : _results(found),
      bottomNavigationBar: found == null || found.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
                  onPressed: _checked.isEmpty ? null : _import,
                  child: Text(S.scanImport(_checked.length)),
                ),
              ),
            ),
    );
  }

  Widget _results(List<FoundBook> found) {
    final pal = context.palette;
    final shown = _hideOnShelf
        ? found.where((f) => !f.onShelf).toList()
        : found;
    final groups = groupFound(shown, sort: _sort);
    final hasSmallTxt = found.any(
      (f) => f.group == ScanGroup.txt && !f.onShelf && !f.suggested,
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  found.length >= widget.limit
                      ? S.scanLimited(widget.limit)
                      : S.scanScanned(found.length),
                  style: TextStyle(fontSize: 13, color: pal.inkSoft),
                ),
              ),
              if (found.any((f) => f.onShelf)) ...[
                Text(
                  S.scanHideOnShelf,
                  style: TextStyle(fontSize: 13, color: pal.inkSoft),
                ),
                Switch(
                  value: _hideOnShelf,
                  onChanged: (v) => setState(() => _hideOnShelf = v),
                ),
              ],
            ],
          ),
        ),
        if (hasSmallTxt)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
            child: Text(
              S.scanSmallTxt,
              style: TextStyle(fontSize: 12, color: pal.inkFaint),
            ),
          ),
        for (final MapEntry(key: g, value: list) in groups.entries) ...[
          _groupHeader(g, list),
          for (final f in list) _row(f),
        ],
      ],
    );
  }

  Widget _groupHeader(ScanGroup g, List<FoundBook> list) {
    final pal = context.palette;
    final n = list.where(_checked.contains).length;
    final all = n == list.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 2),
      child: Row(
        children: [
          Text(
            S.scanGroupNames[g.index],
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(width: 6),
          Text(
            '$n / ${list.length}',
            style: TextStyle(fontSize: 12.5, color: pal.inkFaint),
          ),
          const Spacer(),
          Text(
            S.scanSelectAll,
            style: TextStyle(fontSize: 13, color: pal.inkSoft),
          ),
          Checkbox(
            value: all ? true : (n == 0 ? false : null),
            tristate: true,
            onChanged: (_) => setState(() {
              if (all) {
                _checked.removeAll(list);
              } else {
                _checked.addAll(list);
              }
            }),
          ),
        ],
      ),
    );
  }

  Widget _row(FoundBook f) {
    final pal = context.palette;
    final source = switch (f.source) {
      'wechat' => S.scanSourceWechat,
      'qq' => S.scanSourceQq,
      'download' => S.scanSourceDownload,
      _ => null,
    };
    final m = f.modified;
    final date =
        '${m.year}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
    Widget tag(String t, Color c) => Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.withValues(alpha: 0.5), width: 0.8),
      ),
      child: Text(t, style: TextStyle(fontSize: 10.5, color: c)),
    );
    return InkWell(
      onTap: () => setState(() {
        if (!_checked.remove(f)) _checked.add(f);
      }),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    f.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: f.onShelf ? pal.inkSoft : pal.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (f.onShelf) tag(S.scanOnShelf, pal.accent),
                      if (source != null) tag(source, pal.inkSoft),
                      Expanded(
                        child: Text(
                          [
                            if (f.size >= 0) formatBytes(f.size),
                            date,
                            if (f.folder.isNotEmpty) f.folder,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: pal.inkFaint),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Checkbox(
              value: _checked.contains(f),
              onChanged: (_) => setState(() {
                if (!_checked.remove(f)) _checked.add(f);
              }),
            ),
          ],
        ),
      ),
    );
  }
}
