import { Card, RandomInt, createDeck, shuffle } from '../rules/cards.js';
import { HandValue, compareHands, evaluateHand } from '../rules/evaluate.js';

/**
 * Authoritative Teen Patti table. Pure state machine: no timers, no sockets, no I/O.
 * The server owns exactly one instance per match and is the only place cards are dealt.
 *
 * Money rules (all amounts are integer game points):
 *  - Boot: every seated player pays `boot` into the pot at the start of each round.
 *  - Stake S: the current chaal unit. Starts at `boot`.
 *  - Blind player (has not used `seen`) pays S to chaal.
 *  - Seen player pays 2S to chaal.
 *  - Raise to N (N > S, N <= maxStake): costs N when blind, 2N when seen. Sets S = N.
 *  - Show (exactly two players left, your turn): pays the same as chaal, then cards are compared.
 *  - Pack: forfeit; no further cost.
 *  - Chips may never go negative. Unaffordable actions are rejected.
 */

export type SeatStatus = 'active' | 'packed';

export interface Seat {
  readonly index: number;
  readonly playerId: string;
  readonly displayName: string;
  readonly isBot: boolean;
  chips: number;
  status: SeatStatus;
  seen: boolean;
  /** Chips this player has put into the pot during the current round (boot included). */
  contributed: number;
  cards: Card[];
}

export type ActionType = 'seen' | 'chaal' | 'raise' | 'pack' | 'show';

export interface GameAction {
  readonly type: ActionType;
  /** Required for 'raise': the new stake unit N. */
  readonly amount?: number;
}

export type ActionError =
  | 'GAME_NOT_PLAYING'
  | 'NOT_SEATED'
  | 'NOT_YOUR_TURN'
  | 'PLAYER_PACKED'
  | 'ALREADY_SEEN'
  | 'INSUFFICIENT_CHIPS'
  | 'INVALID_RAISE'
  | 'SHOW_NOT_ALLOWED'
  | 'VERSION_MISMATCH'
  | 'INVALID_ACTION';

export interface ActionResult {
  readonly ok: boolean;
  readonly duplicate?: boolean;
  readonly error?: ActionError;
  readonly message?: string;
}

export interface RoundResult {
  readonly roundNumber: number;
  readonly pot: number;
  readonly winners: { seat: number; playerId: string; share: number; hand?: HandValue }[];
  /** Seats whose cards are revealed at showdown (empty when won by packing). */
  readonly revealed: { seat: number; playerId: string; cards: Card[]; hand: HandValue }[];
  readonly reason: 'LAST_ONE_STANDING' | 'SHOW';
}

export type TablePhase = 'waiting' | 'playing' | 'roundOver' | 'matchOver';

export interface TableConfig {
  readonly boot: number;
  readonly maxStake: number;
  readonly maxSeats?: number;
}

export interface SeatView {
  index: number;
  playerId: string;
  displayName: string;
  isBot: boolean;
  chips: number;
  status: SeatStatus;
  seen: boolean;
  contributed: number;
  cardCount: number;
  /** Own cards only. Included when this seat belongs to the viewer and the viewer has seen them. */
  cards?: Card[];
}

export interface TableView {
  phase: TablePhase;
  version: number;
  roundNumber: number;
  boot: number;
  stake: number;
  maxStake: number;
  pot: number;
  dealer: number;
  turnSeat: number | null;
  seats: (SeatView | null)[];
  lastResult: RoundResult | null;
  /** Actions the viewer may take right now. Empty when it is not their turn. */
  allowedActions: ActionType[];
}

export class Table {
  readonly config: Required<TableConfig>;
  readonly seats: (Seat | null)[];
  phase: TablePhase = 'waiting';
  version = 0;
  roundNumber = 0;
  dealer = 0;
  turnSeat: number | null = null;
  stake: number;
  pot = 0;
  lastResult: RoundResult | null = null;
  /** Chips of players who left the table (cash-outs). Kept so no chips ever vanish. */
  readonly departed = new Map<string, number>();
  /** Sum of every buy-in ever seated. Chips in play must always equal this. */
  totalBuyIns = 0;

  private readonly randomInt: RandomInt;
  private readonly processedActions = new Set<string>();

  constructor(config: TableConfig, randomInt: RandomInt) {
    this.config = { maxSeats: 5, ...config };
    if (!Number.isInteger(config.boot) || config.boot <= 0) throw new Error('boot must be a positive integer');
    if (!Number.isInteger(config.maxStake) || config.maxStake < config.boot) {
      throw new Error('maxStake must be an integer >= boot');
    }
    if (this.config.maxSeats < 2 || this.config.maxSeats > 5) throw new Error('maxSeats must be 2..5');
    this.seats = new Array(this.config.maxSeats).fill(null);
    this.stake = config.boot;
    this.randomInt = randomInt;
  }

