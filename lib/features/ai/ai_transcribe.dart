import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/toast.dart';
import '../../data/providers.dart';
import 'ai_client.dart';
import 'ai_config.dart';
import 'ai_settings_page.dart';

/// 第一次把摘录图片发给某个服务商前问过、同意了的服务商（存本机）
const aiTranscribeConsentKey = 'notes.aiTranscribeConsent';

/// 测试里换成假的
AiClient Function(AiConfig)? debugTranscribeClient;

/// "AI 誊写"：把 PDF 框选摘录的图片交给用户自己设置的 AI（默认的问答模型，要能看图），
/// 把图里的文字原样抄下来。不给扫描版做全文 OCR，用到哪一块抄哪一块。
///
/// 没设置 AI 时提示去设置；第一次发给某个服务商前问一句；记用量；失败时弹窗把原因给用户看全。
/// 成功返回抄下来的文字，取消或失败返回 null。
Future<String?> transcribeWithAi(
  BuildContext context,
  WidgetRef ref,
  Uint8List png,
) async {
  final config = ref.read(aiConfigProvider);
  if (!config.ready) {
    unawaited(
      showToast(
        context,
        S.transcribeNoAi,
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
  if (!await _confirm(context, ref, config) || !context.mounted) return null;
  final client = (debugTranscribeClient ?? AiClient.new)(config);
  final buf = StringBuffer();
  try {
    await for (final t in client.chatWithImage(
      system: transcribeSystem,
      prompt: transcribePrompt,
      png: png,
    )) {
      buf.write(t);
    }
    ref
        .read(aiSettingsProvider.notifier)
        .addUsage(
          config.id,
          client.usage ??
              AiUsage(
                requests: 1,
                // 图片按约 1000 token 估
                input: 1000,
                output: (buf.length * 0.7).round(),
                estimated: true,
              ),
        );
    return cleanTranscript(buf.toString());
  } on Object catch (e) {
    if (context.mounted) {
      unawaited(
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(S.transcribeFailed(e is AiError ? e.message : '$e')),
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

const transcribeSystem =
    '你是一个仔细的誊写员。用户给你一张从书或论文里截下来的图片，你只把图片里的文字原样抄写出来：'
    '不翻译、不总结、不解释、不补全看不清的字（看不清的用 □ 代替）。'
    '保留原来的分段；行末因为排版断开的句子接起来；数学公式用 LaTeX（行内用 \$…\$）；'
    '表格用 Markdown 表格。图片里没有文字时只回答"（无文字）"。只输出抄下来的内容。';

const transcribePrompt = '请把这张图片里的文字原样誊写出来。';

/// 去掉模型有时会加的代码块围栏、前后空白；"（无文字）"当成空
String cleanTranscript(String s) {
  var t = s.trim();
  final fence = RegExp(r'^```[a-zA-Z]*\n([\s\S]*?)\n```$');
  final m = fence.firstMatch(t);
  if (m != null) t = m.group(1)!.trim();
  if (t == '（无文字）' || t == '(无文字)') return '';
  return t;
}

Future<bool> _confirm(
  BuildContext context,
  WidgetRef ref,
  AiConfig config,
) async {
  final repo = ref.read(bookRepositoryProvider);
  final who = config.host.isEmpty ? config.label : config.host;
  if (await repo.getSetting(aiTranscribeConsentKey) == who) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(S.transcribeUploadTitle),
      content: Text(S.transcribeUploadBody(who)),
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
  await repo.setSetting(aiTranscribeConsentKey, who);
  return true;
}
