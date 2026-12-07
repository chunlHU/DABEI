import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/tablet.dart';
import '../../app/theme.dart';
import '../../data/app_paths.dart';
import '../../data/providers.dart';
import '../library/library_catalog.dart';
import 'ai_chat_sheet.dart';
import 'ai_config.dart';
import 'ai_context.dart';
import 'ai_data.dart';

/// 大备读书的一段对话（书房助手）：围绕书架、标签、书单、笔记、阅读记录和公版书库提问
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
      library: await _libraryInfo(ref),
    );
    return shelfSystemPrompt(info);
  },
);

/// 公版书库的书目（随 App 带着，读不到就不带）
Future<List<LibraryBookInfo>> _libraryInfo(WidgetRef ref) async {
  try {
    final books = await ref.read(libraryCatalogProvider.future);
    return [
      for (final b in books)
        LibraryBookInfo(
          title: b.title,
          author: b.author,
          era: b.era,
          extent: b.extent,
          tags: b.tags,
          intro: b.intro,
          highlights: b.highlights,
          available: b.available,
        ),
    ];
  } catch (_) {
    return const [];
  }
}

/// 打开书房助手：接着上次那段对话（对话框里可以开新对话、切换到别的对话）。
/// 平板上对话框开着时再点是关掉
Future<void> openShelfAi(BuildContext context, WidgetRef ref) {
  final store = AiChatStore(ref.read(appPathsProvider));
  return showAiChat(
    context,
    shelfChatRequest(ref, store.latestShelfScope()),
    toggle: true,
  );
}

/// 书库、书架、笔记页上浮着的 AI 小圆按钮（只是按钮本身；摆在哪、怎么拖见 [AiFabLayer]）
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
            child: Center(child: AiMark(color: pal.ink)),
          ),
        ),
      ),
    );
  }
}

/// 放 AI 小按钮的一层（盖在书库、书架、笔记页上面）：按钮可以拖到别的位置，
/// 松手后贴到近的那一边，位置记在 AI 设置里，下次打开还在那儿。
/// 上下能放的范围避开顶上的标题栏，左右贴边留 [margin]。
class AiFabLayer extends ConsumerStatefulWidget {
  const AiFabLayer({super.key});

  static const margin = 16.0;

  /// 顶上标题栏的高度（按钮不拖进去，免得盖住标题栏的按钮）
  static const top = kToolbarHeight + 8;

  @override
  ConsumerState<AiFabLayer> createState() => _AiFabLayerState();
}