  // ---------- seating ----------

  /** Seats a player at the first free position. Only allowed while no round is in progress. */
  addPlayer(playerId: string, displayName: string, chips: number, isBot = false): number {
    if (this.phase === 'playing') throw new Error('Cannot seat players during a round');
    if (!Number.isInteger(chips) || chips < 0) throw new Error('chips must be a non-negative integer');
    if (this.seats.some((s) => s?.playerId === playerId)) throw new Error('Player already seated');
    const index = this.seats.findIndex((s) => s === null);
    if (index === -1) throw new Error('Table is full');
    this.seats[index] = {
      index, playerId, displayName, isBot, chips,
      status: 'active', seen: false, contributed: 0, cards: [],
    };
    this.totalBuyIns += chips;
    this.version++;
    return index;
  }

  removePlayer(playerId: string): void {
    if (this.phase === 'playing') throw new Error('Cannot unseat during a round; pack first');
    const i = this.seats.findIndex((s) => s?.playerId === playerId);
    if (i !== -1) {
      const seat = this.seats[i] as Seat;
      this.departed.set(seat.playerId, seat.chips);
      this.seats[i] = null;
    }
    this.version++;
  }

  seatOf(playerId: string): Seat | undefined {
    return this.seats.find((s): s is Seat => s?.playerId === playerId);
  }

  seatedCount(): number {
    return this.seats.filter((s) => s !== null).length;
  }

  // ---------- round lifecycle ----------

  /** Starts a round: collects boot, deals three cards to each funded player, sets the first turn. */
  startRound(): void {
    if (this.phase === 'playing') throw new Error('A round is already in progress');
    const funded = this.seats.filter((s): s is Seat => s !== null && s.chips >= this.config.boot);
    if (funded.length < 2) throw new Error('At least two funded players are required to start a round');

    // Anyone without enough chips for the boot is out of the match.
    for (const seat of this.seats) {
      if (seat && seat.chips < this.config.boot) seat.status = 'packed';
    }

    this.roundNumber++;
    this.pot = 0;
    this.stake = this.config.boot;
    this.lastResult = null;
    this.processedActions.clear();

    const deck = shuffle(createDeck(), this.randomInt);
    let cursor = 0;
    for (const seat of this.seats) {
      if (!seat) continue;
      seat.seen = false;
      seat.contributed = 0;
      seat.cards = [];
      if (seat.chips < this.config.boot) continue;
      seat.status = 'active';
      seat.chips -= this.config.boot;
      seat.contributed = this.config.boot;
      this.pot += this.config.boot;
      seat.cards = [deck[cursor], deck[cursor + 1], deck[cursor + 2]];
      cursor += 3;
    }

    this.phase = 'playing';
    this.turnSeat = this.nextActiveSeat(this.dealer);
    this.version++;
    this.assertChipConservation();
  }

  // ---------- actions ----------

  /**
   * Applies a player action. `actionId` makes retries idempotent: a repeated id returns
   * `{ok: true, duplicate: true}` without changing state. `expectedVersion`, when supplied,
   * rejects actions that were decided against a stale table state.
   */
  applyAction(
    playerId: string,
    action: GameAction,
    actionId: string,
    expectedVersion?: number,
  ): ActionResult {
    if (this.processedActions.has(actionId)) return { ok: true, duplicate: true };
    if (this.phase !== 'playing') return { ok: false, error: 'GAME_NOT_PLAYING' };
    if (expectedVersion !== undefined && expectedVersion !== this.version) {
      return { ok: false, error: 'VERSION_MISMATCH', message: `expected ${expectedVersion}, table is at ${this.version}` };
    }
    const seat = this.seatOf(playerId);
    if (!seat) return { ok: false, error: 'NOT_SEATED' };
    if (seat.status === 'packed') return { ok: false, error: 'PLAYER_PACKED' };

    if (action.type === 'seen') {
      if (seat.seen) return { ok: false, error: 'ALREADY_SEEN' };
      seat.seen = true;
      this.version++;
      this.processedActions.add(actionId);
      return { ok: true };
    }

    if (this.turnSeat !== seat.index) return { ok: false, error: 'NOT_YOUR_TURN' };

    let result: ActionResult;
    switch (action.type) {
      case 'chaal':
        result = this.payAndAdvance(seat, this.chaalCost(seat, this.stake), 'chaal');
        break;
      case 'raise':
        result = this.raise(seat, action.amount);
        break;
      case 'pack':
        seat.status = 'packed';
        this.afterAction();
        result = { ok: true };
        break;
      case 'show':
        result = this.show(seat);
        break;
      default:
        return { ok: false, error: 'INVALID_ACTION' };
    }

    if (result.ok) this.processedActions.add(actionId);
    this.assertChipConservation();
    return result;
  }

