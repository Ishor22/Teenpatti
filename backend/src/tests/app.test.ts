import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { WebSocket } from 'ws';
import { createApp, App } from '../app.js';
import { TokenService } from '../auth.js';
import { MemoryWalletStore } from '../store/wallet.js';
import { FakeScheduler } from '../time.js';

let app: App;
let scheduler: FakeScheduler;
let port = 0;
const base = () => `http://127.0.0.1:${port}`;
const tokens = new TokenService('t'.repeat(40));

before(async () => {
  scheduler = new FakeScheduler();
  app = createApp({ wallet: new MemoryWalletStore(), tokens, scheduler, matchConfig: { botThinkMinMs: 100, botThinkMaxMs: 200 } });
  await new Promise<void>((resolve) => app.server.listen(0, '127.0.0.1', () => resolve()));
  port = (app.server.address() as { port: number }).port;
});

after(async () => { await app.close(); });

test('guest signup returns a signed token and a starting balance; /api/me requires auth', async () => {
  const res = await fetch(`${base()}/api/guest`, { method: 'POST' });
  assert.equal(res.status, 201);
  const body = (await res.json()) as { userId: string; token: string; startingPoints: number };
  assert.ok(body.startingPoints > 0);
  assert.equal((await fetch(`${base()}/api/me`)).status, 401);
  const me = await fetch(`${base()}/api/me`, { headers: { authorization: `Bearer ${body.token}` } });
  assert.equal(me.status, 200);
  assert.equal(((await me.json()) as { balance: number }).balance, body.startingPoints);
});

test('websocket rejects unauthenticated connections', async () => {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=bogus`);
  const outcome = await new Promise<string>((resolve) => {
    ws.on('open', () => resolve('open'));
    ws.on('error', () => resolve('rejected'));
  });
  assert.equal(outcome, 'rejected');
});

test('queue join over websocket: lone player gets countdown, then a bot match starts after 15 s of server time', async () => {
  const res = await fetch(`${base()}/api/guest`, { method: 'POST' });
  const { userId, token } = (await res.json()) as { userId: string; token: string };
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=${token}`);
  const inbox: any[] = [];
  ws.on('message', (d) => inbox.push(JSON.parse(d.toString())));
  await new Promise<void>((resolve) => ws.on('open', () => resolve()));
  await waitFor(() => inbox.some((m) => m.type === 'hello'));
  assert.equal(inbox.find((m) => m.type === 'hello').userId, userId);

  ws.send(JSON.stringify({ type: 'queue.join' }));
  await waitFor(() => inbox.some((m) => m.type === 'queue.state' && m.state.phase === 'searching'));

  scheduler.advance(10_000);
  await waitFor(() => inbox.some((m) => m.type === 'queue.state' && m.state.botAdded === true));
  scheduler.advance(5_000);
  await waitFor(() => inbox.some((m) => m.type === 'match.state'));
  const first = inbox.find((m) => m.type === 'match.state');
  assert.equal(first.view.seats.filter((s: any) => s?.isBot).length, 1, 'one bot seated');
  assert.equal(first.view.seats.filter((s: any) => s && !s.isBot).length, 1);
  // The human never receives any opponent's hidden cards.
  for (const seat of first.view.seats) {
    if (seat && seat.playerId !== userId) assert.equal(seat.cards, undefined);
  }
  ws.close();
});

test('an action with a bad id or a malformed payload gets a clear error', async () => {
  const res = await fetch(`${base()}/api/guest`, { method: 'POST' });
  const { token } = (await res.json()) as { token: string };
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=${token}`);
  const inbox: any[] = [];
  ws.on('message', (d) => inbox.push(JSON.parse(d.toString())));
  await new Promise<void>((resolve) => ws.on('open', () => resolve()));
  ws.send(JSON.stringify({ type: 'table.action', matchId: 'nope', action: { type: 'chaal' } }));
  await waitFor(() => inbox.some((m) => m.type === 'error' && m.code === 'BAD_ACTION_ID'));
  ws.send(JSON.stringify({ type: 'table.action', matchId: 'nope', actionId: 'a1', action: { type: 'evil' } }));
  await waitFor(() => inbox.some((m) => m.type === 'error' && m.code === 'BAD_ACTION'));
  ws.close();
});

async function waitFor(pred: () => boolean, timeoutMs = 3000): Promise<void> {
  const start = Date.now();
  while (!pred()) {
    if (Date.now() - start > timeoutMs) throw new Error('timed out waiting for message');
    await new Promise((r) => setTimeout(r, 5));
  }
}
