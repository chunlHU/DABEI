import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/first_frame_gate.dart';
import '../../data/providers.dart';

/// 颜色模式：白天、夜晚、跟随系统。界面和阅读页都跟着它：
/// 夜晚时阅读页用"夜间阅读主题"（夜间 / 纯黑），白天时用平时选的阅读主题。
enum AppColorMode { light, dark, system }

class AppColorModeController extends Notifier<AppColorMode> {
  static const key = 'app.colorMode';

  @override
  AppColorMode build() {
    unawaited(_load());
    return AppColorMode.system;
  }

  Future<void> _load() async {
    try {
      final raw = await ref.read(bookRepositoryProvider).getSetting(key);
      final m = AppColorMode.values.where((m) => m.name == raw).firstOrNull;
      if (m != null && m != state) state = m;
    } finally {
      FirstFrameGate.done();
    }
  }

  Future<void> set(AppColorMode m) async {
    state = m;
    await ref.read(bookRepositoryProvider).setSetting(key, m.name);
  }
}

final appColorModeProvider =
    NotifierProvider<AppColorModeController, AppColorMode>(
      AppColorModeController.new,
    );

ThemeMode themeModeOf(AppColorMode m) => switch (m) {
  AppColorMode.light => ThemeMode.light,
  AppColorMode.dark => ThemeMode.dark,
  AppColorMode.system => ThemeMode.system,
};
