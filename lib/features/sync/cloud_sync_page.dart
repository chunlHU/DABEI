import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import 'cloud_config.dart';
import 'cloud_sync.dart';
import 'cloud_sync_controller.dart';
import 's3_backend.dart';
import 'sync_backend.dart';

/// 失败原因的说明
String syncProblemText(SyncProblem p, [String? detail]) {
  final text = switch (p) {
    SyncProblem.network => S.cloudErrNetwork,
    SyncProblem.auth => S.cloudErrAuth,
    SyncProblem.forbidden => S.cloudErrForbidden,
    SyncProblem.notFound => S.cloudErrNotFound,
    SyncProblem.quota => S.cloudErrQuota,
    SyncProblem.busy => S.cloudErrBusy,
    SyncProblem.certificate => S.cloudErrCertificate,
    SyncProblem.clock => S.cloudErrClock,
    SyncProblem.region => S.cloudErrRegion,
    SyncProblem.server => S.cloudErrServer,
    SyncProblem.tooNew => S.cloudErrTooNew,
    SyncProblem.badConfig => S.cloudErrBadConfig,
  };
  // 状态码、错误码对照服务商文档用；连不上、证书这类的系统原文太长，不显示
  final showDetail =
      detail != null &&
      detail.isNotEmpty &&
      detail.length <= 40 &&
      p != SyncProblem.network &&
      p != SyncProblem.certificate;
  return showDetail ? S.cloudErrWithDetail(text, detail) : text;
}

/// "刚刚""5 分钟前""今天 14:05""3月2日 09:10"
String syncWhen(int ms, {DateTime? now}) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final n = now ?? DateTime.now();
  final d = n.difference(t);
  if (d.inMinutes < 1) return S.justNow;
  if (d.inMinutes < 60) return S.minutesAgo(d.inMinutes);
  String two(int v) => v.toString().padLeft(2, '0');
  final hm = '${two(t.hour)}:${two(t.minute)}';
  if (t.year == n.year && t.month == n.month && t.day == n.day) {
    return S.todayAt(hm);
  }
  return S.dateAt(t.month, t.day, hm);
}

/// "我的"里这一行右边显示的状态
String cloudStatusShort(CloudSyncState s) {
  if (!s.on) return S.cloudOff;
  if (s.running) return S.cloudSyncing;
  if (s.problem != null) return S.cloudErrorShort;
  return S.cloudOn;
}

/// 我的 → 多端同步：连接自己的 WebDAV 或 S3 兼容存储；连上后看同步状态、手动同步、传书籍文件。
class CloudSyncPage extends ConsumerStatefulWidget {
  const CloudSyncPage({super.key});

  @override
  ConsumerState<CloudSyncPage> createState() => _CloudSyncPageState();
}

class _CloudSyncPageState extends ConsumerState<CloudSyncPage> {
  bool _editing = false;
  Future<List<CloudDevice>>? _devices;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(cloudSyncProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(cloudSyncProvider);
    // 同步完一次：设备列表重新读（第一次同步后才有这台手机）
    ref.listen(cloudSyncProvider.select((s) => s.running), (was, now) {
      if (was == true && !now) setState(() => _devices = null);
    });
    final config = s.config;
    return Scaffold(
      appBar: AppBar(title: Text(S.cloudTitle)),
      body: !s.loaded
          ? const SizedBox.shrink()
          : config == null || _editing
          ? CloudSyncForm(
              initial: config,
              onCancel: config == null
                  ? null
                  : () => setState(() => _editing = false),
              onDone: () => setState(() {
                _editing = false;
                _devices = null;
              }),
            )
          : _status(context, s, config),
    );
  }

