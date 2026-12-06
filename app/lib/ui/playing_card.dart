import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Card;
import 'package:flutter/services.dart';

import '../core/cards.dart';

/// Playing-card proportions (2.5 x 3.5 inches). Every card is built at a given width and height = width * 1.4.
const double cardAspect = 1.4;

/// Rank label printed on the card: 2..10, then J, Q, K, A.
String rankLabel(int rank) => switch (rank) {
  11 => 'J',
  12 => 'Q',
  13 => 'K',
  14 => 'A',
  _ => '$rank',
};

/// Suit names in the order used by the core: 0=spades, 1=hearts, 2=diamonds, 3=clubs.
const List<String> suitNames = ['spades', 'hearts', 'diamonds', 'clubs'];

/// Hearts and diamonds are red; clubs and spades are black.
bool isRedSuit(int suit) => suit == 1 || suit == 2;

Color suitInk(int suit) => isRedSuit(suit) ? const Color(0xFFC8102E) : const Color(0xFF1B1B24);

/// Vector suit shapes drawn inside a unit square (x and y in 0..1). Drawn as paths so they never depend on fonts.
Path suitPath(int suit) {
  switch (suit) {
    case 0: // spade
      return Path()
        ..moveTo(0.5, 0)
        ..cubicTo(0.5, 0, 0, 0.45, 0, 0.65)
        ..cubicTo(0, 0.85, 0.2, 0.95, 0.32, 0.82)
        ..cubicTo(0.3, 0.92, 0.25, 0.97, 0.2, 1)
        ..lineTo(0.8, 1)
        ..cubicTo(0.75, 0.97, 0.7, 0.92, 0.68, 0.82)
        ..cubicTo(0.8, 0.95, 1, 0.85, 1, 0.65)
        ..cubicTo(1, 0.45, 0.5, 0, 0.5, 0)
        ..close();
    case 1: // heart
      return Path()
        ..moveTo(0.5, 0.3)
        ..cubicTo(0.5, 0.2, 0.42, 0, 0.25, 0)
        ..cubicTo(0.08, 0, 0, 0.15, 0, 0.33)
        ..cubicTo(0, 0.6, 0.5, 0.9, 0.5, 1)
        ..cubicTo(0.5, 0.9, 1, 0.6, 1, 0.33)
        ..cubicTo(1, 0.15, 0.92, 0, 0.75, 0)
        ..cubicTo(0.58, 0, 0.5, 0.2, 0.5, 0.3)
        ..close();
    case 2: // diamond
      return Path()
        ..moveTo(0.5, 0)
        ..lineTo(0.95, 0.5)
        ..lineTo(0.5, 1)
        ..lineTo(0.05, 0.5)
        ..close();
    default: // club: three lobes and a stem
      final p = Path();
      p.addOval(Rect.fromCircle(center: const Offset(0.5, 0.28), radius: 0.24));
      p.addOval(Rect.fromCircle(center: const Offset(0.26, 0.6), radius: 0.24));
      p.addOval(Rect.fromCircle(center: const Offset(0.74, 0.6), radius: 0.24));
      p.moveTo(0.42, 0.55);
      p.lineTo(0.58, 0.55);
      p.lineTo(0.72, 1);
      p.lineTo(0.28, 1);
      p.close();
      return p;
  }
}

/// Paints one suit symbol into [rect].
void paintSuit(Canvas canvas, Rect rect, int suit, Color color) {
  final path = suitPath(suit);
  final m = Matrix4.identity()
    ..translateByDouble(rect.left, rect.top, 0, 1)
    ..scaleByDouble(rect.width, rect.height, 1, 1);
  canvas.drawPath(path.transform(m.storage), Paint()..color = color);
}

