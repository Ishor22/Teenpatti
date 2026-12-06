import 'dart:math';

/// A playing card. Ranks 2..14 (11=J, 12=Q, 13=K, 14=A). Suits 0=S 1=H 2=D 3=C.
class Card {
  const Card(this.rank, this.suit);
  final int rank;
  final int suit;

  @override
  bool operator ==(Object other) => other is Card && other.rank == rank && other.suit == suit;

  @override
  int get hashCode => rank * 4 + suit;

  @override
  String toString() {
    const suits = ['S', 'H', 'D', 'C'];
    final r = switch (rank) {
      11 => 'J',
      12 => 'Q',
      13 => 'K',
      14 => 'A',
      _ => '$rank',
    };
    return '$r${suits[suit]}';
  }
}

/// Returns an integer in [0, max).
typedef RandomInt = int Function(int max);

RandomInt secureRandomInt() {
  final r = Random.secure();
  return (int max) => r.nextInt(max);
}

RandomInt seededRandomInt(int seed) {
  final r = Random(seed);
  return (int max) => r.nextInt(max);
}

List<Card> standardDeck() {
  final deck = <Card>[];
  for (var suit = 0; suit < 4; suit++) {
    for (var rank = 2; rank <= 14; rank++) {
      deck.add(Card(rank, suit));
    }
  }
  return deck;
}

/// Fisher-Yates shuffle using the supplied random source.
List<T> shuffled<T>(List<T> items, RandomInt randomInt) {
  final copy = List<T>.of(items);
  for (var i = copy.length - 1; i > 0; i--) {
    final j = randomInt(i + 1);
    final tmp = copy[i];
    copy[i] = copy[j];
    copy[j] = tmp;
  }
  return copy;
}