  Widget _status(BuildContext context, CloudSyncState s, CloudConfig c) {
    final p = context.palette;
    final ctrl = ref.read(cloudSyncProvider.notifier);
    final error = Theme.of(context).colorScheme.error;
    final files = s.files;
    final line = s.running
        ? files == null
              ? S.cloudSyncing
              : files.upload
              ? S.cloudFileUp(files.done, files.total, files.title)
              : S.cloudFileDown(files.done, files.total, files.title)
        : s.lastAt == null
        ? S.cloudNeverSynced
        : S.cloudLastSync(syncWhen(s.lastAt!));
    final devices = _devices ??= ctrl.devices().catchError(
      (_) => <CloudDevice>[],
    );
    return ListView(
      padding: tabletListPadding(
        context,
        const EdgeInsets.fromLTRB(20, 12, 20, 32),
      ),
      children: [
        _Card(
          children: [
            Row(
              children: [
                Icon(
                  c.kind == CloudKind.webdav
                      ? Icons.cloud_outlined
                      : Icons.inventory_2_outlined,
                  size: 20,
                  color: p.accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.label,
                        style: TextStyle(fontSize: 15, color: p.ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        line,
                        style: TextStyle(fontSize: 12.5, color: p.inkSoft),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: s.running
                      ? null
                      : () {
                          setState(() => _devices = null);
                          unawaited(ctrl.sync());
                        },
                  child: s.running
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(S.cloudSyncNow),
                ),
              ],
            ),
            if (s.problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  syncProblemText(problem, s.detail),
                  style: TextStyle(fontSize: 12.5, color: error),
                ),
              ),
            if (s.clockOff)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  S.cloudClockOff(s.clockSkew!.inMinutes.abs()),
                  style: TextStyle(fontSize: 12.5, color: error),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _Card(
          padding: EdgeInsets.zero,
          children: [
            SwitchListTile(
              title: Text(S.cloudSyncFiles),
              subtitle: Text(
                s.waitingWifi && c.syncFiles
                    ? S.cloudWaitingWifi
                    : S.cloudSyncFilesHint,
                style: TextStyle(fontSize: 12, color: p.inkFaint),
              ),
              value: c.syncFiles,
              onChanged: (v) => unawaited(ctrl.setSyncFiles(v)),
            ),
          ],
        ),
        _Hint(S.cloudWhat),
        const SizedBox(height: 14),
        _SectionTitle(S.cloudDevices),
        _Card(
          children: [
            FutureBuilder<List<CloudDevice>>(
              future: devices,
              builder: (context, snap) {
                final list = snap.data;
                if (list == null) {
                  return const Padding(
                    padding: EdgeInsets.all(6),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                if (list.isEmpty) {
                  return Text(
                    S.cloudDevicesNone,
                    style: TextStyle(fontSize: 13, color: p.inkFaint),
                  );
                }
                return Column(
                  children: [
                    for (final d in list)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Icon(
                              Icons.smartphone_rounded,
                              size: 18,
                              color: d.me ? p.accent : p.inkFaint,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                d.me
                                    ? S.cloudThisDevice
                                    : S.cloudOtherDevice(_platform(d.platform)),
                                style: TextStyle(fontSize: 14, color: p.ink),
                              ),
                            ),
                            if (d.updatedAt > 0)
                              Text(
                                syncWhen(d.updatedAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.inkFaint,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
        _Hint(S.cloudFolderNote),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() => _editing = true),
                child: Text(S.cloudEdit),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: error),
                onPressed: _stop,
                child: Text(S.cloudStop),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _platform(String p) => switch (p) {
    'android' => 'Android',
    'ios' => 'iOS',
    'macos' => 'macOS',
    'windows' => 'Windows',
    'linux' => 'Linux',
    _ => p,
  };

  Future<void> _stop() async {
    final toast = Toaster.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.cloudStopTitle),
        content: Text(S.cloudStopBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.cloudStop),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(cloudSyncProvider.notifier).disconnect();
    unawaited(toast.show(S.cloudStopped));
  }
}

/// 填写同步到哪里（第一次开启、修改设置共用）
class CloudSyncForm extends ConsumerStatefulWidget {
  const CloudSyncForm({
    super.key,
    this.initial,
    this.onCancel,
    required this.onDone,
  });

  final CloudConfig? initial;
  final VoidCallback? onCancel;
  final VoidCallback onDone;

  @override
  ConsumerState<CloudSyncForm> createState() => _CloudSyncFormState();
}

class _CloudSyncFormState extends ConsumerState<CloudSyncForm> {
  late CloudKind _kind = widget.initial?.kind ?? CloudKind.webdav;
  late final _url = TextEditingController(text: widget.initial?.url);
  late final _user = TextEditingController(text: widget.initial?.user);
  late final _secret = TextEditingController(text: widget.initial?.secret);
  late final _bucket = TextEditingController(text: widget.initial?.bucket);
  late final _region = TextEditingController(text: widget.initial?.region);
  late bool? _pathStyle = widget.initial?.pathStyle;
  late bool _trust = widget.initial?.trustCertificate ?? false;
  bool _showSecret = false;
  bool _busy = false;
  String? _error;
  bool _helpOpen = false;

  @override
  void dispose() {
    for (final c in [_url, _user, _secret, _bucket, _region]) {
      c.dispose();
    }
    super.dispose();
  }

  CloudConfig get _config => CloudConfig(
    kind: _kind,
    url: _url.text.trim(),
    user: _user.text.trim(),
    secret: _secret.text,
    bucket: _kind == CloudKind.s3 ? _bucket.text.trim() : '',
    region: _kind == CloudKind.s3 ? _region.text.trim() : '',
    pathStyle: _kind == CloudKind.s3 ? _pathStyle : null,
    trustCertificate: _trust,
    syncFiles: widget.initial?.syncFiles ?? false,
  );

  Future<void> _connect() async {
    final c = _config;
    if (!c.valid) {
      setState(() => _error = syncProblemText(SyncProblem.badConfig));
      return;
    }
    final toast = Toaster.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(cloudSyncProvider.notifier).connect(c);
      if (!mounted) return;
      unawaited(toast.show(S.cloudConnected));
      widget.onDone();
    } on SyncFailure catch (e) {
      if (mounted) {
        setState(() => _error = syncProblemText(e.problem, e.detail));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s3 = _kind == CloudKind.s3;
    final uri = Uri.tryParse(_url.text.trim());
    final autoPathStyle = uri != null && uri.host.isNotEmpty
        ? S3Backend.defaultPathStyle(uri)
        : true;
    final plainHttp = uri?.scheme == 'http';
    InputDecoration deco(String label, [String? hint]) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
      isDense: true,
    );
    Widget gap() => const SizedBox(height: 12);
    return ListView(
      padding: tabletListPadding(
        context,
        const EdgeInsets.fromLTRB(20, 12, 20, 32),
      ),
      children: [
        Text(S.cloudIntro, style: TextStyle(fontSize: 13.5, color: p.inkSoft)),
        const SizedBox(height: 16),
        SegmentedButton<CloudKind>(
          segments: [
            ButtonSegment(
              value: CloudKind.webdav,
              label: Text(S.cloudKindWebdav),
            ),
            ButtonSegment(value: CloudKind.s3, label: Text(S.cloudKindS3)),
          ],
          selected: {_kind},
          showSelectedIcon: false,
          onSelectionChanged: _busy
              ? null
              : (v) => setState(() {
                  _kind = v.first;
                  _error = null;
                }),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
          child: Text(
            s3 ? S.cloudS3Hint : S.cloudWebdavHint,
            style: TextStyle(fontSize: 12, color: p.inkFaint),
          ),
        ),
        TextField(
          controller: _url,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: deco(
            s3 ? S.cloudEndpoint : S.cloudUrl,
            s3 ? S.cloudEndpointHint : S.cloudUrlHint,
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (s3) ...[
          gap(),
          TextField(
            controller: _bucket,
            autocorrect: false,
            decoration: deco(S.cloudBucket),
          ),
          gap(),
          TextField(
            controller: _region,
            autocorrect: false,
            decoration: deco(S.cloudRegion, S.cloudRegionHint),
          ),
        ],
        gap(),
        TextField(
          controller: _user,
          autocorrect: false,
          decoration: deco(s3 ? S.cloudAccessKey : S.cloudUser),
        ),
        gap(),
        TextField(
          controller: _secret,
          autocorrect: false,
          obscureText: !_showSecret,
          decoration: deco(s3 ? S.cloudSecretKey : S.cloudPassword).copyWith(
            helperText: s3 ? null : S.cloudPasswordHint,
            suffixIcon: IconButton(
              icon: Icon(
                _showSecret
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
              ),
              onPressed: () => setState(() => _showSecret = !_showSecret),
            ),
          ),
        ),
        if (plainHttp)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              S.cloudPlainHttp,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 6),
        if (s3)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(S.cloudPathStyle, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              S.cloudPathStyleHint,
              style: TextStyle(fontSize: 12, color: p.inkFaint),
            ),
            value: _pathStyle ?? autoPathStyle,
            onChanged: (v) => setState(() => _pathStyle = v),
          ),
        if (uri?.scheme == 'https')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(S.cloudTrustCert, style: const TextStyle(fontSize: 14)),
            subtitle: Text(
              S.cloudTrustCertHint,
              style: TextStyle(fontSize: 12, color: p.inkFaint),
            ),
            value: _trust,
            onChanged: (v) => setState(() => _trust = v),
          ),
        if (_error case final e?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              e,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (widget.onCancel case final cancel?) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : cancel,
                  child: Text(S.cancel),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _busy ? null : _connect,
                child: Text(
                  _busy
                      ? S.cloudConnecting
                      : widget.initial == null
                      ? S.cloudConnect
                      : S.cloudSave,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        InkWell(
          onTap: () => setState(() => _helpOpen = !_helpOpen),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(Icons.help_outline_rounded, size: 18, color: p.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s3 ? S.cloudHelpS3Title : S.cloudHelpWebdavTitle,
                    style: TextStyle(fontSize: 14, color: p.ink),
                  ),
                ),
                Icon(
                  _helpOpen ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: p.inkFaint,
                ),
              ],
            ),
          ),
        ),
        if (_helpOpen)
          for (final (i, step)
              in (s3 ? S.cloudHelpS3 : S.cloudHelpWebdav).indexed)
            Padding(
              padding: const EdgeInsets.only(left: 26, top: 6),
              child: Text(
                '${i + 1}. $step',
                style: TextStyle(fontSize: 12.5, color: p.inkSoft),
              ),
            ),
        _Hint(S.cloudWhat),
        _Hint(S.cloudFolderNote),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 14, 14),
  });

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.hairline, width: hairlineWidth * 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, color: context.palette.inkFaint),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: context.palette.inkSoft),
    ),
  );
}
