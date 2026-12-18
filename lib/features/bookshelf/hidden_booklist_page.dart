import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/category_card.dart';
import '../../app/pills.dart';
import '../../app/router.dart';
import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../data/hidden_books.dart';
import '../../data/providers.dart';
import '../notes/note_export.dart';
import '../notes/note_repository.dart';
import '../notes/notes_list.dart';
import 'booklists_page.dart' show BooklistBookTile, PickBooksSheet;
import 'hidden_lock.dart';
import 'library.dart';

/// "我的 → 书单"最上面的隐藏书单卡片：不显示里面有几本书，点了进隐藏书单（不在这里展开）
class HiddenBooklistCard extends ConsumerWidget {
  const HiddenBooklistCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(hiddenLockProvider);
    final p = context.palette;
    return CategoryCard(
      title: S.hiddenList,
      icon: Icons.lock_outline_rounded,
      summary: switch (lock) {
        AsyncData(value: null) => S.hiddenSummaryNew,
        AsyncData() => S.hiddenSummaryLocked,
        _ => '',
      },
      open: false,
      onToggle: onTap,
      trailing: Icon(Icons.chevron_right_rounded, color: p.inkFaint),
      children: const [],
    );
  }
}

/// 设密码（第一次）或改密码：输两次。设好后建好隐藏书单、解开。取消时返回 false
Future<bool> setupHiddenPassword(
  BuildContext context,
  WidgetRef ref, {
  bool change = false,
}) async {
  final canReset = await ref.read(deviceAuthProvider).supported();
  if (!context.mounted) return false;
  final pw = await showDialog<String>(
    context: context,
    builder: (_) => _SetPasswordDialog(change: change, canReset: canReset),
  );
  if (pw == null) return false;
  await ref.read(hiddenLockProvider.notifier).setPassword(pw);
  await ref.read(libraryRepositoryProvider).ensureHiddenBooklist();
  ref.read(hiddenUnlockedProvider.notifier).unlock();
  return true;
}

/// 把书放进隐藏书单（书架上多选 → 加入书单 → 隐藏书单）。还没设密码时先设；
/// 放进去不用先解开（只是放进去，看不到里面原来有什么）
Future<bool> addToHiddenBooklist(
  BuildContext context,
  WidgetRef ref,
  List<String> fingerprints,
) async {
  final lock = await ref.read(hiddenLockProvider.future);
  if (!context.mounted) return false;
  if (lock == null) {
    if (!await setupHiddenPassword(context, ref)) return false;
    // 设密码时顺手解开了，但人还在书架上：锁回去
    ref.read(hiddenUnlockedProvider.notifier).lock();
  }
  final repo = ref.read(libraryRepositoryProvider);
  await repo.ensureHiddenBooklist();
  await repo.addToBooklist(hiddenBooklistId, fingerprints);
  return true;
}

class _SetPasswordDialog extends StatefulWidget {
  const _SetPasswordDialog({required this.change, required this.canReset});

  final bool change;

  /// 手机能验证身份（忘了密码可以重设）
  final bool canReset;

  @override
  State<_SetPasswordDialog> createState() => _SetPasswordDialogState();
}

class _SetPasswordDialogState extends State<_SetPasswordDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _submit() {
    // 密码不限长度和字符，原样比较（不去掉首尾空格：那也是密码的一部分）
    if (_a.text.isEmpty) return;
    if (_a.text != _b.text) {
      setState(() => _error = S.hiddenPasswordMismatch);
      return;
    }
    Navigator.pop(context, _a.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      title: Text(widget.change ? S.hiddenNewTitle : S.hiddenSetTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.canReset ? S.hiddenSetHint : S.hiddenSetHintNoAuth,
              style: TextStyle(fontSize: 12.5, height: 1.6, color: p.inkSoft),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _a,
              autofocus: true,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(hintText: S.hiddenPassword),
              onChanged: (_) => setState(() => _error = null),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _b,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: S.hiddenPasswordAgain,
                errorText: _error,
              ),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(S.cancel),
        ),
        FilledButton(
          onPressed: _a.text.isEmpty ? null : _submit,
          child: Text(S.confirm),
        ),
      ],
    );
  }
}

