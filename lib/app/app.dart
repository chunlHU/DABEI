import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/providers.dart';
import '../features/bookshelf/import/import_controller.dart';
import '../features/bookshelf/shelf_sheets.dart';
import '../features/reader/last_reader.dart';
import '../features/settings/app_color_mode.dart';
import '../features/settings/app_font.dart';
import '../features/settings/app_language.dart';
import '../features/settings/system_weight.dart';
import '../features/sync/cloud_sync_controller.dart';
import '../features/tablet/tablet_frame.dart';
import '../features/update/update_checker.dart';
import '../features/update/update_ui.dart';
import '../platform/import_channel.dart';
import 'router.dart';
import 'steady_insets.dart';
import 'strings.dart';
import 'theme.dart';
import 'toast.dart';

class DabeiApp extends ConsumerStatefulWidget {
  const DabeiApp({super.key});

  @override
  ConsumerState<DabeiApp> createState() => _DabeiAppState();
}

class _DabeiAppState extends ConsumerState<DabeiApp>
    with WidgetsBindingObserver {
  StreamSubscription<List<String>>? _incoming;

  @override
  void initState() {
    super.initState();
    // 网盘同步：开着就在 App 打开、回到前台、退到后台时同步
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(ref.read(cloudSyncProvider.notifier).load()),
    );
    // 手机系统的字重（HyperOS"字体粗细"）：界面和正文跟着走
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(ref.read(systemWeightProvider.notifier).refresh()),
    );
    // "用其他应用打开"：启动前收到的文件 + 运行中收到的文件，导入后直接打开
    // 没有要打开的文件时：上次是在阅读页里关掉 App 的，回到那本书
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pending = await ImportChannel.takePendingUris();
      if (pending.isNotEmpty) return _import(pending);
      final last = await LastReader.toRestore(ref.read(bookRepositoryProvider));
      if (last != null && mounted) {
        unawaited(ref.read(routerProvider).push(AppRoutes.reader(last)));
      }
    });
    _incoming = ImportChannel.incomingUris.listen(_import);
    // 检查更新（只有安卓）：打开几秒后再查，不和启动抢时间；最多 12 小时一次，可以在"我的 → 版本"里关掉
    if (ref.read(updateSupportedProvider)) {
      _updateTimer = Timer(const Duration(seconds: 4), _autoCheckUpdate);
    }
  }

  Timer? _updateTimer;

  Future<void> _autoCheckUpdate() async {
    final info = await ref.read(updateControllerProvider.notifier).autoCheck();
    final ctx = rootNavigatorKey.currentContext;
    if (info == null || ctx == null || !mounted || !ctx.mounted) return;
    await showUpdateDialog(ctx, ref, info);
  }

  void _import(List<String> uris) => unawaited(
    ref
        .read(importControllerProvider.notifier)
        .importUris(uris, openWhenDone: true),
  );

  /// 导入完了：新导入的 PDF 先问是书籍还是文献，问完再打开（"用其他应用打开"的书）
  Future<void> _afterImport(ImportNotice next) async {
    final ctx = rootNavigatorKey.currentContext;
    if (next.newPdfs.isNotEmpty && ctx != null) {
      await askPdfKind(ctx, ref, next.newPdfs);
    }
    if (!mounted) return;
    final open = next.openBookId;
    if (open != null) {
      unawaited(ref.read(routerProvider).push(AppRoutes.reader(open)));
    }
    // 新导入的 EPUB 自带分类：问要不要当标签用
    final ctx2 = rootNavigatorKey.currentContext;
    if (next.suggestedTags.isNotEmpty && ctx2 != null && ctx2.mounted) {
      unawaited(offerSuggestedTags(ctx2, ref, next.suggestedTags));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(cloudSyncProvider.notifier).onLifecycle(state);
    // 回到前台时再测一次系统字重：在系统设置里改了字体粗细，回来就跟上
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(systemWeightProvider.notifier).refresh());
    }
  }

  @override
  void dispose() {
    _updateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_incoming?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(importControllerProvider.select((s) => s.notice), (prev, next) {
      if (next == null || next.serial == prev?.serial) return;
      // 导入结果（不依赖具体页面）：显示在最外层导航上
      unawaited(
        Toaster.on(rootNavigatorKey.currentState?.overlay)
            .show(next.text, duration: const Duration(seconds: 4)),
      );
      unawaited(_afterImport(next));
    });
    // 界面字体（英文界面默认 Inter）
    final font = ref.watch(uiFontFamilyProvider);
    // 系统字重、界面字重变了要重建主题（主题里的字重取自 AppWeights）
    ref
      ..watch(systemWeightProvider)
      ..watch(uiWeightProvider);
    final language = ref.watch(appLanguageProvider);
    return MaterialApp.router(
      title: S.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(fontFamily: font),
      darkTheme: AppTheme.dark(fontFamily: font),
      // 颜色模式：白天 / 夜晚 / 跟随系统
      themeMode: themeModeOf(ref.watch(appColorModeProvider)),
      // 界面语言：简体、繁体、英文；系统控件（复制、粘贴等）跟着一起换
      locale: localeOf(language),
      supportedLocales: [for (final l in AppLanguage.values) localeOf(l)],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      // 平板：左边侧栏、右边页面（手机上原样）；阅读页开着时系统栏边距定住
      builder: (context, child) =>
          SteadyInsetsScope(child: TabletFrame(child: child!)),
    );
  }
}
