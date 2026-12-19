import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'playing_card.dart' show cardAspect;

/// Where a player sits on the oval. Opponents fill these clockwise from you, depending on how many there are.
enum SeatPos { human, middleLeft, topLeft, topCentre, topRight, middleRight }

/// Every table position is derived from the real available size, so the layout fits any landscape phone,
/// tablet or ultra-wide screen. Sizes use a unit [u] that is limited by both height and width, so a
/// very wide screen does not spread the seats apart and a tall screen does not push them off the edges.
///
/// Seat slots, clockwise from the human player: human (bottom centre), middle-left, top-left, top-right, middle-right.
class TableMetrics {
  TableMetrics(this.size) : h = size.height, w = size.width;

  final Size size;
  final double w;
  final double h;

  /// Base unit for every size on the table.
  double get u => h < w * 0.56 ? h : w * 0.56;

  // ---- regions -------------------------------------------------------------

  /// Thin top bar with Back, the title and the help / settings buttons.
  double get topBarHeight => h * 0.11;
  Rect get topBar => Rect.fromLTWH(0, 0, w, topBarHeight);

  /// The oval felt, between the top bar and the action bar.
  Rect get table => Rect.fromLTRB(w * 0.035, h * 0.1, w * 0.965, h * 0.865);

  /// Bottom action bar.
  double get actionBarHeight => h * 0.15;
  Rect get actionBar => Rect.fromLTRB(w * 0.02, h - actionBarHeight - h * 0.012, w * 0.98, h - h * 0.012);

  /// Height of one action button, kept above the 44 logical pixel touch target on common phones.
  double get buttonHeight => actionBarHeight * 0.82;

  // ---- centre --------------------------------------------------------------

  Offset get potCentre => Offset(w * 0.5, h * 0.45);
  Rect get potArea => Rect.fromCenter(center: potCentre, width: u * 0.56, height: u * 0.2);

  /// The status pill ("Your turn") sits above the pot, between the top bar and the pot.
  Rect get statusPill => Rect.fromCenter(center: Offset(w * 0.5, topBarHeight + u * 0.12), width: u * 0.5, height: u * 0.085);

  // ---- cards and avatars ---------------------------------------------------

  double get opponentCardWidth => u * 0.09;
  double get humanCardWidth => u * 0.17;
  double get opponentAvatar => u * 0.11;
  double get humanAvatar => u * 0.13;

  /// Cards are fanned: each overlaps the previous one by 40% of its width, so three cards take 2.1 widths.
  double fannedWidth(double cardWidth) => cardWidth * (1 + 2 * 0.6);

  // ---- seats ---------------------------------------------------------------

  /// Text sizes inside a seat. All derive from the unit, so text and avatars scale together on every screen.
  double get seatNameSize => u * 0.04;
  double get seatChipsSize => u * 0.034;
  double get seatBadgeSize => u * 0.028;
  double get seatGap => u * 0.012;

  /// Opponent block: avatar, name, chips, status badge and three cards, with a little slack for line heights.
  double get opponentBlockHeight {
    final text = seatNameSize * 1.5 + seatChipsSize * 1.5 + seatBadgeSize * 2.3;
    return (opponentAvatar + seatGap * 2 + text + opponentCardWidth * cardAspect) * 1.03;
  }

  /// Width of an opponent block, set by its fanned cards plus a small margin.
  double get opponentBlockWidth => fannedWidth(opponentCardWidth) + u * 0.02;

  double get _halfOpponentWidth => opponentBlockWidth / 2;

  /// Clamps a centre x so the block stays fully on screen.
  double _clampX(double x) {
    final lo = _halfOpponentWidth + w * 0.01;
    final hi = w - _halfOpponentWidth - w * 0.01;
    return x.clamp(lo, hi);
  }

  Rect _opponentRect(double cx, double cy) {
    final hw = _halfOpponentWidth;
    final hh = opponentBlockHeight / 2;
    return Rect.fromLTRB(cx - hw, cy - hh, cx + hw, cy + hh);
  }

  /// Top-left opponent: just under the top bar.
  Rect get topLeftSeat => _opponentRect(_clampX(w * 0.22), topBarHeight + u * 0.01 + opponentBlockHeight / 2);

  /// Top-right opponent.
  Rect get topRightSeat => _opponentRect(_clampX(w * 0.78), topBarHeight + u * 0.01 + opponentBlockHeight / 2);

  /// Middle-left opponent.
  Rect get middleLeftSeat => _opponentRect(_clampX(w * 0.07), h * 0.5);

  /// Middle-right opponent.
  Rect get middleRightSeat => _opponentRect(w - _clampX(w * 0.07), h * 0.5);

  /// Your cards, centred at the bottom, above the action bar.
  double get humanCardTop => actionBar.top - u * 0.02 - humanCardWidth * cardAspect;
  Rect get humanCards {
    final width = fannedWidth(humanCardWidth);
    return Rect.fromLTWH(w / 2 - width / 2, humanCardTop, width, humanCardWidth * cardAspect);
  }