  /** Moves the dealer button to the next funded seat and clears the finished round. */
  nextRound(): void {
    if (this.phase !== 'roundOver') throw new Error('Round is not finished');
    // Players who cannot cover the boot cannot play another round; they leave the table.
    for (const seat of this.seats) {
      if (seat && seat.chips < this.config.boot) {
        this.departed.set(seat.playerId, seat.chips);
        this.seats[seat.index] = null;
      }
    }
    if (this.seatedCount() < 2) {
      this.phase = 'matchOver';
      this.version++;
      return;
    }
    this.dealer = this.nextSeatWithChips(this.dealer);
    this.phase = 'waiting';
    this.version++;
  }

  /** Ends the match early (for example when a required player is gone). Remaining chips stay on seats. */
  endMatch(): void {
    if (this.phase === 'playing') throw new Error('Pack or finish the round before ending the match');
    this.phase = 'matchOver';
    this.version++;
  }

  // ---------- views ----------

  /** The only projection clients may receive. Own cards are included only after the viewer has seen them. */
  viewFor(viewerId: string | null): TableView {
    const seats: (SeatView | null)[] = this.seats.map((seat) => {
      if (!seat) return null;
      const view: SeatView = {
        index: seat.index,
        playerId: seat.playerId,
        displayName: seat.displayName,
        isBot: seat.isBot,
        chips: seat.chips,
        status: seat.status,
        seen: seat.seen,
        contributed: seat.contributed,
        cardCount: seat.cards.length,
      };
      if (viewerId === seat.playerId && seat.seen) view.cards = seat.cards.slice();
      // Showdown: revealed cards of the participants are public.
      if (this.lastResult && this.lastResult.revealed.some((r) => r.seat === seat.index)) {
        view.cards = seat.cards.slice();
      }
      return view;
    });

    const viewerSeat = viewerId ? this.seatOf(viewerId) : undefined;
    const allowedActions = viewerSeat ? this.allowedActionsFor(viewerSeat) : [];

    return {
      phase: this.phase,
      version: this.version,
      roundNumber: this.roundNumber,
      boot: this.config.boot,
      stake: this.stake,
      maxStake: this.config.maxStake,
      pot: this.pot,
      dealer: this.dealer,
      turnSeat: this.phase === 'playing' ? this.turnSeat : null,
      seats,
      lastResult: this.lastResult,
      allowedActions,
    };
  }

  /** Chips currently on the table plus the pot. Used by the server to verify conservation. */
  totalChipsInPlay(): number {
    const onSeats = this.seats.reduce((sum, s) => sum + (s?.chips ?? 0), 0);
    let gone = 0;
    for (const v of this.departed.values()) gone += v;
    return onSeats + this.pot + gone;
  }

  /** A player's stack for settlement: their seat if still seated, otherwise what they left with. */
  finalChips(playerId: string): number {
    const seat = this.seatOf(playerId);
    if (seat) return seat.chips;
    return this.departed.get(playerId) ?? 0;
  }

  // ---------- internals ----------

  private allowedActionsFor(seat: Seat): ActionType[] {
    if (this.phase !== 'playing' || seat.status === 'packed') return [];
    const actions: ActionType[] = [];
    if (!seat.seen) actions.push('seen');
    if (this.turnSeat === seat.index) {
      actions.push('chaal', 'pack');
      if (seat.chips >= this.stake * (seat.seen ? 2 : 1) && this.stake < this.config.maxStake) actions.push('raise');
      if (this.activeSeats().length === 2 && seat.chips >= this.chaalCost(seat, this.stake)) actions.push('show');
    }
    return actions;
  }

  private chaalCost(seat: Seat, stake: number): number {
    return seat.seen ? stake * 2 : stake;
  }

  private payAndAdvance(seat: Seat, amount: number, _kind: 'chaal' | 'raise' | 'show'): ActionResult {
    if (seat.chips < amount) return { ok: false, error: 'INSUFFICIENT_CHIPS' };
    seat.chips -= amount;
    seat.contributed += amount;
    this.pot += amount;
    this.afterAction();
    return { ok: true };
  }

