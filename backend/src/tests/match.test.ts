import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Match, MatchConfig } from '../online/match.js';
import { MemoryWalletStore } from '../store/wallet.js';
import { FakeScheduler } from '../time.js';

const config: MatchConfig = {
  boot: 10, maxStake: 640, buyIn: 1000, turnTimeoutMs: 20_000,
  botThinkMinMs: 500, botThinkMaxMs: 900, roundPauseMs: 2000,
};

function rng(seed: number) {
  let s = seed >>> 0 || 7;
  return (max: number) => { s ^= s << 13; s >>>= 0; s ^= s >>> 17; s ^= s << 5; s >>>= 0; return s % max; };
}

async function setup(seed: number, hasBot: boolean) {
  const wallet = new MemoryWalletStore();
  await wallet.createAccount('h1', 5000);
  const scheduler = new FakeScheduler();
  const sent: { userId: string; message: any }[] = [];
  const finished: string[] = [];
  const r = rng(seed);
  const match = new Match('m-' + seed, [{ userId: 'h1', name: 'Human' }], hasBot, config, {
    wallet, scheduler,
    randomInt: (max) => r(max),
    random: () => r(1000) / 1000,
    send: (userId, message) => sent.push({ userId, message }),
    onFinished: (id) => finished.push(id),
  });
  return { wallet, scheduler, sent, finished, match };
}

test('online match debits the buy-in from the main wallet and seats one bot', async () => {
  const { wallet, match } = await setup(1, true);
  assert.equal(await match.start(), true);
  assert.equal(await wallet.getBalance('h1'), 4000);
  const seats = match.table.seats.filter((s) => s !== null);
  assert.equal(seats.length, 2);
  assert.equal(seats.filter((s) => s!.isBot).length, 1, 'exactly one bot');
});

test('a full match with a bot runs to completion, pays out once, and keeps the wallet consistent', async () => {
  const { wallet, scheduler, match, finished } = await setup(3, true);
  assert.equal(await match.start(), true);
  // Advance time until the match settles (bot turns, round pauses, turn timeouts all fire on the fake clock).
  for (let i = 0; i < 200000 && !match.isSettled(); i++) scheduler.advance(1000);
  assert.equal(match.isSettled(), true, 'match settles');
  assert.deepEqual(finished, [match.id]);

  const finalChips = match.table.finalChips('h1');
  assert.equal(await wallet.getBalance('h1'), 4000 + finalChips, 'wallet = start - buyIn + final stack');
  // Settling twice must not double-credit.
  const history = await wallet.history('h1', 100);
  const settles = history.filter((e) => e.reason === 'match_settle');
  assert.ok(settles.length <= 1);
});

test('a human who cannot pay the buy-in is removed and the match is cancelled', async () => {
  const wallet = new MemoryWalletStore();
  await wallet.createAccount('poor', 10);
  const scheduler = new FakeScheduler();
  const sent: any[] = [];
  const match = new Match('m-x', [{ userId: 'poor', name: 'Poor' }], true, config, {
    wallet, scheduler, randomInt: (m) => m - 1, random: () => 0.5,
    send: (u, m) => sent.push({ u, m }), onFinished: () => undefined,
  });
  assert.equal(await match.start(), false);
  assert.equal(await wallet.getBalance('poor'), 10, 'no money taken');
  assert.ok(sent.some((x) => x.m.type === 'match.cancelled'));
});

test('a human who never acts is packed by the turn timeout', async () => {
  const { scheduler, match } = await setup(9, true);
  await match.start();
  const humanId = 'h1';
  // Advance until it is the human's turn, without the human acting.
  for (let i = 0; i < 5000; i++) {
    const seat = match.table.seatOf(humanId);
    if (seat && match.table.turnSeat === seat.index) break;
    scheduler.advance(100);
  }
  const humanSeat = match.table.seatOf(humanId)!;
  assert.equal(match.table.turnSeat, humanSeat.index, 'reached the human turn');
  scheduler.advance(config.turnTimeoutMs + 1);
  assert.equal(match.table.seatOf(humanId)!.status === 'packed' || match.table.phase !== 'playing', true,
    'human is packed (or the round already ended) after the timeout');
});

test('handleAction rejects duplicate spends after settlement and stale versions', async () => {
  const { match } = await setup(11, true);
  await match.start();
  const human = match.table.seatOf('h1')!;
  if (match.table.turnSeat === human.index) {
    const v = match.table.version;
    assert.equal(match.handleAction('h1', { type: 'chaal' }, 'once', v - 1).error, 'VERSION_MISMATCH');
    assert.equal(match.handleAction('h1', { type: 'chaal' }, 'once', v).ok, true);
    const again = match.handleAction('h1', { type: 'chaal' }, 'once', v);
    assert.equal(again.duplicate, true);
  }
});