  /// Your avatar, name, chips and status: a compact block just left of your cards, vertically centred on them.
  /// Compact on purpose: short phones have little room above the cards.
  double get humanInfoHeight => u * 0.245;
  Rect get humanInfo {
    final cards = humanCards;
    final width = u * 0.38;
    final left = cards.left - width - u * 0.012;
    final top = cards.top + (cards.height - humanInfoHeight) / 2;
    return Rect.fromLTWH(left, top, width, humanInfoHeight);
  }

  /// Your seat for overlap checks: the info block and the cards together.
  Rect get humanSeat => Rect.fromLTRB(humanInfo.left, humanCards.top, humanCards.right, humanCards.bottom);

  /// Opponent positions, clockwise from you, for 1 to 4 bots. Every layout is symmetric about the centre line.
  static List<SeatPos> opponentPositions(int bots) => switch (bots) {
    1 => const [SeatPos.topCentre],
    2 => const [SeatPos.topLeft, SeatPos.topRight],
    3 => const [SeatPos.middleLeft, SeatPos.topCentre, SeatPos.middleRight],
    4 => const [SeatPos.middleLeft, SeatPos.topLeft, SeatPos.topRight, SeatPos.middleRight],
    _ => throw ArgumentError('bots must be 1..4'),
  };

  /// Opposite you, at the top: a compact sideways block (avatar and details, cards beside them) so it clears the pot.
  double get topCentreHeight {
    final text = seatNameSize * 1.5 + seatChipsSize * 1.5 + seatBadgeSize * 2.3;
    final tallest = [opponentAvatar, text, opponentCardWidth * cardAspect].reduce((a, b) => a > b ? a : b);
    return tallest * 1.05;
  }

  double get topCentreWidth => opponentAvatar * 1.25 + u * 0.3 + seatGap * 2 + fannedWidth(opponentCardWidth);

  Rect get topCentreSeat =>
      Rect.fromCenter(center: Offset(w / 2, topBarHeight + u * 0.01 + topCentreHeight / 2), width: topCentreWidth, height: topCentreHeight);

  /// With someone sitting top centre, the status pill moves up into the free middle of the top bar.
  Rect statusPillFor(int bots) => opponentPositions(bots).contains(SeatPos.topCentre)
      ? Rect.fromCenter(center: Offset(w * 0.5, topBarHeight * 0.5), width: u * 0.5, height: topBarHeight * 0.7)
      : statusPill;

  Rect seatRectAt(SeatPos p) => switch (p) {
    SeatPos.human => humanSeat,
    SeatPos.middleLeft => middleLeftSeat,
    SeatPos.topLeft => topLeftSeat,
    SeatPos.topCentre => topCentreSeat,
    SeatPos.topRight => topRightSeat,
    SeatPos.middleRight => middleRightSeat,
  };

  /// Where a position's chips leave from: the opponent's avatar, or your cards for your own chips.
  Offset seatPointAt(SeatPos p) {
    if (p == SeatPos.human) return humanCards.center;
    final r = seatRectAt(p);
    if (p == SeatPos.topCentre) return Offset(r.left + opponentAvatar * 0.625, r.center.dy);
    return Offset(r.center.dx, r.top + opponentAvatar / 2);
  }

  /// Every seat slot in order: human, middle-left, top-left, top-right, middle-right.
  List<Rect> get seatRects => [humanSeat, middleLeftSeat, topLeftSeat, topRightSeat, middleRightSeat];

  /// Where a slot's chips leave from: the opponent's avatar, or your cards for your own chips.
  Offset seatCentre(int slot) {
    if (slot == 0) return humanCards.center;
    final r = seatRects[slot];
    return Offset(r.center.dx, r.top + opponentAvatar / 2);
  }
}

/// The table hall picture (assets/images/table_hall.jpg) and where its wooden table sits inside it.
class HallImage {
  static const asset = 'assets/images/table_hall.jpg';
  static const size = Size(1344, 756);

  /// Outer edge of the table's wooden rail, in image pixels.
  static const railRect = Rect.fromLTRB(85, 222, 1262, 700);

  /// The card shoe on the far side of the table, in image pixels. Cards are dealt from here.
  static const shoe = Offset(800, 266);

  /// Where the card shoe appears on screen.
  static Offset shoeOnScreen(Size screen, Rect table) {
    final r = placement(screen, table);
    return Offset(r.left + shoe.dx * r.width / size.width, r.top + shoe.dy * r.height / size.height);
  }

  /// Where to draw the picture so its table lines up with [table] on a [screen], while the picture still covers
  /// the whole screen (no empty bands on very wide or very tall screens).
  static Rect placement(Size screen, Rect table) {
    final cover = math.max(screen.width / size.width, screen.height / size.height);
    final fit = table.width / railRect.width;
    final s = math.max(cover, fit);
    final w = size.width * s;
    final h = size.height * s;
    final left = (table.center.dx - railRect.center.dx * s).clamp(screen.width - w, 0.0);
    final top = (table.center.dy - railRect.center.dy * s).clamp(screen.height - h, 0.0);
    return Rect.fromLTWH(left, top, w, h);
  }
}
