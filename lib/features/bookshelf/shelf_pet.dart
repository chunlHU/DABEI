import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';

/// 书架小宠物：书架语录右下角的小东西，在"我的 → 我的形象"里选。
/// 小动物每隔几秒动一下（小狗摇头摆尾、小猫眨眼甩尾巴、小鸟跳两下、兔子抖耳朵），点一下也会动。
/// 都是代码画的线条小画（不用图片），跟着浅色 / 深色主题。
/// 羽毛笔后来去掉了：以前选了羽毛笔的换成小狗。
enum ShelfPet { dog, cat, bird, rabbit, none }

extension ShelfPetX on ShelfPet {
  String get label => S.petNames[index];

  /// 会动的（"不要"不动）
  bool get animated => this != ShelfPet.none;

  static ShelfPet of(String? name) =>
      ShelfPet.values.where((p) => p.name == name).firstOrNull ?? ShelfPet.dog;
}

/// 一只小宠物：每隔 4–9 秒做一次动作，点一下也做。测试里、系统关了动画时不动。
class ShelfPetView extends StatefulWidget {
  const ShelfPetView({
    super.key,
    required this.pet,
    this.size = 46,
    this.idle = true,
  });

  final ShelfPet pet;
  final double size;

  /// 隔一会儿自己动（false = 只有点了才动，选宠物的地方用）
  final bool idle;

  /// 测试里不动（不然界面一直在画，等不到"画完"）
  static bool enabled = !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<ShelfPetView> createState() => _ShelfPetViewState();
}

