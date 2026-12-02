import pg from 'pg';
import { WalletStore, LedgerEntry, InsufficientPointsError } from './wallet.js';
import { randomUUID } from 'node:crypto';

/**
 * PostgreSQL wallet. Each change runs in one transaction:
 *  - the account row is locked (SELECT ... FOR UPDATE), so balance checks cannot race;
 *  - the ledger row has a UNIQUE idempotency key, so a retried request cannot apply twice;
 *  - a CHECK constraint forbids negative balances even if application code is wrong.
 */
export class PostgresWalletStore implements WalletStore {
  constructor(private readonly pool: pg.Pool) {}

  async createAccount(userId: string, startingPoints: number): Promise<void> {
    await this.pool.query(
      'INSERT INTO accounts (user_id, balance) VALUES ($1, $2) ON CONFLICT (user_id) DO NOTHING',
      [userId, startingPoints],
    );
  }

  async getBalance(userId: string): Promise<number | null> {
    const { rows } = await this.pool.query('SELECT balance FROM accounts WHERE user_id = $1', [userId]);
    return rows.length ? Number(rows[0].balance) : null;
  }

  async applyEntry(input: { key: string; userId: string; amount: number; reason: string; matchId?: string | null }): Promise<LedgerEntry> {
    if (!Number.isInteger(input.amount) || input.amount === 0) throw new Error('amount must be a non-zero integer');
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      // Lock the account first. Requests for the same user are serialised here, so the idempotency
      // check below sees every committed entry before it decides.
      const acc = await client.query('SELECT balance FROM accounts WHERE user_id = $1 FOR UPDATE', [input.userId]);
      if (!acc.rows.length) throw new Error(`Unknown account ${input.userId}`);
      const existing = await client.query('SELECT * FROM ledger WHERE idempotency_key = $1', [input.key]);
      if (existing.rows.length) {
        await client.query('COMMIT');
        return toEntry(existing.rows[0]);
      }
      const balance = Number(acc.rows[0].balance);
      const after = balance + input.amount;
      if (after < 0) throw new InsufficientPointsError(input.userId, balance, -input.amount);

      await client.query('UPDATE accounts SET balance = $2, updated_at = now() WHERE user_id = $1', [input.userId, after]);
      const id = randomUUID();
      const inserted = await client.query(
        `INSERT INTO ledger (id, idempotency_key, user_id, amount, reason, match_id, balance_after)
         VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING *`,
        [id, input.key, input.userId, input.amount, input.reason, input.matchId ?? null, after],
      );
      await client.query('COMMIT');
      return toEntry(inserted.rows[0]);
    } catch (err) {
      await client.query('ROLLBACK').catch(() => undefined);
      // A concurrent request with the same key won the race: return its entry instead of failing.
      if ((err as { code?: string }).code === '23505') {
        const again = await this.pool.query('SELECT * FROM ledger WHERE idempotency_key = $1', [input.key]);
        if (again.rows.length) return toEntry(again.rows[0]);
      }
      throw err;
    } finally {
      client.release();
    }
  }

  async history(userId: string, limit = 50): Promise<LedgerEntry[]> {
    const { rows } = await this.pool.query(
      'SELECT * FROM ledger WHERE user_id = $1 ORDER BY created_at DESC, id DESC LIMIT $2',
      [userId, limit],
    );
    return rows.map(toEntry);
  }
}

function toEntry(row: Record<string, unknown>): LedgerEntry {
  return {
    id: String(row.id),
    key: String(row.idempotency_key),
    userId: String(row.user_id),
    amount: Number(row.amount),
    reason: String(row.reason),
    matchId: row.match_id ? String(row.match_id) : null,
    balanceAfter: Number(row.balance_after),
    createdAt: new Date(row.created_at as string | Date).getTime(),
  };
}
