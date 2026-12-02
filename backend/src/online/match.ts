import { Table, GameAction, ActionResult, TableView, RoundResult } from '../game/table.js';
import { RandomInt } from '../rules/cards.js';
import { chooseBotAction } from '../bot/strategy.js';
import { Scheduler, TimerHandle } from '../time.js';
import { WalletStore, InsufficientPointsError } from '../store/wallet.js';

export interface MatchConfig {
  readonly boot: number;
  readonly maxStake: number;
  /** Main-account points moved from the wallet into the table at the start. */
  readonly buyIn: number;
  readonly turnTimeoutMs: number;
  readonly botThinkMinMs: number;
  readonly botThinkMaxMs: number;
  readonly roundPauseMs: number;
}

export const DEFAULT_MATCH_CONFIG: MatchConfig = {
  boot: 10,
  maxStake: 640,
  buyIn: 1000,
  turnTimeoutMs: 20_000,
  botThinkMinMs: 1000,
  botThinkMaxMs: 2200,
  roundPauseMs: 4000,
};

export interface MatchDeps {
  readonly wallet: WalletStore;
  readonly scheduler: Scheduler;
  readonly randomInt: RandomInt;
  readonly random: () => number;
  /** Delivers a message to one human. Bots never receive messages. */
  readonly send: (userId: string, message: unknown) => void;
  readonly onFinished: (matchId: string) => void;
}

export interface MatchPlayer {
  readonly userId: string;
  readonly name: string;
}

export class Match {
  readonly table: Table;
  readonly botId: string | null;
  private readonly humans: MatchPlayer[];
  private turnTimer: TimerHandle | null = null;
  private advanceTimer: TimerHandle | null = null;
  private botCounter = 0;
  private settled = false;
  private cancelled = false;

  constructor(
    readonly id: string,
    humans: MatchPlayer[],
    hasBot: boolean,
    private readonly config: MatchConfig,
    private readonly deps: MatchDeps,
  ) {
    this.humans = humans.slice();
    this.botId = hasBot ? `bot:${id}` : null;
    this.table = new Table({ boot: config.boot, maxStake: config.maxStake }, deps.randomInt);
  }

  /**
   * Debits each human's buy-in from the main wallet (idempotent per match), seats everyone and
   * deals the first round. Humans who cannot pay are removed. Fails the match if fewer than two remain.
   */
  async start(): Promise<boolean> {
    const seated: MatchPlayer[] = [];
    for (const player of this.humans) {
      try {
        await this.deps.wallet.applyEntry({
          key: `buyin:${this.id}:${player.userId}`,
          userId: player.userId,
          amount: -this.config.buyIn,
          reason: 'match_buyin',
          matchId: this.id,
        });
        seated.push(player);
      } catch (err) {
        const reason = err instanceof InsufficientPointsError ? 'INSUFFICIENT_POINTS' : 'WALLET_ERROR';
        this.deps.send(player.userId, { type: 'match.cancelled', matchId: this.id, reason });
      }
    }
    const seatCount = seated.length + (this.botId ? 1 : 0);
    if (seatCount < 2) {
      await this.refundAll(seated);
      this.cancelled = true;
      for (const p of seated) this.deps.send(p.userId, { type: 'match.cancelled', matchId: this.id, reason: 'NOT_ENOUGH_PLAYERS' });
      this.deps.onFinished(this.id);
      return false;
    }

    for (const p of seated) this.table.addPlayer(p.userId, p.name, this.config.buyIn, false);
    if (this.botId) this.table.addPlayer(this.botId, 'Bot', this.config.buyIn, true);

    this.table.startRound();
    this.afterStateChange();
    return true;
  }

  /** Human action. The `actionId` must be unique per attempt; duplicates are ignored by the table. */
  handleAction(userId: string, action: GameAction, actionId: string, expectedVersion?: number): ActionResult {
    if (this.cancelled || this.settled) return { ok: false, error: 'GAME_NOT_PLAYING' };
    const result = this.table.applyAction(userId, action, actionId, expectedVersion);
    if (result.ok && !result.duplicate) this.afterStateChange();
    return result;
  }

  /** Current view for one viewer, used on connect and reconnect. Never includes hidden cards. */
  viewFor(userId: string | null): TableView {
    return this.table.viewFor(userId);
  }

  humanIds(): string[] {
    return this.humans.map((h) => h.userId);
  }

  isSettled(): boolean {
    return this.settled;
  }

  /** Stops all timers. Used on server shutdown. */
  dispose(): void {
    this.clearTurnTimer();
    if (this.advanceTimer) this.deps.scheduler.clearTimeout(this.advanceTimer);
    this.advanceTimer = null;
  }

