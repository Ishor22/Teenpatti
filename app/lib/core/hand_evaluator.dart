import 'cards.dart';

/// Hand categories, higher is stronger.
enum HandCategory { highCard, pair, colour, sequence, pureSequence, trail }

extension HandCategoryName on HandCategory {
  String get label => switch (this) {
        HandCategory.trail => 'Trail',
        HandCategory.pureSequence => 'Pure sequence',
        HandCategory.sequence => 'Sequence',
        HandCategory.colour => 'Colour',
        HandCategory.pair => 'Pair',
        HandCategory.highCard => 'High card',
      };
}

class HandValue {
  const HandValue(this.category, this.tiebreak);
  final HandCategory category;

  /// Ordered tie-break values, most significant first.
  final List<int> tiebreak;
}

/// Teen Patti hand evaluation. Matches the server and C# rules exactly.
HandValue evaluateHand(List<Card> cards) {
  if (cards.length != 3) {
    throw ArgumentError('A Teen Patti hand must have exactly 3 cards, got ${cards.length}');
  }
  if (cards[0] == cards[1] || cards[1] == cards[2] || cards[0] == cards[2]) {
    throw ArgumentError('A hand cannot contain duplicate cards');
  }
  final ranks = cards.map((c) => c.rank).toList()..sort((a, b) => b.compareTo(a));
  final sameSuit = cards[0].suit == cards[1].suit && cards[1].suit == cards[2].suit;
  final sequenceHigh = _straightHighCard(ranks);
  final isTrail = ranks[0] == ranks[1] && ranks[1] == ranks[2];

  if (isTrail) return HandValue(HandCategory.trail, [ranks[0]]);
  if (sequenceHigh > 0 && sameSuit) return HandValue(HandCategory.pureSequence, [sequenceHigh]);
  if (sequenceHigh > 0) return HandValue(HandCategory.sequence, [sequenceHigh]);
  if (sameSuit) return HandValue(HandCategory.colour, ranks);
  if (ranks[0] == ranks[1]) return HandValue(HandCategory.pair, [ranks[0], ranks[2]]);
  if (ranks[1] == ranks[2]) return HandValue(HandCategory.pair, [ranks[1], ranks[0]]);
  return HandValue(HandCategory.highCard, ranks);
}

/// Rank value of a straight for comparison, or 0 when the cards are not a straight.
///
/// Sequence order, highest first: A-K-Q (15), A-2-3 (14), K-Q-J (13), Q-J-10 (12) ... 4-3-2 (4).
/// A-2-3 is the second-highest sequence, as in common Teen Patti rules. K-A-2 does not wrap.
const int sequenceAkq = 15;
const int sequenceA23 = 14;

int _straightHighCard(List<int> d) {
  final a = d[0], b = d[1], c = d[2];
  if (a == b || b == c) return 0;
  if (a == 14 && b == 13 && c == 12) return sequenceAkq;
  if (a == 14 && b == 3 && c == 2) return sequenceA23;
  if (a - b == 1 && b - c == 1) return a;
  return 0;
}

/// Positive if [a] beats [b], negative if [b] beats [a], zero for an exact tie.
int compareHands(HandValue a, HandValue b) {
  if (a.category != b.category) return a.category.index - b.category.index;
  final len = a.tiebreak.length > b.tiebreak.length ? a.tiebreak.length : b.tiebreak.length;
  for (var i = 0; i < len; i++) {
    final av = i < a.tiebreak.length ? a.tiebreak[i] : 0;
    final bv = i < b.tiebreak.length ? b.tiebreak[i] : 0;
    if (av != bv) return av - bv;
  }
  return 0;
}