/// Pip positions (0..1 inside the pip area) for number cards 2..10.
List<Offset> pipLayout(int rank) {
  const l = 0.25, c = 0.5, r = 0.75;
  switch (rank) {
    case 2:
      return [const Offset(c, 0.12), const Offset(c, 0.88)];
    case 3:
      return [const Offset(c, 0.12), const Offset(c, 0.5), const Offset(c, 0.88)];
    case 4:
      return [const Offset(l, 0.12), const Offset(r, 0.12), const Offset(l, 0.88), const Offset(r, 0.88)];
    case 5:
      return [const Offset(l, 0.12), const Offset(r, 0.12), const Offset(c, 0.5), const Offset(l, 0.88), const Offset(r, 0.88)];
    case 6:
      return [const Offset(l, 0.12), const Offset(r, 0.12), const Offset(l, 0.5), const Offset(r, 0.5), const Offset(l, 0.88), const Offset(r, 0.88)];
    case 7:
      return [
        const Offset(l, 0.12),
        const Offset(r, 0.12),
        const Offset(c, 0.31),
        const Offset(l, 0.5),
        const Offset(r, 0.5),
        const Offset(l, 0.88),
        const Offset(r, 0.88),
      ];
    case 8:
      return [
        const Offset(l, 0.12),
        const Offset(r, 0.12),
        const Offset(c, 0.31),
        const Offset(l, 0.5),
        const Offset(r, 0.5),
        const Offset(c, 0.69),
        const Offset(l, 0.88),
        const Offset(r, 0.88),
      ];
    case 9:
      return [
        const Offset(l, 0.1),
        const Offset(r, 0.1),
        const Offset(l, 0.36),
        const Offset(r, 0.36),
        const Offset(c, 0.5),
        const Offset(l, 0.64),
        const Offset(r, 0.64),
        const Offset(l, 0.9),
        const Offset(r, 0.9),
      ];
    default: // 10
      return [
        const Offset(l, 0.08),
        const Offset(r, 0.08),
        const Offset(c, 0.2),
        const Offset(l, 0.3),
        const Offset(r, 0.3),
        const Offset(l, 0.7),
        const Offset(r, 0.7),
        const Offset(c, 0.8),
        const Offset(l, 0.92),
        const Offset(r, 0.92),
      ];
  }
}

/// Draws a face-up card: ivory body, rank and suit in both corners, pips or a large centre symbol.
class _FacePainter extends CustomPainter {
  _FacePainter(this.card);
  final Card card;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.09));
    final ink = suitInk(card.suit);

    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFDF8), Color(0xFFF6EEDC)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      body.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..color = const Color(0xFFB9A57E),
    );

    // Corner index: rank over a small suit, top-left; mirrored bottom-right.
    final rankPainter = TextPainter(
      text: TextSpan(
        text: rankLabel(card.rank),
        style: TextStyle(color: ink, fontSize: w * 0.3, fontWeight: FontWeight.w800, height: 1, fontFamily: 'Roboto'),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // The small suit sits clearly below the rank, so the two never overlap.
    final cornerSuit = Rect.fromLTWH(w * 0.1, h * 0.27, w * 0.15, w * 0.15);
    for (final mirrored in [false, true]) {
      canvas.save();
      if (mirrored) {
        canvas.translate(w, h);
        canvas.rotate(math.pi);
      }
      rankPainter.paint(canvas, Offset(w * 0.08, h * 0.03));
      paintSuit(canvas, cornerSuit.translate(-w * 0.012, 0), card.suit, ink);
      canvas.restore();
    }

    // Centre art.
    final inset = w * 0.22;
    final area = Rect.fromLTRB(inset, h * 0.2, w - inset, h * 0.8);
    if (card.rank >= 11 && card.rank <= 13) {
      // Face card: a framed panel with the rank letter and the suit.
      final frame = RRect.fromRectAndRadius(area.inflate(w * 0.02), Radius.circular(w * 0.05));
      canvas.drawRRect(frame, Paint()..color = ink.withValues(alpha: 0.08));
      canvas.drawRRect(
        frame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.01
          ..color = ink.withValues(alpha: 0.45),
      );
      final letter = TextPainter(
        text: TextSpan(
          text: rankLabel(card.rank),
          style: TextStyle(color: ink, fontSize: w * 0.62, fontWeight: FontWeight.w900, height: 1, fontFamily: 'Roboto'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      letter.paint(canvas, Offset(w / 2 - letter.width / 2, h / 2 - letter.height / 2 - h * 0.02));
      paintSuit(canvas, Rect.fromCenter(center: Offset(w / 2, h * 0.7), width: w * 0.2, height: w * 0.2), card.suit, ink);
    } else if (card.rank == 14) {
      // Ace: one large suit.
      paintSuit(canvas, Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * 0.52, height: w * 0.52), card.suit, ink);
    } else {
      // Number card: pips in the centre area.
      final pipArea = Rect.fromLTRB(w * 0.24, h * 0.2, w * 0.76, h * 0.8);
      final pipSize = w * 0.15;
      for (final p in pipLayout(card.rank)) {
        final c = Offset(pipArea.left + pipArea.width * p.dx, pipArea.top + pipArea.height * p.dy);
        paintSuit(canvas, Rect.fromCenter(center: c, width: pipSize, height: pipSize), card.suit, ink);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FacePainter oldDelegate) => oldDelegate.card != card;
}

/// Draws the back of a card: deep blue with a gold frame and a diamond lattice.
class _BackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final body = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.09));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2F57B8), Color(0xFF172A6B)],
        ).createShader(Offset.zero & size),
    );
    final inner = body.deflate(w * 0.08);
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..color = const Color(0xFFE2B95A),
    );
    final lattice = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.012
      ..color = const Color(0x55E2B95A);
    canvas.save();
    canvas.clipRRect(inner);
    final step = w * 0.16;
    for (var x = -h; x < w + h; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + h, h), lattice);
      canvas.drawLine(Offset(x, 0), Offset(x - h, h), lattice);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A playing card at a fixed width. Height is always width * 1.4, so the card is never stretched.
