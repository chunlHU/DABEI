import 'dart:async';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/features/settings/app_language.dart';

/// 测试环境的系统语言是英文；界面文字按简体中文测
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguageController.debugDefault = AppLanguage.zhHans;
  S.language = AppLanguage.zhHans;
  await testMain();
}
