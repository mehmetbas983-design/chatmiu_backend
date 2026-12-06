import 'package:material_ui/material_ui.dart';

class ChatmiuCoinIcon extends StatelessWidget {
  const ChatmiuCoinIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: const _CoinPainter(),
  );
}

class _CoinPainter extends CustomPainter {
  const _CoinPainter();

  static final _gold = const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFEAA3), Color(0xFFAF620E), Color(0xFFFFD470)],
    stops: [0, .65, 1],
  ).createShader(const Rect.fromLTWH(0, 0, 24, 24));

  static final _letter = Path()
    ..moveTo(16.3, 8.8)
    ..cubicTo(13.9, 6, 8.1, 7.3, 8.1, 11.9)
    ..cubicTo(8.1, 16.5, 13.9, 17.8, 16.3, 14.9);

  static final _tail = Path()
    ..moveTo(8.8, 13.3)
    ..lineTo(7.1, 17.5)
    ..lineTo(11.8, 15.8)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint();
    const center = Offset(12, 12);
    canvas.drawCircle(center, 11.5, paint..color = const Color(0xFFFFD273));
    canvas.drawCircle(center, 10.3, paint..shader = _gold);
    paint.shader = null;
    paint.color = const Color(0xFFFFF5D6);
    canvas.drawPath(_tail, paint);
    for (final x in [11.5, 13.8, 16.1]) {
      canvas.drawCircle(Offset(x, 11.9), .65, paint);
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.35;
    canvas.drawPath(_letter, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CoinPainter oldDelegate) => false;
}