class PlayingCard extends StatelessWidget {
  const PlayingCard({super.key, this.card, required this.width, this.highlight = false});

  /// The card to show. Null shows the back.
  final Card? card;
  final double width;
  final bool highlight;

  static const double _shadowBlur = 6;

  @override
  Widget build(BuildContext context) {
    final height = width * cardAspect;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.09),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: _shadowBlur, offset: const Offset(0, 3)),
          if (highlight) BoxShadow(color: const Color(0xFFFFD166).withValues(alpha: 0.7), blurRadius: 14, spreadRadius: 1),
        ],
      ),
      child: CustomPaint(size: Size(width, height), painter: card == null ? _BackPainter() : _FacePainter(card!)),
    );
  }
}

/// Deals a card in: it slides from [from] (an offset relative to its final place) and grows into view.
class DealIn extends StatefulWidget {
  const DealIn({
    super.key,
    required this.child,
    required this.from,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 420),
    this.spin = 0.9,
  });
  final Widget child;
  final Offset from;
  final Duration delay;
  final Duration duration;

  /// Turns (in radians) the card makes while flying from the dealer.
  final double spin;

  @override
  State<DealIn> createState() => _DealInState();
}

class _DealInState extends State<DealIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  Timer? _start;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.value > 0 || _start != null) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.value = 1;
      return;
    }
    _start = Timer(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        return Opacity(
          opacity: (_c.value * 3).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: widget.from * (1 - t),
            child: Transform.rotate(
              angle: widget.spin * (1 - t),
              child: Transform.scale(scale: 0.55 + 0.45 * t, child: child),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Turns a card over from its back to its face, with a short scale bump for emphasis.
/// [highlight] lifts the card and adds a gold glow (used for winning cards).
class FlipCard extends StatefulWidget {
  const FlipCard({super.key, required this.faceUp, required this.card, required this.width, this.highlight = false});
  final bool faceUp;
  final Card card;
  final double width;
  final bool highlight;

  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: widget.faceUp ? 1 : 0);

  @override
  void didUpdateWidget(covariant FlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.faceUp != oldWidget.faceUp) {
      final instant = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (instant) {
        _c.value = widget.faceUp ? 1 : 0;
      } else if (widget.faceUp) {
        _c.forward();
      } else {
        _c.reverse();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      offset: widget.highlight ? const Offset(0, -0.12) : Offset.zero,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final v = Curves.easeInOut.transform(_c.value);
          final angle = (1 - v) * math.pi;
          final showFace = angle < math.pi / 2;
          // A small lift in the middle of the turn makes the flip read as a physical card.
          final bump = 1 + 0.08 * math.sin(v * math.pi);
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..scaleByDouble(bump, bump, 1, 1)
              ..rotateY(showFace ? angle : math.pi - angle),
            child: PlayingCard(card: showFace ? widget.card : null, width: widget.width, highlight: widget.highlight && showFace),
          );
        },
      ),
    );
  }
}

/// Round avatar with initials on a colour generated from the name.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.size, this.glow = false, this.ring = const Color(0xFFE2B95A)});
  final String name;
  final double size;
  final bool glow;
  final Color ring;

  @override
  Widget build(BuildContext context) {
    final hue = (name.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff) % 360).toDouble();
    final color = HSVColor.fromAHSV(1, hue, 0.5, 0.82).toColor();
    final parts = name.trim().split(RegExp(r'\s+'));
    final initials = parts.length > 1
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : name.substring(0, name.length < 2 ? name.length : 2).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [Color.lerp(color, Colors.white, 0.15)!, color, Color.lerp(color, Colors.black, 0.4)!]),
        border: Border.all(color: glow ? const Color(0xFFFFD166) : ring, width: glow ? size * 0.07 : size * 0.035),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 8, offset: const Offset(0, 3)),
          if (glow) BoxShadow(color: const Color(0xFFFFD166).withValues(alpha: 0.75), blurRadius: size * 0.45, spreadRadius: 1),
        ],
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: size * 0.36,
          shadows: const [Shadow(blurRadius: 2, color: Colors.black54)],
        ),
      ),
    );
  }
}

/// Keeps the game landscape and immersive: called once at start-up and again when the app resumes.
Future<void> lockLandscape() async {
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
}
