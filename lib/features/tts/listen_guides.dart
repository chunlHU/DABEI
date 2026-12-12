import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../platform/reader_platform.dart';

/// 手机没有中文语音时的引导：各品牌打开 / 下载中文语音的步骤，可以直接打开系统语音设置。
///
/// 不读取手机品牌（不碰设备信息），几个常见品牌的步骤都列出来。
/// iOS 只有一种做法（朗读内容里下载中文声音），也没有办法直接打开那一页，所以只有"知道了"。
Future<void> showNoChineseGuide(BuildContext context) {
  final ios = Platform.isIOS;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.noChineseTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(S.noChineseBody),
            const SizedBox(height: 12),
            Text(
              ios ? S.noChineseStepsIos : S.noChineseSteps,
              style: const TextStyle(height: 1.6),
            ),
            const SizedBox(height: 12),
            Text(
              ios ? S.noChineseHintIos : S.noChineseHint,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(S.backgroundLater),
        ),
        if (!ios)
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              ReaderPlatform.openTtsSettings();
            },
            child: Text(S.openTtsSettings),
          ),
      ],
    ),
  );
}

/// 第一次听书时：引导把 App 设成允许后台运行（国产手机锁屏后容易被系统停掉）。
Future<void> showBackgroundGuide(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(S.backgroundTitle),
    content: SingleChildScrollView(
      child: Text(S.backgroundBody, style: const TextStyle(height: 1.6)),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: Text(S.backgroundLater),
      ),
      FilledButton(
        onPressed: () {
          Navigator.pop(ctx);
          ReaderPlatform.openAppSettings();
        },
        child: Text(S.backgroundGo),
      ),
    ],
  ),
);
