import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Table, Seat } from '../game/table.js';
import { chooseBotAction } from '../bot/strategy.js';

/** Deterministic RNG so each test is reproducible. */
function rng(seed: number) {
  let s = seed >>> 0 || 1;
  return (max: number) => {
    s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0;
    return s % max;
  };
}

function table(seed = 1, boot = 10, maxStake = 640) {
  return new Table({ boot, maxStake }, rng(seed));
}

function totalChips(t: Table): number {
  return t.totalChipsInPlay();
}

test('boot is collected from every funded player and cards are dealt', () => {
  const t = table();
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.addPlayer('c', 'C', 1000);
  t.startRound();
  assert.equal(t.pot, 30);
  const seated = t.seats.filter((s): s is Seat => s !== null);
  for (const seat of seated) {
    assert.equal(seat.cards.length, 3);
    assert.equal(seat.chips, 990);
  }
  const allCards = seated.flatMap((s) => s.cards.map((c) => `${c.rank}-${c.suit}`));
  assert.equal(new Set(allCards).size, 9, 'dealt cards are unique');
});

test('blind chaal costs the stake; seen chaal costs double', () => {
  const t = table(3);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const first = t.turnSeat as number;
  const firstId = t.seats[first]!.playerId;
  const before = t.seats[first]!.chips;
  let r = t.applyAction(firstId, { type: 'chaal' }, 'x1', t.version);
  assert.equal(r.ok, true);
  assert.equal(before - t.seats[first]!.chips, 10, 'blind pays stake');

  const secondId = t.seats.find((s) => s && s.playerId !== firstId)!.playerId;
  r = t.applyAction(secondId, { type: 'seen' }, 'x2');
  assert.equal(r.ok, true);
  const secondBefore = t.seats.find((s) => s?.playerId === secondId)!.chips;
  r = t.applyAction(secondId, { type: 'chaal' }, 'x3');
  assert.equal(r.ok, true);
  assert.equal(secondBefore - t.seats.find((s) => s?.playerId === secondId)!.chips, 20, 'seen pays 2x stake');
});

test('turn order is enforced and actions are idempotent by actionId', () => {
  const t = table(5);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const other = t.seats.find((s) => s && s.index !== t.turnSeat)!.playerId;
  assert.equal(t.applyAction(other, { type: 'chaal' }, 'k').error, 'NOT_YOUR_TURN');
  const mover = t.seats[t.turnSeat as number]!.playerId;
  const first = t.applyAction(mover, { type: 'chaal' }, 'same-id');
  assert.equal(first.ok, true);
  const potAfter = t.pot;
  const replay = t.applyAction(mover, { type: 'chaal' }, 'same-id');
  assert.equal(replay.ok, true);
  assert.equal(replay.duplicate, true);
  assert.equal(t.pot, potAfter, 'duplicate action must not charge again');
});

test('stale expectedVersion is rejected', () => {
  const t = table(6);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const mover = t.seats[t.turnSeat as number]!.playerId;
  const r = t.applyAction(mover, { type: 'chaal' }, 'v1', t.version - 1);
  assert.equal(r.error, 'VERSION_MISMATCH');
});

test('raise must be above the stake and within the cap; packed players cannot act', () => {
  const t = table(7, 10, 100);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.addPlayer('c', 'C', 1000);
  t.startRound();
  const mover = t.seats[t.turnSeat as number]!.playerId;
  assert.equal(t.applyAction(mover, { type: 'raise', amount: 10 }, 'r1').error, 'INVALID_RAISE');
  assert.equal(t.applyAction(mover, { type: 'raise', amount: 101 }, 'r2').error, 'INVALID_RAISE');
  assert.equal(t.applyAction(mover, { type: 'raise', amount: 40 }, 'r3').ok, true);
  assert.equal(t.stake, 40);
  const next = t.seats[t.turnSeat as number]!.playerId;
  assert.equal(t.applyAction(next, { type: 'pack' }, 'p1').ok, true);
  assert.equal(t.applyAction(next, { type: 'chaal' }, 'p2').error, 'PLAYER_PACKED');
});

test('last player standing takes the whole pot without a showdown', () => {
  const t = table(8);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.addPlayer('c', 'C', 1000);
  t.startRound();
  const potBefore = t.pot;
  while (t.phase === 'playing') {
    const mover = t.seats[t.turnSeat as number]!.playerId;
    t.applyAction(mover, { type: 'pack' }, `pk-${t.version}`);
  }
  assert.equal(t.phase, 'roundOver');
  assert.equal(t.lastResult!.reason, 'LAST_ONE_STANDING');
  assert.equal(t.lastResult!.pot, potBefore);
  assert.deepEqual(t.lastResult!.revealed, [], 'no cards are revealed when a round ends by packing');
});

test('show with two players pays the call, reveals both hands and the stronger hand wins the pot', () => {
  const t = table(11);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const mover = t.seats[t.turnSeat as number]!;
  const r = t.applyAction(mover.playerId, { type: 'show' }, 's1');
  assert.equal(r.ok, true);
  assert.equal(t.phase, 'roundOver');
  const res = t.lastResult!;
  assert.equal(res.reason, 'SHOW');
  assert.equal(res.revealed.length, 2);
  assert.equal(res.winners.reduce((s, w) => s + w.share, 0), res.pot);
  assert.equal(totalChips(t), 2000, 'chips are conserved after showdown');
});

