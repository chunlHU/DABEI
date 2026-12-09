import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../app/strings.dart';
import '../../../app/theme.dart';
import '../../reader/render/cjk_spacing.dart' show isHan;
import '../title_keywords.dart';
import 'book_cover.dart';

/// 内置封面：书没有封面时随机用一种（按书固定），也可以在设置里统一成一种、给某本书单独换。
///
/// 几种是同一套版式（和书库里《论语》的封面一样）：上方"大备读书 · 公版书库"，竖排大字书名、
/// 竖排作者、红色"大备"印章、右下一道金色的光，只是底色不同。都是现画的，任何尺寸都清楚，不占安装包。
/// 存的是名字：以前的风格名字找不到时当作没选（随机）。
enum CoverStyle {
  /// 孔雀蓝
  peacock(Color(0xFF1F6E8C), Color(0xFF134B61)),

  /// 中国红：和印章同色系，印章外加一圈米白的边
  red(Color(0xFFC0392B), Color(0xFF7E1F1A)),

  /// 松石绿
  jade(Color(0xFF2F8F6A), Color(0xFF1C5F45)),

  /// 青莲紫
  purple(Color(0xFF6A4C93), Color(0xFF432E63));

  const CoverStyle(this.top, this.bottom);

  /// 底色从上到下的渐变
  final Color top;
  final Color bottom;
}

/// 按 [seed]（书的 id）随机选的风格：同一本书每次一样
CoverStyle randomCoverStyle(String seed) =>
    CoverStyle.values[_mix(BookTones.hashOf('$seed#cover')) %
        CoverStyle.values.length];

/// 把字符串散列再搅匀一次：只差最后一个字的 id（a、b、c……）散列值也只差一点，直接取余会扎堆在同一种风格上
int _mix(int h) {
  var x = h & 0xffffffff;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
  x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff;
  return (x ^ (x >> 16)) & 0x7fffffff;
}

/// 书脊的颜色：封面中间的底色（[seed] 留着给以后按书变化的风格用）
Color coverSpineColor(CoverStyle style, String seed) =>
    Color.lerp(style.top, style.bottom, 0.5)!;

const _cream = Color(0xFFEFE6D2);
const _sealRed = Color(0xFF9C2B1F);
const _gold = Color(0xFFDEBA70);

/// 底色本身偏红时印章会融进去
bool _reddish(CoverStyle s) => s == CoverStyle.red;

bool _cjk(String s) => s.runes.any(isHan);

/// 竖排时一列显示的字（去掉空白和书名号）
List<String> _verticalChars(String title) => title.characters
    .where((c) => c.trim().isNotEmpty && c != '《' && c != '》')
    .toList();

