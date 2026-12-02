import 'package:flutter/material.dart' hide Card, Table;

import '../core/cards.dart';
import 'theme.dart';

/// A playing card. Face-up shows rank and suit. Face-down shows a patterned back.
class PlayingCard extends StatelessWidget {
  const PlayingCard({super.key, this.card, this.width = 46, this.highlight = false});
  final Card? card;
  final double width;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final height = width * 1.42;
    final c = card;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: c == null ? const Color(0xFF2B4BA6) : Colors.white,
        borderRadius: BorderRadius.circular(width * 0.16),
        border: Border.all(color: highlight ? TpColors.gold : const Color(0xFFCAB07E), width: highlight ? 2.5 : 1),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 3))],
        gradient: c == null
            ? const LinearGradient(colors: [Color(0xFF3C63C8), Color(0xFF1B2F74)], begin: Alignment.topLeft, end: Alignment.bottomRight)
            : null,
      ),
      child: c == null
          ? Center(child: Icon(Icons.diamond_outlined, color: Colors.white24, size: width * 0.5))
          : _face(c, width),
    );
  }

  Widget _face(Card c, double w) {
    final red = c.suit == 1 || c.suit == 2;
    final color = red ? TpColors.cardRed : TpColors.cardBlack;
    final rank = switch (c.rank) { 11 => 'J', 12 => 'Q', 13 => 'K', 14 => 'A', _ => '${c.rank}' };
    const suits = ['♠', '♥', '♦', '♣'];
    return Padding(
      padding: EdgeInsets.all(w * 0.08),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rank, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: w * 0.42, height: 1)),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(suits[c.suit], style: TextStyle(color: color, fontSize: w * 0.46, height: 1)),
          ),
        ],
      ),
    );
  }
}

/// Round avatar with initials on a colour generated from the name.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.size, this.glow = false});
  final String name;
  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final hue = (name.codeUnits.fold<int>(0, (h, c) => (h * 31 + c) & 0x7fffffff) % 360).toDouble();
    final color = HSVColor.fromAHSV(1, hue, 0.55, 0.78).toColor();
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
        gradient: RadialGradient(colors: [color, Color.lerp(color, Colors.black, 0.35)!]),
        border: Border.all(color: glow ? TpColors.gold : TpColors.goldDark, width: glow ? 3 : 2),
        boxShadow: [if (glow) BoxShadow(color: TpColors.gold.withValues(alpha: 0.6), blurRadius: 14, spreadRadius: 2)],
      ),
      child: Text(initials, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * 0.36)),
    );
  }
}