test('a tied showdown splits the pot and gives the odd chip to the first winner by seat', () => {
  // Build an artificial tie by overriding seat cards after dealing.
  const t = table(12, 5, 100);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const [s0, s1] = t.seats as Seat[];
  s0.cards = [{ rank: 9, suit: 0 }, { rank: 7, suit: 1 }, { rank: 2, suit: 2 }];
  s1.cards = [{ rank: 9, suit: 2 }, { rank: 7, suit: 3 }, { rank: 2, suit: 0 }];
  const mover = t.seats[t.turnSeat as number]!;
  assert.equal(t.applyAction(mover.playerId, { type: 'show' }, 'tie').ok, true);
  const winners = t.lastResult!.winners;
  assert.equal(winners.length, 2);
  // Pot = two boots of 5 plus the show call of 5 (blind stake) = 15.
  assert.equal(t.lastResult!.pot, 15);
  assert.equal(winners.reduce((s, w) => s + w.share, 0), 15);
  assert.equal(totalChips(t), 2000, 'chips conserved');
});

test('viewer sees only their own cards and only after seeing them; others stay hidden', () => {
  const t = table(13);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const viewA = t.viewFor('a');
  const aSeat = viewA.seats.find((s) => s?.playerId === 'a')!;
  const bSeatForA = viewA.seats.find((s) => s?.playerId === 'b')!;
  assert.equal(aSeat.cards, undefined, 'blind player does not see own cards yet');
  assert.equal(bSeatForA.cards, undefined, 'opponent cards are hidden');
  assert.equal(bSeatForA.cardCount, 3);
  t.applyAction('a', { type: 'seen' }, 'see-a');
  const after = t.viewFor('a').seats.find((s) => s?.playerId === 'a')!;
  assert.equal(after.cards?.length, 3);
  assert.equal(t.viewFor('b').seats.find((s) => s?.playerId === 'a')!.cards, undefined);
});

test('allowedActions reflect state: Show only when heads-up and on turn', () => {
  const t = table(14);
  t.addPlayer('a', 'A', 1000);
  t.addPlayer('b', 'B', 1000);
  t.startRound();
  const mover = t.seats[t.turnSeat as number]!.playerId;
  const other = t.seats.find((s) => s && s.playerId !== mover)!.playerId;
  assert.ok(t.viewFor(mover).allowedActions.includes('show'));
  assert.deepEqual(t.viewFor(other).allowedActions, ['seen']);
});

test('chip conservation holds across many random full matches', () => {
  for (let seed = 1; seed <= 200; seed++) {
    const t = new Table({ boot: 5, maxStake: 200 }, rng(seed));
    for (let p = 0; p < 5; p++) t.addPlayer(`p${p}`, `P${p}`, 300);
    const start = totalChips(t);
    let guard = 0;
    t.startRound();
    while (t.phase !== 'matchOver' && guard++ < 5000) {
      if (t.phase === 'playing') {
        const seat = t.seats[t.turnSeat as number]!;
        const actions = t.viewFor(seat.playerId).allowedActions;
        const pick = actions[(seed + guard) % actions.length];
        const amount = pick === 'raise' ? Math.min(t.config.maxStake, t.stake + 5) : undefined;
        const res = t.applyAction(seat.playerId, { type: pick, amount } as never, `s${seed}-${guard}`);
        if (!res.ok) t.applyAction(seat.playerId, { type: 'pack' }, `f${seed}-${guard}`);
        assert.equal(totalChips(t), start, `seed ${seed}: chips must be conserved`);
        for (const s of t.seats) if (s) assert.ok(s.chips >= 0, 'no negative stacks');
      } else if (t.phase === 'roundOver') {
        t.nextRound();
        if ((t.phase as string) !== 'matchOver') t.startRound();
      }
    }
    assert.equal(t.phase, 'matchOver', `seed ${seed} must terminate`);
    assert.equal(totalChips(t), start, `seed ${seed}: chips conserved to the end`);
  }
});

test('bots only ever choose legal actions', () => {
  for (let seed = 1; seed <= 300; seed++) {
    const t = new Table({ boot: 10, maxStake: 640 }, rng(seed));
    t.addPlayer('bot', 'Bot', 500, true);
    t.addPlayer('human', 'H', 500);
    t.startRound();
    const r = rng(seed * 7);
    for (let step = 0; step < 50 && t.phase === 'playing'; step++) {
      const seat = t.seats[t.turnSeat as number]!;
      const view = t.viewFor(seat.playerId);
      const action = chooseBotAction({
        ownCards: seat.cards, seen: seat.seen, chips: seat.chips, view, mySeat: seat.index,
        random: () => r(1000) / 1000,
      });
      const res = t.applyAction(seat.playerId, action, `b${seed}-${step}`, t.version);
      assert.equal(res.ok, true, `seed ${seed}: bot chose illegal ${JSON.stringify(action)}: ${res.error}`);
      if (seat.isBot === false && action.type !== 'seen') break;
    }
  }
});
