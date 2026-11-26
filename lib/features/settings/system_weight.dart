import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/providers.dart';
import '../../platform/platform_info.dart';
import 'app_language.dart';

/// 手机系统现在用多粗的字。
///
/// 小米 HyperOS"字体粗细"、安卓"粗体文字"改了以后，系统自己的字跟着变，Flutter 画的字不会。
/// 这里请原生代码测出系统现在的字重（[PlatformInfo.systemFontWeight]），界面的字（[AppWeights]）
/// 和正文"字重：系统"都用它；App 每次回到前台再测一次，改了马上跟上。
class SystemWeight {
  const SystemWeight({this.detected, this.detail = ''});

  /// 测出的字重；测不出来（字体不能调粗细、不是安卓）时为 null
  final int? detected;

  /// 原生侧的测量细节（设置页"开发"里显示，排查用）
  final String detail;

  /// 实际用的字重
  int get effective => detected ?? AppWeights.fallback;

  @override
  bool operator ==(Object other) =>
      other is SystemWeight && other.detected == detected;

  @override
  int get hashCode => detected.hashCode;
}

class SystemWeightController extends Notifier<SystemWeight> {
  @override
  SystemWeight build() => const SystemWeight();

  /// 测一次；字重变了就换掉界面字重并重画
  Future<void> refresh() async {
    final m = await PlatformInfo.systemFontWeight();
    if (m == null) return;
    final w = (m['weight'] as num?)?.toInt();
    final detected = w == null || w < 150 || w > 800 ? null : w;
    final detail = [
      for (final e in m.entries)
        if (e.value != null && '${e.value}'.isNotEmpty) '${e.key}: ${e.value}',
    ].join('\n');
    final next = SystemWeight(detected: detected, detail: detail);
    final changed = AppWeights.follow(next.effective, level: AppWeights.level);
    state = next;
    if (changed) {
      // 界面上已经画好的字（包括 const 的组件）全部重画
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppLanguageController.rebuildAll(),
      );
    }
  }
}

final systemWeightProvider =
    NotifierProvider<SystemWeightController, SystemWeight>(
      SystemWeightController.new,
    );

/// 界面字重三档：细 / 标准（默认）/ 粗，在系统字重上加一点。存在本机。
class UiWeightController extends Notifier<int> {
  static const key = 'ui.weightLevel';

  @override
  int build() {
    unawaited(_load());
    return AppWeights.defaultLevel;
  }

  Future<void> _load() async {
    final raw = await ref.read(bookRepositoryProvider).getSetting(key);
    final l = int.tryParse(raw ?? '');
    if (l != null && l != state) _apply(l);
  }

  Future<void> set(int level) async {
    _apply(level);
    await ref.read(bookRepositoryProvider).setSetting(key, '$level');
  }

  void _apply(int level) {
    state = level.clamp(0, AppWeights.levelOffsets.length - 1);
    if (AppWeights.follow(AppWeights.system, level: state)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppLanguageController.rebuildAll(),
      );
    }
  }
}

final uiWeightProvider = NotifierProvider<UiWeightController, int>(
  UiWeightController.new,
);
