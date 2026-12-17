import 'package:material_ui/material_ui.dart';

import '../theme/momo_colors.dart';

class Hairline extends StatelessWidget {
  const Hairline({
    super.key,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  });

  final Color? color;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Container(
      height: 1 / dpr,
      margin: EdgeInsets.only(left: indent, right: endIndent),
      color: color ?? p.outline,
    );
  }
}

class DottedUnderline extends StatelessWidget {
  const DottedUnderline({
    super.key,
    this.color,
    this.height = 2,
    this.dashWidth = 3,
    this.dashGap = 2.5,
  });

  final Color? color;
  final double height;
  final double dashWidth;
  final double dashGap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _DottedLinePainter(
          color: color ?? p.primary,
          dashWidth: dashWidth,
          dashGap: dashGap,
        ),
      ),
    );
  }
}

class _DottedLinePainter extends CustomPainter {
  const _DottedLinePainter({
    required this.color,
    required this.dashWidth,
    required this.dashGap,
  });

  final Color color;
  final double dashWidth;
  final double dashGap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + dashWidth).clamp(0, size.width), y),
        paint,
      );
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DottedLinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashGap != dashGap;
  }
}
