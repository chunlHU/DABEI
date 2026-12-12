import 'package:flutter/widgets.dart';

/// 自己画的线条图标：同一个 24×24 网格、同样粗细的线、圆头圆角，放在一排里粗细和大小一致
/// （系统图标库里几个图标的线粗、留白各不一样，并排时看着不齐）。现在用在 AI 对话框的右上角。
enum LineIconKind {
  /// 切换对话：前后两个对话气泡
  chats,

  /// 清空记录：垃圾桶
  clear,

  /// 设置：三条滑杆
  settings,

  /// 关闭：叉
  close,
}

class LineIcon extends StatelessWidget {
  const LineIcon(this.kind, {super.key, required this.color, this.size = 22});

  final LineIconKind kind;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _LineIconPainter(kind, color)),
  );
}

class _LineIconPainter extends CustomPainter {
  _LineIconPainter(this.kind, this.color);

  final LineIconKind kind;
  final Color color;

  /// 线宽（按 24 的网格算）
  static const stroke = 1.6;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas
      ..save()
      ..scale(s);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case LineIconKind.chats:
        _chats(canvas, pen, size / s);
      case LineIconKind.clear:
        _clear(canvas, pen);
      case LineIconKind.settings:
        _settings(canvas, pen);
      case LineIconKind.close:
        canvas
          ..drawLine(const Offset(6.5, 6.5), const Offset(17.5, 17.5), pen)
          ..drawLine(const Offset(17.5, 6.5), const Offset(6.5, 17.5), pen);
    }
    canvas.restore();
  }

  /// 一个气泡：圆角框 + 下边的小尾巴（[tailLeft] 尾巴在左边还是右边）
  static Path _bubble(Rect r, {required bool tailLeft}) {
    const radius = Radius.circular(3.2);
    final box = Path()..addRRect(RRect.fromRectAndRadius(r, radius));
    final x = tailLeft ? r.left + 3.2 : r.right - 3.2;
    final dir = tailLeft ? 1.0 : -1.0;
    final tail = Path()
      ..moveTo(x, r.bottom - 0.5)
      ..lineTo(x - dir * 0.6, r.bottom + 3)
      ..lineTo(x + dir * 3.2, r.bottom - 0.5)
      ..close();
    return Path.combine(PathOperation.union, box, tail);
  }

  void _chats(Canvas canvas, Paint pen, Size grid) {
    final front = _bubble(
      const Rect.fromLTRB(2.8, 4, 15.6, 13.4),
      tailLeft: true,
    );
    final back = _bubble(
      const Rect.fromLTRB(8.4, 9.2, 21.2, 18),
      tailLeft: false,
    );
    // 后面的气泡被前面的挡住的那段线不画：先画后面的，再把前面气泡里面擦掉
    canvas.saveLayer(Offset.zero & grid, Paint());
    canvas.drawPath(back, pen);
    canvas.drawPath(
      front,
      Paint()
        ..blendMode = BlendMode.clear
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      front,
      Paint()
        ..blendMode = BlendMode.clear
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 2.4,
    );
    canvas
      ..drawPath(front, pen)
      ..restore();
  }

  void _clear(Canvas canvas, Paint pen) {
    canvas
      // 盖子和提手
      ..drawLine(const Offset(4, 6.6), const Offset(20, 6.6), pen)
      ..drawPath(
        Path()
          ..moveTo(9.4, 6.6)
          ..lineTo(9.4, 4.6)
          ..quadraticBezierTo(9.4, 3.8, 10.2, 3.8)
          ..lineTo(13.8, 3.8)
          ..quadraticBezierTo(14.6, 3.8, 14.6, 4.6)
          ..lineTo(14.6, 6.6),
        pen,
      )
      // 桶身：上宽下窄
      ..drawPath(
        Path()
          ..moveTo(6.2, 6.6)
          ..lineTo(7.1, 18.6)
          ..quadraticBezierTo(7.2, 20.2, 8.8, 20.2)
          ..lineTo(15.2, 20.2)
          ..quadraticBezierTo(16.8, 20.2, 16.9, 18.6)
          ..lineTo(17.8, 6.6),
        pen,
      )
      ..drawLine(const Offset(10.2, 10.4), const Offset(10.2, 16.4), pen)
      ..drawLine(const Offset(13.8, 10.4), const Offset(13.8, 16.4), pen);
  }

  void _settings(Canvas canvas, Paint pen) {
    // 三条滑杆，旋钮在不同位置；线在旋钮处断开
    const knob = 2.1;
    for (final (y, x) in const [(6.5, 15.0), (12.0, 8.5), (17.5, 13.0)]) {
      canvas
        ..drawLine(Offset(3.5, y), Offset(x - knob, y), pen)
        ..drawCircle(Offset(x, y), knob, pen)
        ..drawLine(Offset(x + knob, y), Offset(20.5, y), pen);
    }
  }

  @override
  bool shouldRepaint(_LineIconPainter old) =>
      old.kind != kind || old.color != color;
}
