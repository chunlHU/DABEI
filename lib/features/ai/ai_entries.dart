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
            child: AiMark(color: pal.accent),
          ),
        ),
      ),
    );
  }
}

/// AI 助手的标志：粗体"AI"两个字母，右上角一颗小四角星和一个小圆点。
/// 不用闪光图标：书架上"智能扫描"已经用了它，两个按钮会看混。
class AiMark extends StatelessWidget {
  const AiMark({super.key, required this.color, this.size = 46});

  final Color color;

  /// 按钮的边长（字母和点缀按它缩放）
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = size / 46;
    return Center(
      child: SizedBox(
        width: 30 * k,
        height: 24 * k,
        child: CustomPaint(
          painter: _SparklePainter(color),
          child: Align(
            alignment: const Alignment(-0.6, 0.55),
            child: Text(
              'AI',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 18 * k,
                height: 1,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5 * k,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 右上角的四角星（大）和它左下的小圆点
class _SparklePainter extends CustomPainter {
  const _SparklePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final r = size.height * 0.22;
    final c = Offset(size.width - r, r);
    // 四角星：四个尖，中间收得很细
    final w = r * 0.28;
    final star = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + w, c.dy - w, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + w, c.dy + w, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - w, c.dy + w, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - w, c.dy - w, c.dx, c.dy - r)
      ..close();
    canvas
      ..drawPath(star, paint)
      ..drawCircle(
        Offset(c.dx - r * 1.55, c.dy - r * 0.55),
        size.height * 0.05,
        paint..color = color.withValues(alpha: 0.7),
      );
  }

  @override
  bool shouldRepaint(_SparklePainter old) => old.color != color;
}