/// 一种风格的封面（没有图片时显示）。[seed] 决定随机的细节（印章边上缺的几处），通常是书的 id。
///
/// 比例按 1200×1800 的书库封面换算（[w] 是封面宽度）。
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.style,
    required this.title,
    required this.seed,
    this.author,
    this.format,
  });

  final CoverStyle style;
  final String title;
  final String seed;
  final String? author;

  /// 留着兼容调用方：这套版式不显示格式
  final String? format;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth.isFinite ? c.maxWidth : 100.0;
      final h = c.maxHeight.isFinite ? c.maxHeight : w * 1.5;
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _CoverPainter(style))),
          ..._texts(context, w, h),
        ],
      );
    },
  );

  List<Widget> _texts(BuildContext context, double w, double h) {
    final serif = context.titleFont;
    final label = Color.lerp(_cream, style.top, 0.35)!;
    final soft = Color.lerp(_cream, style.top, 0.22)!;
    final seal = max(7.0, w * 0.11);
    final who = author?.trim();
    final out = <Widget>[];

    // 上方的小字：封面小时看不清，不画
    if (w >= 110) {
      out.add(
        Positioned(
          left: 0,
          right: 0,
          top: h * 0.075,
          child: Text(
            S.coverLibraryLabel,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: TextStyle(
              fontFamily: serif,
              fontSize: w * 0.025,
              letterSpacing: w * 0.012,
              fontWeight: FontWeight.w300,
              color: label,
            ),
          ),
        ),
      );
    }

    double sealTop;
    if (_cjk(title)) {
      // 竖排书名：放不下时先取书名的关键部分（去掉"（精校版）"之类），再把字缩小（最多到一半），最后才截断
      final chars = _verticalChars(spineTitle(title));
      final base = w * 0.197;
      final top = h * 0.239;
      final avail = h * 0.93 - seal - h * 0.022 - top;
      final size = max(base * 0.5, min(base, avail / (chars.length * 1.1)));
      final room = max(1, (avail / (size * 1.1)).floor());
      final shown = chars.length <= room
          ? chars
          : [...chars.take(room - 1), '︙'];
      out.add(
        Positioned(
          left: w * 0.25 - size * 0.6,
          width: size * 1.2,
          top: top,
          child: Column(
            children: [
              for (final ch in shown)
                SizedBox(
                  height: size * 1.1,
                  child: Text(
                    ch,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: serif,
                      fontSize: size,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: _cream,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      sealTop = top + shown.length * size * 1.1 + h * 0.022;
      // 竖排作者：在书名右边，比书名低一点开始
      if (who != null && who.isNotEmpty && w >= 70) {
        final s = max(5.5, w * 0.038);
        final step = s * 1.35;
        final room = max(1, ((h * 0.88 - h * 0.261) / step).floor());
        final chars = _verticalChars(who);
        final list = chars.length <= room
            ? chars
            : [...chars.take(room - 1), '︙'];
        out.add(
          Positioned(
            left: w * 0.467 - s,
            width: s * 2,
            top: h * 0.261,
            child: Column(
              children: [
                for (final ch in list)
                  SizedBox(
                    height: step,
                    child: Text(
                      ch,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: serif,
                        fontSize: s,
                        height: 1,
                        fontWeight: FontWeight.w300,
                        color: soft,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }
    } else {
      // 西文书名竖排不好读：横排，左对齐，作者在下面
      out.add(
        Positioned(
          left: w * 0.16,
          right: w * 0.1,
          top: h * 0.24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: w < 60 ? 3 : 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: serif,
                  fontSize: max(7.0, w * 0.12),
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: _cream,
                ),
              ),
              if (who != null && who.isNotEmpty && w >= 70) ...[
                SizedBox(height: w * 0.05),
                Text(
                  who,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: serif,
                    fontSize: max(5.5, w * 0.05),
                    height: 1.3,
                    fontWeight: FontWeight.w300,
                    color: soft,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
      sealTop = h * 0.7;
    }

    out.add(
      Positioned(
        left: w * 0.25 - seal / 2,
        top: sealTop,
        width: seal,
        height: seal,
        child: CoverSeal(seed: seed, framed: _reddish(style)),
      ),
    );
    return out;
  }
}

/// 红色的"大备"方印：边上随机缺几处，像盖出来的。[framed] 时外面加一圈米白的边（红底封面上用）。
class CoverSeal extends StatelessWidget {
  const CoverSeal({super.key, required this.seed, this.framed = false});

  final String seed;
  final bool framed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final size = c.biggest.shortestSide;
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (framed)
            Positioned(
              left: -size * 0.05,
              top: -size * 0.05,
              right: -size * 0.05,
              bottom: -size * 0.05,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(size * 0.09),
                  border: Border.all(
                    color: _cream.withValues(alpha: 0.92),
                    width: max(0.6, size * 0.023),
                  ),
                ),
              ),
            ),
          CustomPaint(painter: _SealPainter(BookTones.hashOf('$seed#seal'))),
          // 和书库封面图一样：再小的印章上也有字（书架网格里印章只有十来个像素）
          if (size >= 6)
            Center(
              child: Text(
                '大备',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: context.titleFont,
                  fontSize: size * 0.34,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  color: _cream,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _SealPainter extends CustomPainter {
  _SealPainter(this.seed);

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Offset.zero & Size(s, s);
    canvas.saveLayer(rect.inflate(1), Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(s * 0.06)),
      Paint()..color = _sealRed,
    );
    if (s >= 14) {
      // 印泥不均：边上一圈随机抠掉一些小点
      final rnd = Random(seed);
      final clear = Paint()..blendMode = BlendMode.dstOut;
      final edge = s / 14;
      for (var i = 0; i < 70; i++) {
        final along = rnd.nextDouble() * s;
        final depth = rnd.nextDouble() * edge;
        final pos = switch (rnd.nextInt(4)) {
          0 => Offset(along, depth),
          1 => Offset(along, s - depth),
          2 => Offset(depth, along),
          _ => Offset(s - depth, along),
        };
        canvas.drawCircle(
          pos,
          s * (0.006 + rnd.nextDouble() * 0.012),
          clear..color = Color.fromRGBO(0, 0, 0, 0.6 + rnd.nextDouble() * 0.4),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SealPainter old) => old.seed != seed;
}

/// 底：上下渐变、细密的织物纹理、四周压暗（用底色本身的深色，不发灰），右下一道金色的光
class _CoverPainter extends CustomPainter {
  _CoverPainter(this.style);

  final CoverStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [style.top, style.bottom],
        ).createShader(all),
    );
    // 织物纹理：竖线亮一点、横线暗一点，很淡
    final step = max(1.5, w / 160);
    final light = Paint()
      ..color = const Color(0x0AFFFFFF)
      ..strokeWidth = step * 0.4;
    final dark = Paint()
      ..color = const Color(0x0C000000)
      ..strokeWidth = step * 0.35;
    for (var x = 0.0; x < w; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), light);
    }
    for (var y = 0.0; y < h; y += step * 1.3) {
      canvas.drawLine(Offset(0, y), Offset(w, y), dark);
    }
    // 四周压暗
    final deep = Color.lerp(style.bottom, Colors.black, 0.45)!;
    canvas.drawRect(
      all,
      Paint()
        ..shader =
            RadialGradient(
              center: const Alignment(0, -0.15),
              radius: 0.95,
              colors: [deep.withValues(alpha: 0), deep.withValues(alpha: 0.38)],
              stops: const [0.55, 1],
            ).createShader(
              Rect.fromLTWH(
                0,
                0,
                max(w, h),
                max(w, h),
              ).shift(Offset((w - max(w, h)) / 2, (h - max(w, h)) / 2)),
            ),
    );
    // 金色的光：从右边斜到底边，中间最亮，两头淡出
    final a = Offset(w * 1.033, h * 0.656);
    final b = Offset(w * 0.467, h * 1.033);
    Shader shader(double alpha) => LinearGradient(
      colors: [
        _gold.withValues(alpha: 0),
        _gold.withValues(alpha: alpha * 0.55),
        _gold.withValues(alpha: alpha),
        _gold.withValues(alpha: alpha * 0.55),
        _gold.withValues(alpha: 0),
      ],
      stops: const [0, 0.3, 0.5, 0.7, 1],
    ).createShader(Rect.fromPoints(a, b));
    final line = max(0.6, w * 0.0035);
    canvas.drawLine(
      a,
      b,
      Paint()
        ..shader = shader(0.55)
        ..strokeWidth = line * 3.5
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, max(1, w * 0.008)),
    );
    canvas.drawLine(
      a,
      b,
      Paint()
        ..shader = shader(0.95)
        ..strokeWidth = line,
    );
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.style != style;
}
