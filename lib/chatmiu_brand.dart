import 'package:material_ui/material_ui.dart';

import 'chatmiu_theme.dart';

class ChatmiuLogo extends StatelessWidget {
  const ChatmiuLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: const _ChatmiuLogoPainter(),
  );
}

class _ChatmiuLogoPainter extends CustomPainter {
  const _ChatmiuLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 512, size.height / 512);
    final bubble = Path()
      ..moveTo(170, 376)
      ..cubicTo(121, 348, 92, 302, 92, 248)
      ..cubicTo(92, 162, 161, 96, 256, 96)
      ..cubicTo(352, 96, 424, 161, 424, 248)
      ..cubicTo(424, 337, 355, 403, 248, 396)
      ..lineTo(147, 428)
      ..close();
    canvas.drawPath(
      bubble,
      Paint()..shader = ChatmiuTheme.actionGradient.createShader(
        const Rect.fromLTRB(92, 96, 424, 428),
      ),
    );
    final letter = Path()
      ..moveTo(318, 194)
      ..cubicTo(265, 139, 171, 177, 171, 254)
      ..cubicTo(171, 331, 265, 369, 318, 315);
    canvas.drawPath(
      letter,
      Paint()
        ..color = const Color(0xFFFFFCFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 35
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChatmiuLogoPainter oldDelegate) => false;
}

class ChatmiuSplash extends StatelessWidget {
  const ChatmiuSplash({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ChatmiuTheme.background,
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [Color(0xFF3B2344), ChatmiuTheme.background],
                ),
              ),
              child: ChatmiuLogo(size: 154),
            ),
            const ChatmiuWordmark(),
            const SizedBox(height: 24),
            SizedBox(
              width: 64,
              child: LinearProgressIndicator(
                value: MediaQuery.disableAnimationsOf(context) ? 0.5 : null,
                minHeight: 3,
                borderRadius: BorderRadius.circular(3),
                color: const Color(0xFFE281D8),
                backgroundColor: const Color(0xFF382C40),
                semanticsLabel: 'Chatmiu yükleniyor',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ChatmiuWordmark extends StatelessWidget {
  const ChatmiuWordmark({super.key});

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => const LinearGradient(
        colors: [ChatmiuTheme.text, ChatmiuTheme.text, Color(0xFFC59BFF), Color(0xFFFF89D9)],
        stops: [0, .49, .60, 1],
      ).createShader(bounds),
      child: const Text(
        'Chatmiu',
        style: TextStyle(
          color: Colors.white,
          fontSize: 53,
          fontWeight: FontWeight.w800,
          letterSpacing: -2.8,
          height: 1.05,
        ),
      ),
    ),
  );
}

class ChatmiuNavigationShell extends StatelessWidget {
  const ChatmiuNavigationShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        boxShadow: const [BoxShadow(
          color: Color(0x66100A16), blurRadius: 28, offset: Offset(0, 9),
        )],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(30), child: child),
    ),
  );
}

class ChatmiuSelectedIcon extends StatelessWidget {
  const ChatmiuSelectedIcon({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.center,
    width: 47,
    height: 32,
    decoration: BoxDecoration(
      gradient: ChatmiuTheme.actionGradient,
      borderRadius: BorderRadius.circular(17),
      boxShadow: const [BoxShadow(color: Color(0x44ED32B5), blurRadius: 9)],
    ),
    child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
  );
}

class ChatmiuProfileHeader extends StatelessWidget {
  const ChatmiuProfileHeader({
    super.key, required this.avatar, required this.name, required this.bio, this.details, this.cover, this.onChangeCover,
  });

  final Widget avatar;
  final String name;
  final String bio;
  final Widget? details;
  final ImageProvider<Object>? cover;
  final VoidCallback? onChangeCover;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF51305E), Color(0xFF38263F), ChatmiuTheme.panel],
      ),
      border: Border.all(color: ChatmiuTheme.outline),
      borderRadius: BorderRadius.circular(26),
      boxShadow: const [BoxShadow(
        color: Color(0x55110B17), blurRadius: 18, offset: Offset(0, 8),
      )],
    ),
    child: Stack(
      children: [
        Positioned(
          top: 0, left: 0, right: 0, height: 111,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(0xFF632DA2), Color(0xFF873462), Color(0xFF432748)],
                ),
              ),
              child: cover == null ? null : Image(
                image: cover!, fit: BoxFit.cover,
                color: const Color(0x66321D45), colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        if (onChangeCover != null)
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filledTonal(
              tooltip: 'Kapak fotoğrafını değiştir',
              onPressed: onChangeCover,
              icon: const Icon(Icons.photo_camera_outlined),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 61, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Center(child: DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: ChatmiuTheme.actionGradient,
              boxShadow: [BoxShadow(color: Color(0x44ED32B5), blurRadius: 16)],
            ),
            child: Padding(padding: const EdgeInsets.all(3), child: avatar),
          )),
          const SizedBox(height: 12),
          Text(name, textAlign: TextAlign.center, style: const TextStyle(
            fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.5,
          )),
          if (bio.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(bio, textAlign: TextAlign.center, style: const TextStyle(color: ChatmiuTheme.muted)),
          ],
          if (details != null) ...[
            const SizedBox(height: 8),
            Center(child: details),
          ],
            ],
          ),
        ),
      ],
    ),
  );
}
