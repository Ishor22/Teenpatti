import { Card } from './cards.js';

// Hand categories, higher is stronger.
export const HandCategory = {
  HIGH_CARD: 1,
  PAIR: 2,
  COLOR: 3,
  SEQUENCE: 4,
  PURE_SEQUENCE: 5,
  TRAIL: 6,
} as const;
export type HandCategory = (typeof HandCategory)[keyof typeof HandCategory];

export const CATEGORY_NAME: Record<HandCategory, string> = {
  1: 'High Card',
  2: 'Pair',
  3: 'Color',
  4: 'Sequence',
  5: 'Pure Sequence',
  6: 'Trail',
};

export interface HandValue {
  readonly category: HandCategory;
  /** Ordered tie-break values, most significant first. */
  readonly tiebreak: readonly number[];
}

/** Evaluates exactly three cards. Throws if the hand is not three distinct cards. */
export function evaluateHand(cards: readonly Card[]): HandValue {
  if (cards.length !== 3) {
    throw new Error(`A Teen Patti hand must have exactly 3 cards, got ${cards.length}`);
  }
  const ids = new Set(cards.map((c) => `${c.rank}-${c.suit}`));
  if (ids.size !== 3) {
    throw new Error('A hand cannot contain duplicate cards');
  }

  // Sort ranks descending for tie-break purposes.
  const ranks = cards.map((c) => c.rank).sort((a, b) => b - a);
  const sameSuit = cards.every((c) => c.suit === cards[0].suit);
  const sequenceHigh = straightHighCard(ranks);
  const isTrail = ranks[0] === ranks[1] && ranks[1] === ranks[2];

  if (isTrail) {
    return { category: HandCategory.TRAIL, tiebreak: [ranks[0]] };
  }
  if (sequenceHigh !== null && sameSuit) {
    return { category: HandCategory.PURE_SEQUENCE, tiebreak: [sequenceHigh] };
  }
  if (sequenceHigh !== null) {
    return { category: HandCategory.SEQUENCE, tiebreak: [sequenceHigh] };
  }
  if (sameSuit) {
    return { category: HandCategory.COLOR, tiebreak: ranks };
  }
  if (ranks[0] === ranks[1]) {
    return { category: HandCategory.PAIR, tiebreak: [ranks[0], ranks[2]] };
  }
  if (ranks[1] === ranks[2]) {
    return { category: HandCategory.PAIR, tiebreak: [ranks[1], ranks[0]] };
  }
  return { category: HandCategory.HIGH_CARD, tiebreak: ranks };
}

/**
 * Returns the highest card of a straight, or null if the three ranks are not a straight.
 * Ace is high (Q-K-A) or low (A-2-3). The lowest sequence is A-2-3 whose high card is 3.
 * K-A-2 is NOT a sequence (no wrap-around).
 */
function straightHighCard(descRanks: readonly number[]): number | null {
  const [a, b, c] = descRanks;
  if (a === b || b === c) return null;
  if (a === 14 && b === 3 && c === 2) return 3; // A-2-3 (ace low)
  if (a - b === 1 && b - c === 1) return a;   // consecutive run
  return null;
}

/** Returns >0 if a beats b, <0 if b beats a, 0 for an exact tie. */
export function compareHands(a: HandValue, b: HandValue): number {
  if (a.category !== b.category) return a.category - b.category;
  const len = Math.max(a.tiebreak.length, b.tiebreak.length);
  for (let i = 0; i < len; i++) {
    const diff = (a.tiebreak[i] ?? 0) - (b.tiebreak[i] ?? 0);
    if (diff !== 0) return diff;
  }
  return 0;
}