/// 隐藏书单：锁着时输密码（或面容 / 指纹），解开后分"书 / 笔记"两栏。
/// 离开这一页、App 退到后台时锁上；从这里打开书读的时候这一页还在底下，回来不用再输。
class HiddenBooklistPage extends ConsumerStatefulWidget {
  const HiddenBooklistPage({super.key});

  @override
  ConsumerState<HiddenBooklistPage> createState() => _HiddenBooklistPageState();
}

class _HiddenBooklistPageState extends ConsumerState<HiddenBooklistPage> {
  late final HiddenUnlocked _unlocked;
  late final DeviceAuth _auth;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _unlocked = ref.read(hiddenUnlockedProvider.notifier);
    _auth = ref.read(deviceAuthProvider);
    _life = AppLifecycleListener(
      onStateChange: (s) {
        // 系统验证界面（安卓输锁屏密码是另一个页面）也会让 App 进后台，那时不锁
        if ((s == AppLifecycleState.paused || s == AppLifecycleState.hidden) &&
            !_auth.busy) {
          _unlocked.lock();
        }
      },
    );
  }

  @override
  void dispose() {
    _life.dispose();
    // 不能在 dispose 当中改别的 provider
    unawaited(Future.microtask(_unlocked.lock));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(hiddenLockProvider);
    final open = ref.watch(hiddenUnlockedProvider);
    if (lock is! AsyncData<HiddenLock?>) {
      return Scaffold(appBar: AppBar(title: Text(S.hiddenList)));
    }
    final l = lock.value;
    if (l == null || !open) {
      return Scaffold(
        appBar: AppBar(title: Text(S.hiddenList)),
        body: _LockView(lock: l),
      );
    }
    return _HiddenContent(lock: l);
  }
}

/// 锁着的样子：输密码、忘记密码、面容 / 指纹。还没设过密码（别的手机同步来的隐藏书单）时先设
class _LockView extends ConsumerStatefulWidget {
  const _LockView({required this.lock});

  final HiddenLock? lock;

  @override
  ConsumerState<_LockView> createState() => _LockViewState();
}

class _LockViewState extends ConsumerState<_LockView> {
  final _c = TextEditingController();
  String? _error;
  var _checking = false;

