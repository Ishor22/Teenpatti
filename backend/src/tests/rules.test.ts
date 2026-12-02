import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Card, createDeck, shuffle } from '../rules/cards.js';
import { evaluateHand, compareHands, HandCategory } from '../rules/evaluate.js';

const c = (rank: number, suit: 0 | 1 | 2 | 3 = 0): Card => ({ rank, suit });
const H = (...cards: Card[]) => evaluateHand(cards);

test('hand categories are ordered Trail > Pure Sequence > Sequence > Color > Pair > High Card', () => {
  const trail = H(c(9, 0), c(9, 1), c(9, 2));
  const pure = H(c(5, 0), c(6, 0), c(7, 0));
  const seq = H(c(5, 0), c(6, 1), c(7, 2));
  const color = H(c(2, 3), c(9, 3), c(13, 3));
  const pair = H(c(4, 0), c(4, 1), c(14, 2));
  const high = H(c(2, 0), c(9, 1), c(13, 2));
  const order = [high, pair, color, seq, pure, trail];
  for (let i = 1; i < order.length; i++) {
    assert.ok(compareHands(order[i], order[i - 1]) > 0, `category ${i} must beat ${i - 1}`);
  }
});

test('ace-low sequence A-2-3 is a sequence and is the lowest straight', () => {
  const a23 = H(c(14, 0), c(2, 1), c(3, 2));
  assert.equal(a23.category, HandCategory.SEQUENCE);
  assert.deepEqual([...a23.tiebreak], [3]);
  const j = H(c(2, 0), c(3, 1), c(4, 2));
  assert.ok(compareHands(j, a23) > 0, '2-3-4 beats A-2-3');
});

test('Q-K-A is the highest sequence and K-A-2 does not wrap around', () => {
  const qka = H(c(12, 0), c(13, 1), c(14, 2));
  assert.equal(qka.category, HandCategory.SEQUENCE);
  assert.deepEqual([...qka.tiebreak], [14]);
  const kA2 = H(c(13, 0), c(14, 1), c(2, 2));
  assert.equal(kA2.category, HandCategory.HIGH_CARD, 'K-A-2 is not a sequence');
});

test('pure sequence beats a plain sequence with the same top card', () => {
  const pure = H(c(7, 0), c(8, 0), c(9, 0));
  const seq = H(c(7, 0), c(8, 1), c(9, 2));
  assert.ok(compareHands(pure, seq) > 0);
});

test('trail of aces beats trail of kings; pair tie-breaks by kicker', () => {
  assert.ok(compareHands(H(c(14, 0), c(14, 1), c(14, 2)), H(c(13, 0), c(13, 1), c(13, 2))) > 0);
  const pairAK = H(c(10, 0), c(10, 1), c(14, 2));
  const pairAQ = H(c(10, 2), c(10, 3), c(12, 0));
  assert.ok(compareHands(pairAK, pairAQ) > 0);
});

test('pair is recognised regardless of card order', () => {
  const pair = H(c(14, 0), c(5, 1), c(5, 2));
  assert.equal(pair.category, HandCategory.PAIR);
  assert.deepEqual([...pair.tiebreak], [5, 14]);
});

test('identical strength hands tie', () => {
  assert.equal(compareHands(H(c(2, 0), c(9, 1), c(13, 2)), H(c(2, 3), c(9, 2), c(13, 1))), 0);
});

test('invalid hands are rejected', () => {
  assert.throws(() => evaluateHand([c(2, 0), c(3, 0)]));
  assert.throws(() => evaluateHand([c(2, 0), c(2, 0), c(3, 0)]));
});

test('all 22,100 three-card hands produce the standard category distribution', () => {
  const deck = createDeck();
  const counts: Record<number, number> = {};
  let total = 0;
  for (let i = 0; i < deck.length; i++) {
    for (let j = i + 1; j < deck.length; j++) {
      for (let k = j + 1; k < deck.length; k++) {
        const v = evaluateHand([deck[i], deck[j], deck[k]]);
        counts[v.category] = (counts[v.category] ?? 0) + 1;
        total++;
      }
    }
  }
  assert.equal(total, 22100);
  assert.equal(counts[HandCategory.TRAIL], 52);
  assert.equal(counts[HandCategory.PURE_SEQUENCE], 48);
  assert.equal(counts[HandCategory.SEQUENCE], 720);
  assert.equal(counts[HandCategory.COLOR], 1096);
  assert.equal(counts[HandCategory.PAIR], 3744);
  assert.equal(counts[HandCategory.HIGH_CARD], 16440);
});

test('shuffle is a permutation of the deck', () => {
  let seed = 42;
  const rng = (max: number) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % max; };
  const deck = createDeck();
  const shuffled = shuffle(deck, rng);
  assert.equal(shuffled.length, 52);
  const keys = new Set(shuffled.map((x) => `${x.rank}-${x.suit}`));
  assert.equal(keys.size, 52);
});
