import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/feature_flags.dart';
import '../../app/strings.dart';
import '../../app/toast.dart';
import 'account_controller.dart';
import 'sync_api.dart';

/// "刚刚 / 3 分钟前 / 今天 14:32 / 11月3日 08:05"
String formatSyncTime(int ms, DateTime now) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final d = now.difference(t);
  if (d.inSeconds < 60) return S.justNow;
  if (d.inMinutes < 60) return S.minutesAgo(d.inMinutes);
  final hm =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return S.todayAt(hm);
  }
  return S.dateAt(t.month, t.day, hm);
}

/// 我的账号：没登录时是登录页，登录后是同步开关、立即同步、退出、注销。
class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  late final AccountController _c = ref.read(accountProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_c.load());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(S.account)),
    body: ListenableBuilder(
      listenable: _c,
      builder: (context, _) => !_c.loaded
          ? const SizedBox.shrink()
          : _c.loggedIn
          ? _AccountView(c: _c)
          : _LoginView(c: _c),
    ),
  );
}

void _toast(BuildContext context, String text) =>
    unawaited(showToast(context, text));

// ---------------- 登录 ----------------

class _LoginView extends StatefulWidget {
  const _LoginView({required this.c});

  final AccountController c;

  @override
  State<_LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<_LoginView> {
  late final _server = TextEditingController(text: widget.c.server);
  final _phone = TextEditingController();
  final _code = TextEditingController();
  Timer? _tick;
  int _wait = 0;
  bool _sending = false;
  bool _loggingIn = false;
  String? _serverStatus;
  bool _serverOk = false;
  bool _devCode = false;

  @override
  void dispose() {
    _tick?.cancel();
    _server.dispose();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _phoneDigits => _phone.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _applyServer() => widget.c.setServer(_server.text);

  Future<void> _testServer() async {
    await _applyServer();
    setState(() => _serverStatus = null);
    try {
      final dev = await widget.c.testServer();
      if (!mounted) return;
      setState(() {
        _serverOk = true;
        _devCode = dev;
        _serverStatus = dev ? S.accountServerOkDev : S.accountServerOk;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverOk = false;
        _serverStatus = e.message;
      });
    }
  }

  Future<void> _sendCode() async {
    // 单机版：只保留界面，不联网
    if (!FeatureFlags.sync) return _toast(context, S.accountComingSoon);
    if (_phoneDigits.length != 11) {
      _toast(context, S.accountBadPhone);
      return;
    }
    await _applyServer();
    setState(() => _sending = true);
    try {
      final wait = await widget.c.sendCode(_phoneDigits);
      if (!mounted) return;
      _startCountdown(wait);
      _toast(context, S.accountCodeSent);
    } on ApiException catch (e) {
      if (!mounted) return;
      final retry = e.code == 'too_soon' ? _secondsIn(e.message) : null;
      if (retry != null) _startCountdown(retry);
      _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  static int? _secondsIn(String s) =>
      int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '');

  void _startCountdown(int seconds) {
    _tick?.cancel();
    setState(() => _wait = seconds);
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _login() async {
    if (!FeatureFlags.sync) return _toast(context, S.accountComingSoon);
    final code = _code.text.trim();
    if (_phoneDigits.length != 11) return _toast(context, S.accountBadPhone);
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      return _toast(context, S.accountBadCode);
    }
    await _applyServer();
    setState(() => _loggingIn = true);
    try {
      final isNew = await widget.c.login(_phoneDigits, code);
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      _toast(context, S.accountWelcome(isNew));
    } on ApiException catch (e) {
      if (mounted) _toast(context, e.message);
    } finally {
      if (mounted) setState(() => _loggingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = widget.c;
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Text(S.accountLoginTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          FeatureFlags.sync ? S.accountLoginIntro : S.accountLoginIntroOffline,
          style: hint,
        ),
        if (c.lastError != null) ...[
          const SizedBox(height: 12),
          Text(c.lastError!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        if (FeatureFlags.sync && c.showServerField) ...[
          const SizedBox(height: 20),
          TextField(
            key: const Key('server'),
            controller: _server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: S.accountServer,
              hintText: S.accountServerHint,
              helperText: S.accountServerHelp,
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => unawaited(_testServer()),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () => unawaited(_testServer()),
                child: Text(S.accountTestServer),
              ),
              if (_serverStatus != null)
                Expanded(
                  child: Text(
                    _serverStatus!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _serverOk
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          key: const Key('phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(11),
          ],
          decoration: InputDecoration(
            labelText: S.accountPhone,
            prefixText: '+86 ',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('code'),
                controller: _code,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  labelText: S.accountCode,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => unawaited(_login()),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 56,
              child: OutlinedButton(
                onPressed: _sending || _wait > 0
                    ? null
                    : () => unawaited(_sendCode()),
                child: Text(
                  _wait > 0 ? S.accountResendIn(_wait) : S.accountSendCode,
                ),
              ),
            ),
          ],
        ),
        if (_devCode) ...[
          const SizedBox(height: 8),
          Text(S.accountDevCodeHint, style: hint),
        ],
        const SizedBox(height: 24),
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: _loggingIn ? null : () => unawaited(_login()),
            child: Text(_loggingIn ? S.accountLoggingIn : S.accountLogin),
          ),
        ),
        const SizedBox(height: 12),
        Text(S.accountNewUserHint, style: hint, textAlign: TextAlign.center),
      ],
    );
  }
}

// ---------------- 已登录 ----------------

class _AccountView extends StatelessWidget {
  const _AccountView({required this.c});

  final AccountController c;

  Future<void> _syncNow(BuildContext context) async {
    final r = await c.sync();
    if (!context.mounted) return;
    _toast(context, r != null ? S.accountSyncDone : (c.lastError ?? ''));
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.accountLogout),
        content: Text(S.accountLogoutConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.accountLogout),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await c.logout();
    if (context.mounted) _toast(context, S.accountLoggedOut);
  }

  Future<void> _delete(BuildContext context) async {
    final theme = Theme.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.accountDeleteTitle),
        content: Text(S.accountDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.accountDeleteAction),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await c.deleteAccount();
      if (context.mounted) _toast(context, S.accountDeleted);
    } on ApiException catch (e) {
      if (context.mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final String status;
    Color? statusColor;
    if (c.syncing) {
      status = S.accountSyncing;
    } else if (!c.syncOn) {
      status = S.accountSyncOff;
    } else if (c.lastError != null) {
      status = c.lastError!;
      statusColor = theme.colorScheme.error;
    } else if (c.lastSyncAt != null) {
      status = S.accountLastSync(formatSyncTime(c.lastSyncAt!, DateTime.now()));
    } else {
      status = S.accountNeverSynced;
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
          title: Text(c.phone ?? ''),
          subtitle: c.showServerField ? Text(c.server) : null,
        ),
        const Divider(),
        SwitchListTile(
          title: Text(S.accountSync),
          subtitle: Text(S.accountSyncDesc),
          value: c.syncOn,
          onChanged: (v) => unawaited(c.setSyncOn(v)),
        ),
        ListTile(
          leading: c.syncing
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: Padding(
                    padding: EdgeInsets.all(2),
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                )
              : const Icon(Icons.sync_rounded),
          title: Text(S.accountSyncNow),
          subtitle: Text(
            status,
            style: statusColor == null ? null : TextStyle(color: statusColor),
          ),
          enabled: c.syncOn && !c.syncing,
          onTap: () => unawaited(_syncNow(context)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Text(S.accountPrivacy, style: hint),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.logout_rounded),
          title: Text(S.accountLogout),
          onTap: () => unawaited(_logout(context)),
        ),
        ListTile(
          leading: Icon(
            Icons.delete_forever_outlined,
            color: theme.colorScheme.error,
          ),
          title: Text(
            S.accountDelete,
            style: TextStyle(color: theme.colorScheme.error),
          ),
          onTap: () => unawaited(_delete(context)),
        ),
      ],
    );
  }
}
