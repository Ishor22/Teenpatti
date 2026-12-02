import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Matchmaker, LobbyState, StartedMatch, SEARCH_WINDOW_MS, BOT_COUNTDOWN_MS, MAX_HUMANS } from '../online/matchmaker.js';
import { FakeScheduler } from '../time.js';

function setup() {
  const scheduler = new FakeScheduler();
  const started: StartedMatch[] = [];
  const states: LobbyState[] = [];
  const mm = new Matchmaker(scheduler, {
    onState: (s) => states.push(s),
    onStart: (m) => started.push(m),
  });
  return { scheduler, started, states, mm };
}

test('a lone player waits 10 s, then exactly one bot joins and a 5 s countdown runs', () => {
  const { scheduler, started, states, mm } = setup();
  mm.join({ userId: 'u1', name: 'One' });
  assert.equal(mm.state().countdownEndsAt, SEARCH_WINDOW_MS);

  scheduler.advance(SEARCH_WINDOW_MS - 1);
  assert.equal(started.length, 0, 'no match before 10 s');
  assert.equal(mm.state().botAdded, false);

  scheduler.advance(1);
  assert.equal(mm.state().phase, 'botCountdown');
  assert.equal(mm.state().botAdded, true);
  assert.equal(mm.state().countdownEndsAt, SEARCH_WINDOW_MS + BOT_COUNTDOWN_MS);

  scheduler.advance(BOT_COUNTDOWN_MS - 1);
  assert.equal(started.length, 0, 'match does not start before the 5 s countdown ends');

  scheduler.advance(1);
  assert.equal(started.length, 1);
  assert.equal(started[0].hasBot, true, 'exactly one bot');
  assert.deepEqual(started[0].humans.map((h) => h.userId), ['u1']);
  assert.ok(states.some((s) => s.botAdded), 'clients were told about the bot');
});

test('a second human during the 10 s window cancels the bot: humans only', () => {
  const { scheduler, started, mm } = setup();
  mm.join({ userId: 'u1', name: 'One' });
  scheduler.advance(3000);
  mm.join({ userId: 'u2', name: 'Two' });
  scheduler.advance(SEARCH_WINDOW_MS);
  assert.equal(started.length, 1);
  assert.equal(started[0].hasBot, false, 'no bot when another human joined');
  assert.equal(started[0].humans.length, 2);
});

test('a human joining during the bot countdown removes the bot; match starts with humans only', () => {
  const { scheduler, started, mm } = setup();
  mm.join({ userId: 'u1', name: 'One' });
  scheduler.advance(SEARCH_WINDOW_MS + 2000);
  assert.equal(mm.state().botAdded, true);
  mm.join({ userId: 'u2', name: 'Two' });
  assert.equal(mm.state().botAdded, false, 'bot cancelled when a human arrives');
  scheduler.advance(BOT_COUNTDOWN_MS);
  assert.equal(started.length, 1);
  assert.equal(started[0].hasBot, false);
});

test('leaving during a bot countdown restores the bot so a lone human never starts without one', () => {
  const { scheduler, started, mm } = setup();
  mm.join({ userId: 'u1', name: 'One' });
  mm.join({ userId: 'u2', name: 'Two' });
  scheduler.advance(SEARCH_WINDOW_MS);
  // Two humans, no bot: a timeout-free start has already happened, so use a 3-human search instead.
  assert.equal(started.length, 1);
  assert.equal(started[0].hasBot, false);

  const h = setup();
  h.mm.join({ userId: 'a', name: 'A' });
  h.scheduler.advance(SEARCH_WINDOW_MS + 1000);
  h.mm.join({ userId: 'b', name: 'B' });
  h.mm.leave('b');
  assert.equal(h.mm.state().botAdded, true, 'bot restored when the lone remaining human is alone again');
  h.scheduler.advance(BOT_COUNTDOWN_MS);
  assert.equal(h.started[0].hasBot, true);
});

test('five humans start the match immediately with no bot and no waiting', () => {
  const { scheduler, started, mm } = setup();
  for (let i = 1; i <= MAX_HUMANS; i++) mm.join({ userId: `u${i}`, name: `U${i}` });
  assert.equal(started.length, 1);
  assert.equal(started[0].humans.length, MAX_HUMANS);
  assert.equal(started[0].hasBot, false);
  assert.equal(scheduler.pendingCount(), 0, 'no pending timers after immediate start');
});

test('the same player cannot queue twice', () => {
  const { mm } = setup();
  assert.equal(mm.join({ userId: 'u1', name: 'One' }), true);
  assert.equal(mm.join({ userId: 'u1', name: 'One' }), false);
});

test('leaving an empty lobby cancels the timers', () => {
  const { scheduler, started, mm } = setup();
  mm.join({ userId: 'u1', name: 'One' });
  mm.leave('u1');
  assert.equal(scheduler.pendingCount(), 0);
  scheduler.advance(60_000);
  assert.equal(started.length, 0);
});
