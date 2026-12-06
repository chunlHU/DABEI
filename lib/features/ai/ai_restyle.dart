import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/toast.dart';
import '../../data/providers.dart';
import '../notes/ai_card.dart';
import 'ai_client.dart' show AiError;
import 'ai_config.dart';
import 'ai_image_client.dart';
import 'ai_settings_page.dart';

/// 用默认的视觉模型把一张照片按 [prompt] 重画（笔记卡片的"AI 定制"、书架语录的背景都用它）。
///
/// 一次走完：没设置视觉模型时提示去设置；第一次发给某个服务商前问一句；记用量；
/// 用户照控制台填的模型名被换成了真正的 Model ID 时存回设置；失败时弹窗把原因给用户看全。
/// 成功返回画好的图，取消或失败返回 null。
Future<AiPicture?> restyleWithAi(
  BuildContext context,
  WidgetRef ref, {
  required File photo,
  required String prompt,
}) async {
  final config = ref.read(aiImageConfigProvider);
  if (config == null || !config.ready) {
    unawaited(
      showToast(
        context,
        S.cardAiNoModel,
        action: S.cardAiGoSettings,
        onAction: () => unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
          ),
        ),
      ),
    );
    return null;
  }
  if (!photo.existsSync()) {
    unawaited(Toaster.of(context).show(S.cardAiNeedPhoto));
    return null;
  }
  if (!await _confirmUpload(context, ref, config) || !context.mounted) {
    return null;
  }
  final settings = ref.read(aiSettingsProvider.notifier);
  final client = ref.read(aiImageClientProvider)(config);
  try {
    final pic = await client.restyle(
      photo: await prepareAiPhoto(await photo.readAsBytes()),
      mime: 'image/png',
      prompt: prompt,
    );
    settings.addUsage(config.id, const AiUsage(requests: 1));
    // 模型名换成了真正的 Model ID：存回设置，下次直接用
    final used = client.usedModel;
    if (used != null && used != config.model.trim() && context.mounted) {
      final now = ref.read(aiSettingsProvider).byId(config.id);
      if (now != null) settings.put(now.copyWith(model: used));
    }
    return pic;
  } on Object catch (e) {
    // 失败的原因可能很长（服务商的原话），弹窗给用户看全
    if (context.mounted) {
      unawaited(
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(
              S.cardAiFailed(
                e is AiError
                    ? e.message
                    : (e is FormatException ? e.message : '$e'),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
              ),
            ],
          ),
        ),
      );
    }
    return null;
  }
}

/// 第一次把照片发给某个服务商前问一句（同意过的记在本机；换了服务商再问）
Future<bool> _confirmUpload(
  BuildContext context,
  WidgetRef ref,
  AiConfig config,
) async {
  final repo = ref.read(bookRepositoryProvider);
  final who = config.host.isEmpty ? config.label : config.host;
  if (await repo.getSetting(aiCardConsentKey) == who) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.cardAiUploadTitle),
      content: Text(S.cardAiUploadBody(who)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(S.cardAiUploadOk),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  await repo.setSetting(aiCardConsentKey, who);
  return true;
}