class _ShelfPetViewState extends State<ShelfPetView>
    with SingleTickerProviderStateMixin {
  late final _ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  final _rnd = Random();
  Timer? _timer;

  bool get _canMove =>
      ShelfPetView.enabled &&
      widget.pet.animated &&
      !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(ShelfPetView old) {
    super.didUpdateWidget(old);
    if (old.pet != widget.pet || old.idle != widget.idle) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    // 动作做完时页面可能已经关了
    if (!mounted || !widget.idle || !_canMove) return;
    _timer = Timer(Duration(milliseconds: 4000 + _rnd.nextInt(5000)), () {
      if (!mounted) return;
      unawaited(_play().whenComplete(_schedule));
    });
  }

  Future<void> _play() async {
    if (!_canMove || _ctl.isAnimating) return;
    try {
      await _ctl.forward(from: 0).orCancel;
    } on TickerCanceled {
      // 页面关了
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pet == ShelfPet.none) {
      return SizedBox(width: widget.size, height: widget.size);
    }
    final p = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: widget.pet.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_play()),
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _ctl,
            builder: (context, _) => CustomPaint(
              size: Size.square(widget.size),
              painter: PetPainter(
                widget.pet,
                t: _ctl.value,
                line: p.inkSoft.withValues(alpha: dark ? 0.75 : 0.7),
                dark: dark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 画一只小宠物。[t] 是动作的进度（0–1；0 是静止的样子）。
class PetPainter extends CustomPainter {
  const PetPainter(
    this.pet, {
    required this.t,
    required this.line,
    required this.dark,
  });

  final ShelfPet pet;
  final double t;
  final Color line;
  final bool dark;

  Color _fill(int argb) {
    final c = Color(argb);
    return dark ? Color.lerp(c, const Color(0xFF2A2F2B), 0.45)! : c;
  }

  Paint get _stroke => Paint()
    ..color = line
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.1
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Paint _paint(int argb) => Paint()..color = _fill(argb);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    switch (pet) {
      case ShelfPet.dog:
        _dog(canvas, s);
      case ShelfPet.cat:
        _cat(canvas, s);
      case ShelfPet.bird:
        _bird(canvas, s);
      case ShelfPet.rabbit:
        _rabbit(canvas, s);
      case ShelfPet.none:
        break;
    }
    canvas.restore();
  }

  /// 衰减的摆动：动作开始时大，慢慢停下
  double _wiggle(double times, double amp) =>
      sin(t * pi * times) * amp * (1 - t);

  void _fillStroke(Canvas c, Path path, int argb) {
    c
      ..drawPath(path, _paint(argb))
      ..drawPath(path, _stroke);
  }

  // ---------------- 小狗：坐着，摇头、摆尾巴 ----------------

  void _dog(Canvas c, double s) {
    Offset o(double x, double y) => Offset(x * s, y * s);
    const body = 0xFFE6CFA6, ear = 0xFFB88B5A;
    // 尾巴（在身子后面）
    c.save();
    c.translate(0.66 * s, 0.84 * s);
    c.rotate(_wiggle(9, 0.55) - 0.15);
    final tail = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(0.16 * s, -0.02 * s, 0.17 * s, -0.17 * s);
    c.drawPath(
      tail,
      Paint()
        ..color = _fill(body)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.07 * s
        ..strokeCap = StrokeCap.round,
    );
    c.drawPath(tail, _stroke);
    c.restore();
    // 身子
    final torso = Path()
      ..moveTo(o(0.38, 0.55).dx, o(0.38, 0.55).dy)
      ..cubicTo(0.26 * s, 0.66 * s, 0.25 * s, 0.94 * s, 0.36 * s, 0.95 * s)
      ..lineTo(0.64 * s, 0.95 * s)
      ..cubicTo(0.75 * s, 0.94 * s, 0.74 * s, 0.66 * s, 0.62 * s, 0.55 * s)
      ..close();
    _fillStroke(c, torso, body);
    // 前腿
    for (final x in [0.42, 0.53]) {
      final leg = RRect.fromRectAndRadius(
        Rect.fromLTWH(x * s, 0.76 * s, 0.07 * s, 0.19 * s),
        Radius.circular(0.035 * s),
      );
      c
        ..drawRRect(leg, _paint(body))
        ..drawRRect(leg, _stroke);
    }
    // 头：绕脖子摇
    c.save();
    c.translate(0.5 * s, 0.56 * s);
    c.rotate(_wiggle(6, 0.3));
    c.translate(-0.5 * s, -0.56 * s);
    // 耳朵（耷拉，跟着头慢半拍甩）
    final flap = _wiggle(6, 0.25);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.translate((0.5 + side * 0.15) * s, 0.24 * s);
      c.rotate(side * (0.35 + flap * side));
      final e = Rect.fromCenter(
        center: Offset(0, 0.1 * s),
        width: 0.12 * s,
        height: 0.24 * s,
      );
      c
        ..drawOval(e, _paint(ear))
        ..drawOval(e, _stroke);
      c.restore();
    }
    final head = Rect.fromCenter(
      center: o(0.5, 0.36),
      width: 0.36 * s,
      height: 0.33 * s,
    );
    c
      ..drawOval(head, _paint(body))
      ..drawOval(head, _stroke);
    // 嘴套
    final muzzle = Rect.fromCenter(
      center: o(0.5, 0.44),
      width: 0.17 * s,
      height: 0.12 * s,
    );
    c.drawOval(muzzle, _paint(0xFFF6EBD6));
    final dark = Paint()..color = line;
    c
      ..drawCircle(o(0.43, 0.34), 0.022 * s, dark)
      ..drawCircle(o(0.57, 0.34), 0.022 * s, dark)
      ..drawOval(
        Rect.fromCenter(
          center: o(0.5, 0.415),
          width: 0.06 * s,
          height: 0.04 * s,
        ),
        dark,
      );
    c.drawPath(
      Path()
        ..moveTo(0.5 * s, 0.435 * s)
        ..quadraticBezierTo(0.47 * s, 0.475 * s, 0.445 * s, 0.455 * s)
        ..moveTo(0.5 * s, 0.435 * s)
        ..quadraticBezierTo(0.53 * s, 0.475 * s, 0.555 * s, 0.455 * s),
      _stroke,
    );
    c.restore();
  }

  // ---------------- 小猫：坐着，眨眼、甩尾巴、动耳朵 ----------------

  void _cat(Canvas c, double s) {
    Offset o(double x, double y) => Offset(x * s, y * s);
    const fur = 0xFFCFC8BE, inner = 0xFFE9B9B3;
    // 尾巴：从身后绕到前面，甩一甩
    c.save();
    c.translate(0.64 * s, 0.92 * s);
    c.rotate(_wiggle(4, 0.45));
    final tail = Path()
      ..moveTo(0, 0)
      ..cubicTo(0.2 * s, 0.02 * s, 0.24 * s, -0.12 * s, 0.2 * s, -0.3 * s);
    c.drawPath(
      tail,
      Paint()
        ..color = _fill(fur)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.06 * s
        ..strokeCap = StrokeCap.round,
    );
    c.drawPath(tail, _stroke);
    c.restore();
    // 身子
    final torso = Path()
      ..moveTo(0.4 * s, 0.56 * s)
      ..cubicTo(0.28 * s, 0.7 * s, 0.28 * s, 0.95 * s, 0.38 * s, 0.95 * s)
      ..lineTo(0.62 * s, 0.95 * s)
      ..cubicTo(0.72 * s, 0.95 * s, 0.72 * s, 0.7 * s, 0.6 * s, 0.56 * s)
      ..close();
    _fillStroke(c, torso, fur);
    c.drawLine(o(0.47, 0.8), o(0.47, 0.95), _stroke);
    c.drawLine(o(0.53, 0.8), o(0.53, 0.95), _stroke);
    // 耳朵（右耳动一下）
    final twitch = t > 0.35 && t < 0.55
        ? sin((t - 0.35) / 0.2 * pi) * 0.3
        : 0.0;
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.translate((0.5 + side * 0.11) * s, 0.27 * s);
      c.rotate(side * 0.25 + (side > 0 ? twitch : 0));
      final ear = Path()
        ..moveTo(-0.075 * s, 0.03 * s)
        ..lineTo(0, -0.13 * s)
        ..lineTo(0.075 * s, 0.03 * s)
        ..close();
      _fillStroke(c, ear, fur);
      final earIn = Path()
        ..moveTo(-0.035 * s, 0.01 * s)
        ..lineTo(0, -0.07 * s)
        ..lineTo(0.035 * s, 0.01 * s)
        ..close();
      c.drawPath(earIn, _paint(inner));
      c.restore();
    }
    // 头
    final head = Rect.fromCenter(
      center: o(0.5, 0.39),
      width: 0.36 * s,
      height: 0.3 * s,
    );
    c
      ..drawOval(head, _paint(fur))
      ..drawOval(head, _stroke);
    // 眼睛：眨两下
    final blink = (t > 0.12 && t < 0.22) || (t > 0.62 && t < 0.72)
        ? true
        : false;
    final eye = Paint()..color = line;
    for (final x in [0.43, 0.57]) {
      if (blink) {
        c.drawLine(o(x - 0.025, 0.375), o(x + 0.025, 0.375), _stroke);
      } else {
        c.drawOval(
          Rect.fromCenter(
            center: o(x, 0.375),
            width: 0.035 * s,
            height: 0.05 * s,
          ),
          eye,
        );
      }
    }
    // 鼻子、嘴、胡子
    c.drawPath(
      Path()
        ..moveTo(0.485 * s, 0.425 * s)
        ..lineTo(0.515 * s, 0.425 * s)
        ..lineTo(0.5 * s, 0.445 * s)
        ..close(),
      _paint(inner),
    );
    final whisker = Paint()
      ..color = line.withValues(alpha: line.a * 0.6)
      ..strokeWidth = 0.8
      ..strokeCap = StrokeCap.round;
    for (final side in [-1.0, 1.0]) {
      for (final dy in [-0.012, 0.012]) {
        c.drawLine(
          o(0.5 + side * 0.07, 0.44 + dy),
          o(0.5 + side * 0.2, 0.43 + dy * 2.5),
          whisker,
        );
      }
    }
  }

  // ---------------- 小鸟：站在树枝上，跳两下、歪头 ----------------

  void _bird(Canvas c, double s) {
    Offset o(double x, double y) => Offset(x * s, y * s);
    const feather = 0xFF9FB8C8, belly = 0xFFF3E6CC, beak = 0xFFE1A43C;
    // 树枝
    final branch = Paint()
      ..color = _fill(0xFF9A8266)
      ..strokeWidth = 0.035 * s
      ..strokeCap = StrokeCap.round;
    c
      ..drawLine(o(0.04, 0.88), o(0.96, 0.82), branch)
      ..drawLine(o(0.78, 0.83), o(0.9, 0.72), branch);
    final leaf = Path()
      ..moveTo(0.9 * s, 0.72 * s)
      ..quadraticBezierTo(0.99 * s, 0.66 * s, 0.97 * s, 0.6 * s)
      ..quadraticBezierTo(0.88 * s, 0.63 * s, 0.9 * s, 0.72 * s);
    c.drawPath(leaf, _paint(0xFF9DB89A));
    // 跳：两下
    final hop = -(sin(t * pi * 2).abs()) * 0.1 * s;
    c.save();
    c.translate(0, hop);
    // 脚
    c
      ..drawLine(o(0.46, 0.76), o(0.45, 0.86), _stroke)
      ..drawLine(o(0.54, 0.76), o(0.55, 0.855), _stroke);
    // 尾巴
    final tail = Path()
      ..moveTo(0.32 * s, 0.6 * s)
      ..lineTo(0.12 * s, 0.52 * s)
      ..lineTo(0.16 * s, 0.68 * s)
      ..close();
    _fillStroke(c, tail, feather);
    // 身子
    final body = Rect.fromCenter(
      center: o(0.48, 0.63),
      width: 0.42 * s,
      height: 0.32 * s,
    );
    c.drawOval(body, _paint(feather));
    c.drawOval(
      Rect.fromCenter(center: o(0.53, 0.68), width: 0.26 * s, height: 0.2 * s),
      _paint(belly),
    );
    c.drawOval(body, _stroke);
    // 翅膀：跳的时候扇一下
    c.save();
    c.translate(0.42 * s, 0.6 * s);
    c.rotate(-0.25 - sin(t * pi * 4).abs() * 0.5 * (t > 0 ? 1 : 0));
    final wing = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(-0.06 * s, 0.1 * s, -0.16 * s, 0.07 * s)
      ..quadraticBezierTo(-0.08 * s, -0.02 * s, 0, 0);
    _fillStroke(c, wing, 0xFF86A2B5);
    c.restore();
    // 头：歪一歪
    c.save();
    c.translate(0.64 * s, 0.46 * s);
    c.rotate(_wiggle(3, 0.35));
    final head = Rect.fromCenter(
      center: Offset.zero,
      width: 0.24 * s,
      height: 0.23 * s,
    );
    c
      ..drawOval(head, _paint(feather))
      ..drawOval(head, _stroke);
    c.drawPath(
      Path()
        ..moveTo(0.1 * s, -0.025 * s)
        ..lineTo(0.2 * s, 0.005 * s)
        ..lineTo(0.1 * s, 0.03 * s)
        ..close(),
      _paint(beak),
    );
    c.drawCircle(Offset(0.035 * s, -0.02 * s), 0.02 * s, Paint()..color = line);
    c.restore();
    c.restore();
  }

  // ---------------- 兔子：抖耳朵、动鼻子、轻轻一跳 ----------------

  void _rabbit(Canvas c, double s) {
    Offset o(double x, double y) => Offset(x * s, y * s);
    const fur = 0xFFF4EEE6, inner = 0xFFEFB8B8;
    final hop = -(sin(t * pi).abs()) * 0.05 * s * (t > 0.6 ? 1 : 0);
    c.save();
    c.translate(0, hop);
    // 身子
    final body = Rect.fromCenter(
      center: o(0.5, 0.76),
      width: 0.44 * s,
      height: 0.36 * s,
    );
    c
      ..drawOval(body, _paint(fur))
      ..drawOval(body, _stroke);
    // 小尾巴
    c
      ..drawCircle(o(0.73, 0.86), 0.05 * s, _paint(fur))
      ..drawCircle(o(0.73, 0.86), 0.05 * s, _stroke);
    // 耳朵：右耳折一下再弹回
    final fold = t > 0.05 && t < 0.5 ? sin((t - 0.05) / 0.45 * pi) * 0.7 : 0.0;
    final shake = _wiggle(8, 0.12);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.translate((0.5 + side * 0.06) * s, 0.36 * s);
      c.rotate(side * 0.15 + (side > 0 ? fold : shake));
      final ear = Rect.fromCenter(
        center: Offset(0, -0.15 * s),
        width: 0.1 * s,
        height: 0.3 * s,
      );
      c
        ..drawOval(ear, _paint(fur))
        ..drawOval(
          Rect.fromCenter(
            center: Offset(0, -0.14 * s),
            width: 0.045 * s,
            height: 0.22 * s,
          ),
          _paint(inner),
        )
        ..drawOval(ear, _stroke);
      c.restore();
    }
    // 头
    final head = Rect.fromCenter(
      center: o(0.5, 0.47),
      width: 0.32 * s,
      height: 0.28 * s,
    );
    c
      ..drawOval(head, _paint(fur))
      ..drawOval(head, _stroke);
    final eye = Paint()..color = line;
    c
      ..drawCircle(o(0.44, 0.455), 0.02 * s, eye)
      ..drawCircle(o(0.56, 0.455), 0.02 * s, eye);
    // 鼻子动一动
    final sniff = sin(t * pi * 10) * 0.008 * s * (1 - t);
    c.drawOval(
      Rect.fromCenter(
        center: o(0.5, 0.51).translate(0, sniff),
        width: 0.04 * s,
        height: 0.028 * s,
      ),
      _paint(inner),
    );
    c.drawPath(
      Path()
        ..moveTo(0.5 * s, 0.525 * s + sniff)
        ..quadraticBezierTo(0.48 * s, 0.55 * s, 0.465 * s, 0.54 * s)
        ..moveTo(0.5 * s, 0.525 * s + sniff)
        ..quadraticBezierTo(0.52 * s, 0.55 * s, 0.535 * s, 0.54 * s),
      _stroke,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(PetPainter old) =>
      old.pet != pet || old.t != t || old.line != line || old.dark != dark;
}
