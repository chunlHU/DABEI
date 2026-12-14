import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/first_frame_gate.dart';
import '../../app/strings.dart';
import '../../data/providers.dart';

/// 界面语言：跟随系统、简体中文、繁体中文、英文。只换界面上的字，书的正文不翻译。
/// 跟随系统（新装默认，也是没选过时的样子）：按手机的语言（繁体地区用繁体，非中文用英文），
/// 手机换了语言、回到 App 时跟着换。存在本机设置里（跟随系统存成 [followSystem]）。
///
/// 状态是实际用的语言；用户选的是哪一项（包括"跟随系统"）见 [appLanguageChoiceProvider]。
class AppLanguageController extends Notifier<AppLanguage> {
  static const key = 'app.language';

  /// 设置里存的"跟随系统"
  static const followSystem = 'system';

  /// 每种语言在选项里的名字（用它自己的文字写）
  static const names = {
    AppLanguage.zhHans: '简体中文',
    AppLanguage.zhHant: '繁體中文',
    AppLanguage.en: 'English',
  };

  /// 只给测试用：不看手机语言，固定用这个（测试环境的系统语言是英文）
  static AppLanguage? debugDefault;

  /// 现在是不是跟着系统（读出设置之前按跟随系统算）
  bool _follows = true;

  late final _observer = _LocaleObserver(() {
    if (_follows) _apply(_system());
  });

  AppLanguage _system() =>
      debugDefault ?? systemDefault(PlatformDispatcher.instance.locale);

  @override
  AppLanguage build() {
    S.language = _system();
    WidgetsBinding.instance.addObserver(_observer);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(_observer));
    unawaited(_load());
    return S.language;
  }

  /// 手机语言对应的默认界面语言
  static AppLanguage systemDefault(Locale l) {
    if (l.languageCode != 'zh') return AppLanguage.en;
    final hant =
        l.scriptCode == 'Hant' ||
        const {'TW', 'HK', 'MO'}.contains(l.countryCode);
    return hant ? AppLanguage.zhHant : AppLanguage.zhHans;
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(bookRepositoryProvider).getSetting(key);
      final saved = AppLanguage.values.where((l) => l.name == raw).firstOrNull;
      if (saved != null) {
        _follows = false;
        _choice(saved);
        if (saved != state) _apply(saved);
      }
    } finally {
      FirstFrameGate.done();
    }
  }

  /// 选一种语言；null 是跟随系统
  Future<void> set(AppLanguage? l) async {
    _follows = l == null;
    _choice(l);
    final use = l ?? _system();
    if (use != state) _apply(use);
    await ref
        .read(bookRepositoryProvider)
        .setSetting(key, l?.name ?? followSystem);
  }

  void _choice(AppLanguage? l) =>
      ref.read(appLanguageChoiceProvider.notifier)._set(l);

  void _apply(AppLanguage l) {
    if (l == state) return;
    S.language = l;
    state = l;
    // 界面上已经画好的字（包括 const 的组件）全部重画一遍
    WidgetsBinding.instance.addPostFrameCallback((_) => rebuildAll());
  }

  /// 界面上已经画好的元素全部重画（换语言、系统字重变了时）
  static void rebuildAll() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }
}

final appLanguageProvider =
    NotifierProvider<AppLanguageController, AppLanguage>(
      AppLanguageController.new,
    );

/// 设置里选的是哪一项：null 是跟随系统。由 [AppLanguageController] 读出、改动时更新。
final appLanguageChoiceProvider =
    NotifierProvider<AppLanguageChoice, AppLanguage?>(AppLanguageChoice.new);

class AppLanguageChoice extends Notifier<AppLanguage?> {
  @override
  AppLanguage? build() {
    // 先让语言设置读出来（它读完会把选的那一项告诉这里）
    ref.read(appLanguageProvider);
    return null;
  }

  void _set(AppLanguage? l) => state = l;
}

/// 手机换了语言（App 在后台时换的，回来时也会收到）
class _LocaleObserver with WidgetsBindingObserver {
  _LocaleObserver(this.onChange);

  final VoidCallback onChange;

  @override
  void didChangeLocales(List<Locale>? locales) => onChange();
}

/// 界面语言对应的系统控件语言（复制、粘贴菜单等）
Locale localeOf(AppLanguage l) => switch (l) {
  AppLanguage.zhHans => const Locale('zh', 'CN'),
  AppLanguage.zhHant => const Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
    countryCode: 'TW',
  ),
  AppLanguage.en => const Locale('en', 'US'),
};
