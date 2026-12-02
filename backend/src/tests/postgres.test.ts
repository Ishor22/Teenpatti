import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import pg from 'pg';
import { PostgresWalletStore } from '../store/postgres.js';
import { InsufficientPointsError } from '../store/wallet.js';

// Runs only when TEST_DATABASE_URL points at a disposable database. It never touches production.
const url = process.env.TEST_DATABASE_URL;
const maybe = url ? test : test.skip;

maybe('postgres wallet: schema, idempotency, no overdraft under concurrency', async () => {
  const pool = new pg.Pool({ connectionString: url, max: 10 });
  try {
    await pool.query('DROP TABLE IF EXISTS match_players, matches, ledger, accounts CASCADE');
    const here = dirname(fileURLToPath(import.meta.url));
    await pool.query(readFileSync(join(here, '..', '..', 'db', 'schema.sql'), 'utf8'));

    const wallet = new PostgresWalletStore(pool);
    const user = `u-${Date.now()}`;
    await wallet.createAccount(user, 1000);
    await wallet.createAccount(user, 999999); // ON CONFLICT DO NOTHING: must not reset the balance
    assert.equal(await wallet.getBalance(user), 1000);

    // Same idempotency key sent concurrently: one ledger row, one debit.
    const same = await Promise.all(Array.from({ length: 8 }, () =>
      wallet.applyEntry({ key: `buyin:dup:${user}`, userId: user, amount: -100, reason: 'match_buyin' })));
    assert.equal(new Set(same.map((e) => e.id)).size, 1);
    assert.equal(await wallet.getBalance(user), 900);

    // 20 concurrent debits of 100 against 900: exactly 9 succeed, the rest are rejected, never negative.
    const results = await Promise.allSettled(Array.from({ length: 20 }, (_, i) =>
      wallet.applyEntry({ key: `race:${i}:${user}`, userId: user, amount: -100, reason: 'race' })));
    const ok = results.filter((r) => r.status === 'fulfilled').length;
    const rejected = results.filter((r) => r.status === 'rejected' && r.reason instanceof InsufficientPointsError).length;
    assert.equal(ok, 9);
    assert.equal(rejected, 11);
    assert.equal(await wallet.getBalance(user), 0);

    const rows = await pool.query('SELECT COUNT(*)::int AS n FROM ledger WHERE user_id = $1', [user]);
    assert.equal(rows.rows[0].n, 1 + 9, 'one ledger row per applied change');
  } finally {
    await pool.end();
  }
});
