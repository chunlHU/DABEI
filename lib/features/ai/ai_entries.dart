import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../data/providers.dart';
import 'ai_chat_sheet.dart';
import 'ai_config.dart';
import 'ai_context.dart';
import 'ai_data.dart';

/// "我的"页底部的书房助手：围绕书架、标签、书单、笔记、阅读记录提问。
Future<void> openShelfAi(BuildContext context, WidgetRef ref) => showAiChat(
  context,
  AiChatRequest(
    scope: AiChatStore.shelfScope,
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
  ),
);