  private raise(seat: Seat, amount: number | undefined): ActionResult {
    if (!Number.isInteger(amount)) return { ok: false, error: 'INVALID_RAISE', message: 'raise needs an integer amount' };
    const n = amount as number;
    if (n <= this.stake || n > this.config.maxStake) {
      return { ok: false, error: 'INVALID_RAISE', message: `raise must be in (${this.stake}, ${this.config.maxStake}]` };
    }
    const cost = this.chaalCost(seat, n);
    if (seat.chips < cost) return { ok: false, error: 'INSUFFICIENT_CHIPS' };
    this.stake = n;
    return this.payAndAdvance(seat, cost, 'raise');
  }

  private show(seat: Seat): ActionResult {
    const active = this.activeSeats();
    if (active.length !== 2) return { ok: false, error: 'SHOW_NOT_ALLOWED', message: 'Show needs exactly two players' };
    const cost = this.chaalCost(seat, this.stake);
    if (seat.chips < cost) return { ok: false, error: 'INSUFFICIENT_CHIPS' };
    seat.chips -= cost;
    seat.contributed += cost;
    this.pot += cost;
    this.finishShowdown(active);
    return { ok: true };
  }

  private afterAction(): void {
    this.version++;
    const active = this.activeSeats();
    if (active.length === 1) {
      this.finishLastStanding(active[0]);
      return;
    }
    this.turnSeat = this.nextActiveSeat(this.turnSeat ?? this.dealer);
  }

  private finishLastStanding(winner: Seat): void {
    const share = this.pot;
    winner.chips += share;
    this.lastResult = {
      roundNumber: this.roundNumber,
      pot: share,
      winners: [{ seat: winner.index, playerId: winner.playerId, share }],
      revealed: [],
      reason: 'LAST_ONE_STANDING',
    };
    this.pot = 0;
    this.endRound();
  }

  private finishShowdown(participants: Seat[]): void {
    const evaluated = participants.map((seat) => ({ seat, hand: evaluateHand(seat.cards) }));
    let best = evaluated[0];
    for (const entry of evaluated.slice(1)) {
      if (compareHands(entry.hand, best.hand) > 0) best = entry;
    }
    const winners = evaluated.filter((e) => compareHands(e.hand, best.hand) === 0)
      .sort((a, b) => a.seat.index - b.seat.index);

    // Split evenly; the remainder goes to the earliest winner in seat order.
    const base = Math.floor(this.pot / winners.length);
    let remainder = this.pot - base * winners.length;
    const winnerRecords = winners.map((w) => {
      const share = base + (remainder > 0 ? 1 : 0);
      if (remainder > 0) remainder--;
      w.seat.chips += share;
      return { seat: w.seat.index, playerId: w.seat.playerId, share, hand: w.hand };
    });

    this.lastResult = {
      roundNumber: this.roundNumber,
      pot: this.pot,
      winners: winnerRecords,
      revealed: evaluated.map((e) => ({
        seat: e.seat.index, playerId: e.seat.playerId, cards: e.seat.cards.slice(), hand: e.hand,
      })),
      reason: 'SHOW',
    };
    this.pot = 0;
    this.endRound();
  }

  private endRound(): void {
    this.phase = 'roundOver';
    this.turnSeat = null;
    this.version++;
  }

  private activeSeats(): Seat[] {
    return this.seats.filter((s): s is Seat => s !== null && s.status === 'active');
  }

  /** Next seat after `from` (clockwise) that is still active in the round. */
  private nextActiveSeat(from: number): number {
    const n = this.seats.length;
    for (let step = 1; step <= n; step++) {
      const idx = (from + step) % n;
      const s = this.seats[idx];
      if (s && s.status === 'active') return idx;
    }
    throw new Error('No active seat to pass the turn to');
  }

  private nextSeatWithChips(from: number): number {
    const n = this.seats.length;
    for (let step = 1; step <= n; step++) {
      const idx = (from + step) % n;
      if (this.seats[idx]) return idx;
    }
    return from;
  }

  private assertChipConservation(): void {
    // Invariant checked in tests and at runtime: chips never appear or vanish.
    if (this.totalChipsInPlay() !== this.totalBuyIns) throw new Error('Chip conservation violated');
    for (const seat of this.seats) {
      if (seat && seat.chips < 0) throw new Error(`Seat ${seat.index} has negative chips`);
    }
  }
}

