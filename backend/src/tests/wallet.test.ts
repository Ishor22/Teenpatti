import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MemoryWalletStore, InsufficientPointsError } from '../store/wallet.js';
import { TokenService } from '../auth.js';

test('balance can never go negative', async () => {
  const w = new MemoryWalletStore();
  await w.createAccount('u', 100);
  await assert.rejects(w.applyEntry({ key: 'k1', userId: 'u', amount: -101, reason: 'x' }), InsufficientPointsError);
  assert.equal(await w.getBalance('u'), 100);
});

test('the same idempotency key is applied only once', async () => {
  const w = new MemoryWalletStore();
  await w.createAccount('u', 1000);
  const first = await w.applyEntry({ key: 'buyin:m1:u', userId: 'u', amount: -1000, reason: 'buyin' });
  const retry = await w.applyEntry({ key: 'buyin:m1:u', userId: 'u', amount: -1000, reason: 'buyin' });
  assert.equal(first.id, retry.id);
  assert.equal(await w.getBalance('u'), 0);
});

test('settlement credits the final stack once and history records it', async () => {
  const w = new MemoryWalletStore();
  await w.createAccount('u', 1000);
  await w.applyEntry({ key: 'buyin:m:u', userId: 'u', amount: -1000, reason: 'match_buyin', matchId: 'm' });
  await w.applyEntry({ key: 'settle:m:u', userId: 'u', amount: 1400, reason: 'match_settle', matchId: 'm' });
  await w.applyEntry({ key: 'settle:m:u', userId: 'u', amount: 1400, reason: 'match_settle', matchId: 'm' });
  assert.equal(await w.getBalance('u'), 1400);
  const hist = await w.history('u');
  assert.equal(hist.length, 2);
  assert.equal(hist[0].reason, 'match_settle');
});

test('zero and fractional amounts are rejected', async () => {
  const w = new MemoryWalletStore();
  await w.createAccount('u', 10);
  await assert.rejects(w.applyEntry({ key: 'a', userId: 'u', amount: 0, reason: 'x' }));
  await assert.rejects(w.applyEntry({ key: 'b', userId: 'u', amount: 1.5, reason: 'x' }));
});

test('tokens verify, reject tampering, and reject short secrets', () => {
  const secret = 'x'.repeat(40);
  const t = new TokenService(secret);
  const tok = t.issue('user-1');
  assert.equal(t.verify(tok)?.userId, 'user-1');
  const [payload, sig] = tok.split('.');
  const forged = Buffer.from(JSON.stringify({ userId: 'admin', issuedAt: Date.now() })).toString('base64url');
  assert.equal(t.verify(`${forged}.${sig}`), null, 'payload tampering is detected');
  assert.equal(t.verify(`${payload}.bad`), null);
  assert.equal(new TokenService(secret, 1000).verify(tok, Date.now() + 5000), null, 'expired token rejected');
  assert.throws(() => new TokenService('short'));
});
