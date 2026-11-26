import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/first_frame_gate.dart';
import '../../app/strings.dart';
import '../../data/providers.dart';

/// 界面语言：简体中文、繁体中文、英文。只换界面上的字，书的正文不翻译。
/// 没选过时跟着手机的语言（繁体地区用繁体，非中文用英文）。存在本机设置里。
class AppLanguageController extends Notifier<AppLanguage> {
  static const key = 'app.language';

  /// 每种语言在选项里的名字（用它自己的文字写）
  static const names = {
    AppLanguage.zhHans: '简体中文',
    AppLanguage.zhHant: '繁體中文',
    AppLanguage.en: 'English',
  };

  /// 只给测试用：不看手机语言，固定用这个（测试环境的系统语言是英文）
  static AppLanguage? debugDefault;

  @override
  AppLanguage build() {
    S.language =
        debugDefault ?? systemDefault(PlatformDispatcher.instance.locale);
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
      if (saved != null && saved != state) _apply(saved);
    } finally {
      FirstFrameGate.done();
    }
  }

  Future<void> set(AppLanguage l) async {
    if (l != state) _apply(l);
    await ref.read(bookRepositoryProvider).setSetting(key, l.name);
  }

  void _apply(AppLanguage l) {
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
