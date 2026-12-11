import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_info.dart';
import '../../app/format.dart';
import '../../app/logo.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/toast.dart';
import '../../platform/share_channel.dart';
import 'update_checker.dart';

/// 发现新版本时的提示：更新说明、大小；去下载（用浏览器打开安装包地址）、以后再说、跳过这个版本。
Future<void> showUpdateDialog(
  BuildContext context,
  WidgetRef ref,
  UpdateInfo info,
) async {
  final toast = Toaster.of(context);
  final action = await showDialog<_Action>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      return AlertDialog(
        title: Text(S.updateTitle(info.version)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final n in info.notes.take(8))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('· $n', style: const TextStyle(fontSize: 14)),
                ),
              if (info.size case final size?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    S.updateSize(formatBytes(size)),
                    style: TextStyle(fontSize: 13, color: p.inkFaint),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                S.updateKeepData,
                style: TextStyle(fontSize: 13, color: p.inkSoft),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _Action.skip),
            child: Text(S.updateSkip),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, _Action.later),
            child: Text(S.updateLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _Action.download),
            child: Text(S.updateDownload),
          ),
        ],
      );
    },
  );
  switch (action) {
    case _Action.download:
      if (!await SharePlatform.openUrl(info.url)) {
        await Clipboard.setData(ClipboardData(text: info.url));
        unawaited(toast.show(S.updateOpenFailed));
      }
    case _Action.skip:
      await ref.read(updateControllerProvider.notifier).skip(info);
    case _Action.later || null:
      break;
  }
}

enum _Action { download, later, skip }

/// 我的 → 版本：版本号、检查更新、自动检查的开关。
Future<void> showVersionSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (_) => const _VersionSheet(),
    );

class _VersionSheet extends ConsumerStatefulWidget {
  const _VersionSheet();

  @override
  ConsumerState<_VersionSheet> createState() => _VersionSheetState();
}

class _VersionSheetState extends ConsumerState<_VersionSheet> {
  var _checking = false;

  Future<void> _check() async {
    final toast = Toaster.of(context);
    setState(() => _checking = true);
    try {
      final info = await ref.read(updateControllerProvider.notifier).checkNow();
      if (!mounted) return;
      if (info == null) {
        unawaited(toast.show(S.updateLatest));
      } else {
        await showUpdateDialog(context, ref, info);
      }
    } on UpdateCheckFailed {
      unawaited(toast.show(S.updateFailed));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final state = ref.watch(updateControllerProvider);
    final supported = ref.watch(updateSupportedProvider);
    // 横屏或很矮的屏幕上放不下时可以滚动
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LogoMark(size: 64),
            const SizedBox(height: 12),
            Text(S.appName, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              S.aboutVersionValue(appVersion),
              style: TextStyle(fontSize: 13, color: p.inkFaint),
            ),
            if (supported) ...[
              const SizedBox(height: 20),
              if (state.available case final info?)
                FilledButton(
                  onPressed: () => showUpdateDialog(context, ref, info),
                  child: Text(S.updateTitle(info.version)),
                )
              else
                OutlinedButton(
                  onPressed: _checking ? null : _check,
                  child: Text(_checking ? S.updateChecking : S.updateCheck),
                ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(S.updateAuto, style: const TextStyle(fontSize: 15)),
                subtitle: Text(
                  S.updateAutoHint,
                  style: TextStyle(fontSize: 12, color: p.inkFaint),
                ),
                value: state.auto,
                onChanged: (on) =>
                    ref.read(updateControllerProvider.notifier).setAuto(on),
              ),
            ],
            // 开源许可：Apache-2.0、BSD、OFL 等要求随安装包附上声明，放在这里不占"我的"一行
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: p.inkFaint,
                textStyle: const TextStyle(fontSize: 12),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => showLicensePage(
                context: context,
                applicationName: S.appName,
                applicationVersion: S.aboutVersionValue(appVersion),
                useRootNavigator: true,
              ),
              child: Text(S.aboutLicenses),
            ),
          ],
        ),
      ),
    );
  }
}
