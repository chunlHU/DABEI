import 'dart:async';

import 'package:dabeidushu/app/strings.dart';
import 'package:dabeidushu/app/tablet.dart';
import 'package:dabeidushu/features/settings/app_language.dart';

/// 测试环境的系统语言是英文；界面文字按简体中文测
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguageController.debugDefault = AppLanguage.zhHans;
  S.language = AppLanguage.zhHans;
  // 测试窗口默认 800×600，短边正好够平板：已有的测试都按手机布局写，平板布局的测试自己打开
  debugTabletLayout = false;
  await testMain();
}