class _AiFabLayerState extends ConsumerState<AiFabLayer> {
  /// 正在拖：按钮左上角的位置；不在拖时为 null（按存下的位置放）
  Offset? _drag;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(aiSettingsProvider);
    final padTop = MediaQuery.paddingOf(context).top;
    return LayoutBuilder(
      builder: (context, c) {
        const size = AiFab.size, m = AiFabLayer.margin;
        final minY = padTop + AiFabLayer.top;
        final maxY = max(minY, c.maxHeight - size - m);
        final rest = Offset(
          s.fabLeft ? m : c.maxWidth - size - m,
          minY + (maxY - minY) * s.fabY,
        );
        final at = _drag ?? rest;
        return Stack(
          children: [
            AnimatedPositioned(
              // 拖的时候跟手，松手后滑到贴边的位置
              duration: _drag == null
                  ? const Duration(milliseconds: 220)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              left: at.dx,
              top: at.dy,
              child: GestureDetector(
                onPanStart: (_) => setState(() => _drag = rest),
                onPanUpdate: (d) => setState(() {
                  final p = (_drag ?? rest) + d.delta;
                  _drag = Offset(
                    p.dx.clamp(0, c.maxWidth - size),
                    p.dy.clamp(minY, maxY),
                  );
                }),
                onPanEnd: (_) {
                  final p = _drag;
                  if (p == null) return;
                  final left = p.dx + size / 2 < c.maxWidth / 2;
                  final y = maxY > minY ? (p.dy - minY) / (maxY - minY) : 1.0;
                  ref
                      .read(aiSettingsProvider.notifier)
                      .setFabPosition(left: left, y: y);
                  setState(() => _drag = null);
                },
                onPanCancel: () => setState(() => _drag = null),
                child: const AiFab(),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 平板上书单、统计页也放 AI 小按钮（手机上这两页是从"我的"点进去的，不放）。
/// 这两页在侧栏里和书库、书架、笔记并列，没有按钮会让人以为这里不能问 AI
class TabletAiFab extends ConsumerWidget {
  const TabletAiFab({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show =
        isTabletLayout(context) &&
        ref.watch(aiSettingsProvider.select((s) => s.showFab));
    return Stack(
      children: [
        Positioned.fill(child: child),
        if (show) const Positioned.fill(child: AiFabLayer()),
      ],
    );
  }
}

/// AI 助手的标志：大写 A、小写 i，i 上面那一点换成稍大的红色圆点，别的不加。
/// 两个字母都自己画（不用字体）：各家字体的字形、基线、i 点的位置不一样，换成红点后对不齐。
/// 这样画出来 A 和 i 的底边一样齐，红点的顶和 A 的顶一样齐；标志正好占满 [AiMark] 的大小，
/// 放进方框里用 Center 就是居中的。
/// 不用闪光图标：书架上"智能扫描"已经用了它，两个按钮会看混。
class AiMark extends StatelessWidget {
  const AiMark({super.key, required this.color, this.fontSize = 20});

  /// 字母的颜色（红点固定是 [aiDotRed]）
  final Color color;

  /// 大小按字号算：字母的高度约是字号的 0.78
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final g = AiMarkGeometry(fontSize);
    return SizedBox(
      width: g.width,
      height: g.height,
      child: CustomPaint(painter: _AiPainter(g, color)),
    );
  }
}

/// i 上的红点
const aiDotRed = Color(0xFFD2452F);

/// [AiMark] 的几何：坐标都在 (0,0)–([width],[height]) 里，字母的顶在 0、底在 [height]
class AiMarkGeometry {
  AiMarkGeometry(double fontSize) : cap = fontSize * 0.78;

  /// 字母（A）的高度
  final double cap;

  double get height => cap;

  /// A 的宽和笔画
  double get aWidth => cap * 0.86;
  double get _base => cap * 0.22; // 腿在底边的宽
  double get _apex => cap * 0.09; // 顶上平头的半宽

  /// i 的竖：宽、高（和小写字母一样高）、离 A 多远
  double get stem => cap * 0.17;
  double get stemHeight => cap * 0.6;
  double get gap => cap * 0.1;
  double get stemLeft => aWidth + gap;

  /// 红点：比竖略宽，顶和 A 的顶齐
  double get dotRadius => cap * 0.115;
  Offset get dotCenter => Offset(stemLeft + stem / 2, dotRadius);

  double get width => stemLeft + max(stem, dotRadius * 2);

  /// A：外轮廓一笔画完（两条腿、横），中间三角的洞另画一圈，用奇偶规则挖掉
  Path aPath() {
    final h = cap, w = aWidth, cx = w / 2;
    // 内边和外边平行：离底边 t 高处，左腿内边的 x
    final slope = (cx - _apex) / h;
    double inner(double t) => _base + slope * t;
    final barTop = h * 0.36, barBottom = barTop - h * 0.15; // 离底边的高度
    final apexT = (cx - _base) / slope; // 两条内边交在这里
    return Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(0, h)
      ..lineTo(cx - _apex, 0)
      ..lineTo(cx + _apex, 0)
      ..lineTo(w, h)
      ..lineTo(w - _base, h)
      ..lineTo(w - inner(barBottom), h - barBottom)
      ..lineTo(inner(barBottom), h - barBottom)
      ..lineTo(_base, h)
      ..close()
      ..moveTo(inner(barTop), h - barTop)
      ..lineTo(cx, h - apexT)
      ..lineTo(w - inner(barTop), h - barTop)
      ..close();
  }
}

class _AiPainter extends CustomPainter {
  const _AiPainter(this.g, this.color);

  final AiMarkGeometry g;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = color
      ..isAntiAlias = true;
    canvas.drawPath(g.aPath(), ink);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          g.stemLeft,
          g.height - g.stemHeight,
          g.stem,
          g.stemHeight,
        ),
        Radius.circular(g.stem * 0.2),
      ),
      ink,
    );
    canvas.drawCircle(g.dotCenter, g.dotRadius, Paint()..color = aiDotRed);
  }

  @override
  bool shouldRepaint(_AiPainter old) =>
      old.g.cap != g.cap || old.color != color;
}
