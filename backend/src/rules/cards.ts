// Card model shared by the authoritative server. Ranks: 2..10, 11=J, 12=Q, 13=K, 14=A.
// Suits: 0=Spades 1=Hearts 2=Diamonds 3=Clubs.

export type Suit = 0 | 1 | 2 | 3;
export type Rank = number; // 2..14

export interface Card {
  readonly rank: Rank;
  readonly suit: Suit;
}

/** Random integer in [0, max). Injected so tests can be deterministic. */
export type RandomInt = (max: number) => number;

export function createDeck(): Card[] {
  const deck: Card[] = [];
  for (let suit = 0; suit < 4; suit++) {
    for (let rank = 2; rank <= 14; rank++) {
      deck.push({ rank, suit: suit as Suit });
    }
  }
  return deck;
}

/** Fisher-Yates shuffle that uses the supplied RNG (never Math.random for game dealing). */
export function shuffle<T>(items: readonly T[], randomInt: RandomInt): T[] {
  const copy = items.slice();
  for (let i = copy.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

export function cardToString(card: Card): string {
  const rankNames: Record<number, string> = { 11: 'J', 12: 'Q', 13: 'K', 14: 'A' };
  const suitNames = ['S', 'H', 'D', 'C'];
  const rank = rankNames[card.rank] ?? String(card.rank);
  return `${rank}${suitNames[card.suit]}`;
}

export function isValidCard(card: unknown): card is Card {
  if (typeof card !== 'object' || card === null) return false;
  const c = card as Card;
  return Number.isInteger(c.rank) && c.rank >= 2 && c.rank <= 14 &&
    Number.isInteger(c.suit) && c.suit >= 0 && c.suit <= 3;
}
