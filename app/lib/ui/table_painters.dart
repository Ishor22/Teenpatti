import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Card, Table;

/// The room behind every menu: a burgundy-to-plum gradient, a warm chandelier glow from above,
/// faint gold mandalas in the upper corners and a vignette at the edges.
class RoomPainter extends CustomPainter {
  const RoomPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5A1838), Color(0xFF3A1028), Color(0xFF1C0714)],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -1.1),
          radius: 0.95,
          colors: [const Color(0x55FFB347), const Color(0x00000000)],
        ).createShader(rect),
    );
    final r = size.shortestSide * 0.42;
    drawMandala(canvas, Offset(0, size.height * 0.08), r, const Color(0x1AF5D061));
    drawMandala(canvas, Offset(size.width, size.height * 0.08), r, const Color(0x1AF5D061));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(radius: 1.05, colors: [const Color(0x00000000), const Color(0xAA000000)], stops: const [0.6, 1]).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant RoomPainter oldDelegate) => false;
}

/// A line-art mandala: rings of petals and a dotted circle, drawn with thin strokes.
void drawMandala(Canvas canvas, Offset centre, double radius, Color color) {
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1, radius * 0.008)
    ..color = color;
  for (final ring in const [(0.35, 8), (0.62, 12), (0.9, 16)]) {
    final petalLen = radius * ring.$1 * 0.55;
    for (var i = 0; i < ring.$2; i++) {
      final a = i * 2 * math.pi / ring.$2;
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(a);
      final d = radius * ring.$1;
      canvas.drawOval(Rect.fromCenter(center: Offset(0, -d + petalLen / 2), width: petalLen * 0.45, height: petalLen), stroke);
      canvas.restore();
    }
    canvas.drawCircle(centre, radius * ring.$1, stroke);
  }
  final dot = Paint()..color = color;
  for (var i = 0; i < 36; i++) {
    final a = i * 2 * math.pi / 36;
    canvas.drawCircle(centre + Offset(math.cos(a), math.sin(a)) * radius * 1.02, radius * 0.012, dot);
  }
}

/// The oval table: soft shadow, gold rim with a bevelled gradient, a red felt with a light falloff,
/// a fine inner gold line and a faint highlight. Everything is vector, so it is crisp at any size.
class TablePainter extends CustomPainter {
  TablePainter({required this.rect});

  /// Oval bounds, in this painter's coordinate space.
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    final rimWidth = rect.height * 0.035;

    // Shadow under the table.
    canvas.drawOval(
      rect.shift(Offset(0, rect.height * 0.03)).inflate(rimWidth),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, rect.height * 0.05),
    );

    // Gold rim.
    final rim = rect.inflate(rimWidth);
    canvas.drawOval(
      rim,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF0B8), Color(0xFFD69A2A), Color(0xFF8A5A14), Color(0xFFFFE08A)],
          stops: [0, 0.35, 0.7, 1],
        ).createShader(rim),
    );

    // Red felt with a light falloff from the centre.
    canvas.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.1, -0.2),
          radius: 0.85,
          colors: const [Color(0xFFC62330), Color(0xFF9A1019), Color(0xFF5E0A10)],
          stops: const [0, 0.6, 1],
        ).createShader(rect),
    );

    // Subtle concentric rings, like a printed felt border.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x22FFE08A);
    for (final f in [0.12, 0.22]) {
      canvas.drawOval(rect.deflate(rect.height * f), ring);
    }

    // Fine inner gold line.
    canvas.drawOval(
      rect.deflate(rect.height * 0.07),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, rect.height * 0.006)
        ..color = const Color(0x99FFD166),
    );

    // Highlight on the upper-left of the felt.
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));
    canvas.drawOval(
      Rect.fromLTWH(rect.left - rect.width * 0.05, rect.top - rect.height * 0.25, rect.width * 0.7, rect.height * 0.6),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.06)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, rect.height * 0.12),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TablePainter oldDelegate) => oldDelegate.rect != rect;
}

/// A lightweight confetti burst for a winner. [progress] runs 0..1; the particles are seeded so they repeat.
class ConfettiPainter extends CustomPainter {
  ConfettiPainter({required this.progress, this.count = 46});

  final double progress;
  final int count;

  static const List<Color> _palette = [
    Color(0xFFFFD166),
    Color(0xFFFFF0B8),
    Color(0xFFC62330),
    Color(0xFF2E9E55),
    Color(0xFFFFFFFF),
    Color(0xFF2D6BD9),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(42);
    final origin = Offset(size.width / 2, size.height * 0.45);
    for (var i = 0; i < count; i++) {
      final angle = rnd.nextDouble() * math.pi * 2;
      final speed = size.shortestSide * (0.35 + rnd.nextDouble() * 0.5);
      final spin = rnd.nextDouble() * 10 - 5;
      final color = _palette[i % _palette.length];
      final t = progress;
      final gravity = size.height * 0.9;
      final p = origin + Offset(math.cos(angle) * speed * t, math.sin(angle) * speed * t + gravity * t * t);
      final alpha = (1 - t).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(spin * t);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: size.shortestSide * 0.018, height: size.shortestSide * 0.03),
        Paint()..color = color.withValues(alpha: alpha),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiPainter oldDelegate) => oldDelegate.progress != progress;
}