  @override
  void initState() {
    super.initState();
    // 打开了面容 / 指纹：进来直接弹出系统验证，取消了再输密码
    if (widget.lock?.biometric ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_biometric());
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_c.text.isEmpty || _checking) return;
    setState(() => _checking = true);
    final ok = await ref.read(hiddenLockProvider.notifier).verify(_c.text);
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      ref.read(hiddenUnlockedProvider.notifier).unlock();
    } else {
      setState(() => _error = S.hiddenWrong);
    }
  }

  Future<void> _biometric() async {
    final ok = await ref
        .read(deviceAuthProvider)
        .authenticate(S.hiddenBioReason, biometricOnly: true);
    if (ok && mounted) ref.read(hiddenUnlockedProvider.notifier).unlock();
  }

  /// 忘记密码：手机验证身份（面容、指纹或锁屏密码）后设新密码
  Future<void> _forgot() async {
    final auth = ref.read(deviceAuthProvider);
    final toast = Toaster.of(context);
    if (!await auth.supported()) {
      unawaited(toast.show(S.hiddenNoDeviceAuth));
      return;
    }
    if (!await auth.authenticate(S.hiddenForgotReason) || !mounted) return;
    await setupHiddenPassword(context, ref, change: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lock = widget.lock;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.lock_outline_rounded, size: 40, color: p.inkFaint),
              const SizedBox(height: 16),
              if (lock == null) ...[
                Text(
                  S.hiddenSummaryNew,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: p.inkSoft),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => unawaited(setupHiddenPassword(context, ref)),
                  child: Text(S.hiddenSetTitle),
                ),
              ] else ...[
                Text(
                  S.hiddenLockedHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: p.inkSoft),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _c,
                  autofocus: !lock.biometric,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    hintText: S.hiddenPassword,
                    errorText: _error,
                    border: const OutlineInputBorder(),
                    suffixIcon: lock.biometric
                        ? IconButton(
                            tooltip: S.hiddenUseBio,
                            icon: const Icon(Icons.fingerprint_rounded),
                            onPressed: () => unawaited(_biometric()),
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => unawaited(_submit()),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _c.text.isEmpty || _checking
                      ? null
                      : () => unawaited(_submit()),
                  child: Text(S.hiddenUnlock),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => unawaited(_forgot()),
                  child: Text(S.hiddenForgot),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 解开以后：书、笔记两栏；右上角加书，菜单里改密码、面容 / 指纹解锁、导出笔记
class _HiddenContent extends ConsumerWidget {
  const _HiddenContent({required this.lock});

  final HiddenLock lock;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    // 书架上看得到的书都可以放进来（隐藏书单里已有的本来就不在书架上）
    final shelf = await ref.read(shelfProvider.future);
    if (!context.mounted) return;
    final picked = await showSheet<Set<String>>(
      context,
      useSafeArea: true,
      builder: (ctx) => PickBooksSheet(items: shelf),
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    await addToHiddenBooklist(context, ref, [
      for (final i in shelf)
        if (picked.contains(i.book.id)) i.book.fingerprint,
    ]);
  }

  Future<void> _toggleBio(BuildContext context, WidgetRef ref) async {
    final toast = Toaster.of(context);
    if (lock.biometric) {
      await ref.read(hiddenLockProvider.notifier).setBiometric(false);
      return;
    }
    final auth = ref.read(deviceAuthProvider);
    if (!await auth.hasBiometrics()) {
      unawaited(toast.show(S.hiddenBioNone));
      return;
    }
    // 先验证一次，确认面容 / 指纹能用再打开
    if (await auth.authenticate(S.hiddenBioReason, biometricOnly: true)) {
      await ref.read(hiddenLockProvider.notifier).setBiometric(true);
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final notes = await ref
        .read(noteRepositoryProvider)
        .watchSearch('', scope: HiddenScope.hidden)
        .first;
    if (!context.mounted) return;
    if (notes.isEmpty) {
      unawaited(showToast(context, S.hiddenNotesEmpty));
      return;
    }
    await exportNotes(context, ref, notes);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(hiddenShelfProvider).value;
    final p = context.palette;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(S.hiddenList),
          actions: [
            IconButton(
              tooltip: S.booklistAddBooks,
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () => unawaited(_add(context, ref)),
            ),
            PopupMenuButton<int>(
              onSelected: (v) => unawaited(switch (v) {
                0 => () async {
                  if (await setupHiddenPassword(context, ref, change: true) &&
                      context.mounted) {
                    unawaited(showToast(context, S.hiddenPasswordChanged));
                  }
                }(),
                1 => _toggleBio(context, ref),
                _ => _export(context, ref),
              }),
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(S.hiddenChangePassword)),
                CheckedPopupMenuItem(
                  value: 1,
                  checked: lock.biometric,
                  child: Text(S.hiddenUseBio),
                ),
                PopupMenuItem(value: 2, child: Text(S.hiddenExportNotes)),
              ],
            ),
            const SizedBox(width: 4),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: S.hiddenTabBooks),
              Tab(text: S.hiddenTabNotes),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            if (books == null)
              const SizedBox.shrink()
            else if (books.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    S.hiddenEmpty,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.7,
                      color: p.inkSoft,
                    ),
                  ),
                ),
              )
            else
              ListView(
                padding: tabletListPadding(
                  context,
                  const EdgeInsets.fromLTRB(0, 4, 0, 32),
                ),
                children: [
                  for (final (i, b) in books.indexed) ...[
                    if (i > 0) const Divider(height: hairlineWidth, indent: 82),
                    BooklistBookTile(
                      item: b,
                      removeTooltip: S.hiddenRemove,
                      onRemove: () => unawaited(
                        ref.read(libraryRepositoryProvider).removeFromBooklist(
                          hiddenBooklistId,
                          [b.book.fingerprint],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            NotesList(
              scope: HiddenScope.hidden,
              emptyText: S.hiddenNotesEmpty,
              onOpen: (item) =>
                  unawaited(context.push(AppRoutes.note(item.note.id))),
            ),
          ],
        ),
      ),
    );
  }
}
