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
            child: Center(child: AiMark(color: pal.accent)),
          ),
        ),
      ),
    );
  }
}

/// AI 助手的标志：大写 A、小写 i，i 上面那一点换成稍大的红色圆点，别的不加。
/// 自己画（不用字体里的 i）：各家字体的 i 点大小、位置不一样，换成红点后对不齐。
/// 不用闪光图标：书架上"智能扫描"已经用了它，两个按钮会看混。
class AiMark extends StatelessWidget {
  const AiMark({super.key, required this.color, this.fontSize = 20});

  /// 字母的颜色（红点固定是 [aiDotRed]）
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: fontSize * 1.08,
    height: fontSize,
    child: CustomPaint(
      // 字体跟着界面走（界面字体、系统字体）
      painter: _AiPainter(
        DefaultTextStyle.of(context).style.copyWith(
          fontSize: fontSize,
          height: 1,
          fontWeight: FontWeight.w800,
          color: color,
          letterSpacing: 0,
        ),
      ),
    ),
  );
}

/// i 上的红点
const aiDotRed = Color(0xFFD2452F);

class _AiPainter extends CustomPainter {
  const _AiPainter(this.style);

  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final fontSize = style.fontSize!;
    final color = style.color!;
    final a = TextPainter(
      text: TextSpan(text: 'A', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    // 字母的底边放在框底往上一点（留出和大写字母一样的视觉重心）
    final baseline = a.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final bottom = size.height * 0.9;
    a.paint(canvas, Offset(0, bottom - baseline));
    final stem = fontSize * 0.16;
    final xHeight = fontSize * 0.5;
    final x = a.width + fontSize * 0.1;
    // i 的竖：和小写字母一样高
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, bottom - xHeight, stem, xHeight),
        Radius.circular(stem * 0.25),
      ),
      Paint()..color = color,
    );
    // 红点：比竖略宽，和竖之间留一道缝，顶和 A 的顶差不多齐
    final r = fontSize * 0.115;
    a.dispose();
    canvas.drawCircle(
      Offset(x + stem / 2, bottom - xHeight - fontSize * 0.1 - r),
      r,
      Paint()..color = aiDotRed,
    );
  }

  @override
  bool shouldRepaint(_AiPainter old) => old.style != style;
}
