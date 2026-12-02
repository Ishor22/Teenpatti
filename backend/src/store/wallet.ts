import { randomUUID } from 'node:crypto';

/**
 * Main account points (online mode only). Every change is a ledger entry with a unique
 * idempotency key, so retries can never apply the same deduction or win twice.
 * The balance can never become negative.
 */
export interface LedgerEntry {
  readonly id: string;
  readonly key: string;
  readonly userId: string;
  readonly amount: number; // positive = credit, negative = debit
  readonly reason: string;
  readonly matchId: string | null;
  readonly balanceAfter: number;
  readonly createdAt: number;
}

export class InsufficientPointsError extends Error {
  constructor(public readonly userId: string, public readonly balance: number, public readonly required: number) {
    super(`Insufficient points: balance ${balance}, required ${required}`);
    this.name = 'InsufficientPointsError';
  }
}

export interface WalletStore {
  createAccount(userId: string, startingPoints: number): Promise<void>;
  getBalance(userId: string): Promise<number | null>;
  /** Applies a change. If `key` was already applied, returns the original entry and changes nothing. */
  applyEntry(input: { key: string; userId: string; amount: number; reason: string; matchId?: string | null }): Promise<LedgerEntry>;
  history(userId: string, limit?: number): Promise<LedgerEntry[]>;
}

/** In-memory implementation for development and tests. The Postgres store implements the same contract. */
export class MemoryWalletStore implements WalletStore {
  private balances = new Map<string, number>();
  private entries: LedgerEntry[] = [];
  private byKey = new Map<string, LedgerEntry>();
  private clock: () => number;

  constructor(clock: () => number = Date.now) {
    this.clock = clock;
  }

  async createAccount(userId: string, startingPoints: number): Promise<void> {
    if (!this.balances.has(userId)) this.balances.set(userId, startingPoints);
  }

  async getBalance(userId: string): Promise<number | null> {
    return this.balances.has(userId) ? (this.balances.get(userId) as number) : null;
  }

  async applyEntry(input: { key: string; userId: string; amount: number; reason: string; matchId?: string | null }): Promise<LedgerEntry> {
    const existing = this.byKey.get(input.key);
    if (existing) return existing;
    if (!Number.isInteger(input.amount) || input.amount === 0) throw new Error('amount must be a non-zero integer');
    const balance = this.balances.get(input.userId);
    if (balance === undefined) throw new Error(`Unknown account ${input.userId}`);
    const after = balance + input.amount;
    if (after < 0) throw new InsufficientPointsError(input.userId, balance, -input.amount);
    this.balances.set(input.userId, after);
    const entry: LedgerEntry = {
      id: randomUUID(), key: input.key, userId: input.userId, amount: input.amount,
      reason: input.reason, matchId: input.matchId ?? null, balanceAfter: after, createdAt: this.clock(),
    };
    this.entries.push(entry);
    this.byKey.set(input.key, entry);
    return entry;
  }

  async history(userId: string, limit = 50): Promise<LedgerEntry[]> {
    return this.entries.filter((e) => e.userId === userId).slice(-limit).reverse();
  }
}