  // ---------- internals ----------

  private afterStateChange(): void {
    this.broadcastState();
    if (this.table.phase === 'roundOver') {
      this.clearTurnTimer();
      this.advanceTimer = this.deps.scheduler.setTimeout(() => void this.advance(), this.config.roundPauseMs);
      this.broadcastRoundResult(this.table.lastResult);
      return;
    }
    if (this.table.phase === 'playing') this.scheduleTurn();
  }

  private async advance(): Promise<void> {
    this.advanceTimer = null;
    if (this.settled) return;
    this.table.nextRound();
    if (this.table.phase === 'matchOver') {
      await this.settle();
      return;
    }
    this.table.startRound();
    this.afterStateChange();
  }

  private scheduleTurn(): void {
    this.clearTurnTimer();
    const seatIndex = this.table.turnSeat;
    if (seatIndex === null) return;
    const seat = this.table.seats[seatIndex];
    if (!seat) return;

    if (seat.isBot) {
      const span = this.config.botThinkMaxMs - this.config.botThinkMinMs;
      const delay = this.config.botThinkMinMs + Math.floor(this.deps.random() * (span + 1));
      this.turnTimer = this.deps.scheduler.setTimeout(() => this.botTurn(), delay);
      return;
    }

    // Human turn: if they do nothing, the server packs them. Their cards are never revealed by this.
    const version = this.table.version;
    this.turnTimer = this.deps.scheduler.setTimeout(() => {
      this.turnTimer = null;
      if (this.table.version !== version) return;
      this.table.applyAction(seat.playerId, { type: 'pack' }, `timeout:${this.id}:${version}`, version);
      this.afterStateChange();
    }, this.config.turnTimeoutMs);
  }

  private botTurn(): void {
    this.turnTimer = null;
    if (this.table.phase !== 'playing' || this.table.turnSeat === null || !this.botId) return;
    const botSeat = this.table.seatOf(this.botId);
    if (!botSeat || botSeat.index !== this.table.turnSeat) return;

    const view = this.table.viewFor(this.botId);
    const action = chooseBotAction({
      ownCards: botSeat.cards,
      seen: botSeat.seen,
      chips: botSeat.chips,
      view,
      mySeat: botSeat.index,
      random: this.deps.random,
    });
    const version = this.table.version;
    const actionId = `bot:${this.id}:${version}:${this.botCounter++}`;
    let result = this.table.applyAction(this.botId, action, actionId, version);
    if (!result.ok) {
      // Defensive: a bot must never stall the table.
      result = this.table.applyAction(this.botId, { type: 'pack' }, `${actionId}:pack`, this.table.version);
    }
    this.afterStateChange();
  }

  private async settle(): Promise<void> {
    if (this.settled) return;
    this.settled = true;
    this.clearTurnTimer();
    const results: { userId: string; finalChips: number; net: number }[] = [];
    for (const player of this.humans) {
      const seat = this.table.seatOf(player.userId);
      const finalChips = seat ? seat.chips : 0;
      if (finalChips > 0) {
        // Idempotent: the same key can never credit twice.
        await this.deps.wallet.applyEntry({
          key: `settle:${this.id}:${player.userId}`,
          userId: player.userId,
          amount: finalChips,
          reason: 'match_settle',
          matchId: this.id,
        });
      }
      results.push({ userId: player.userId, finalChips, net: finalChips - this.config.buyIn });
    }
    for (const r of results) this.deps.send(r.userId, { type: 'match.over', matchId: this.id, ...r });
    this.deps.onFinished(this.id);
  }

  private async refundAll(players: MatchPlayer[]): Promise<void> {
    for (const p of players) {
      await this.deps.wallet.applyEntry({
        key: `refund:${this.id}:${p.userId}`,
        userId: p.userId,
        amount: this.config.buyIn,
        reason: 'match_refund',
        matchId: this.id,
      });
    }
  }

  private clearTurnTimer(): void {
    if (this.turnTimer) this.deps.scheduler.clearTimeout(this.turnTimer);
    this.turnTimer = null;
  }

  private broadcastState(): void {
    for (const h of this.humans) {
      this.deps.send(h.userId, { type: 'match.state', matchId: this.id, view: this.table.viewFor(h.userId) });
    }
  }

  private broadcastRoundResult(result: RoundResult | null): void {
    if (!result) return;
    for (const h of this.humans) {
      this.deps.send(h.userId, { type: 'round.result', matchId: this.id, result });
    }
  }
}
