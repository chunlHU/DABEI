import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../../data/providers.dart';
import 'ai_chat_sheet.dart';
import 'ai_config.dart';
import 'ai_context.dart';
import 'ai_data.dart';

/// 大备读书的一段对话（书房助手）：围绕书架、标签、书单、笔记、阅读记录提问
AiChatRequest shelfChatRequest(WidgetRef ref, String scope) => AiChatRequest(
  scope: scope,
  title: S.aiShelfTitle,
  emptyHint: S.aiShelfEmpty,
  quick: S.aiShelfQuick,
  quickPrompts: S.aiShelfQuickPrompts,
  system: (_) async {
    final shelf = await ref.read(bookRepositoryProvider).watchShelf().first;
    final info = await loadShelfAskInfo(
      ref.read(appDatabaseProvider),
      shelf,
      includeNotes: ref.read(aiSettingsProvider).includeNotes,
    );
    return shelfSystemPrompt(info);
  },
);

/// 打开书房助手：接着上次那段对话（对话框里可以开新对话、切换到别的对话）
Future<void> openShelfAi(BuildContext context, WidgetRef ref) {
  final store = AiChatStore(ref.read(appPathsProvider));
  return showAiChat(context, shelfChatRequest(ref, store.latestShelfScope()));
}

/// 书架、笔记页右下角的 AI 小圆按钮（选择模式时不显示，由页面决定）
class AiFab extends ConsumerWidget {
  const AiFab({super.key});

  static const size = 46.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pal = context.palette;
    return Tooltip(
      message: S.aiShelfTitle,
      child: Material(
        color: pal.surface,
        elevation: 3,
        shadowColor: Colors.black26,
        shape: CircleBorder(side: BorderSide(color: pal.hairline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(openShelfAi(context, ref)),
          child: SizedBox.square(
            dimension: size,
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 22,
              color: pal.accent,
            ),
          ),
        ),
      ),
    );
  }
}
