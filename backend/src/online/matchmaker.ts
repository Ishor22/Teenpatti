import { Scheduler, TimerHandle } from '../time.js';

/**
 * Online matchmaking with server-side timers only (the phone's clock is never trusted).
 *
 *  1. A player joins. A 10 s search window opens (if none is open).
 *  2. Any other human who joins during the window is seated with them.
 *  3. When the window ends:
 *       - 2+ humans  -> start immediately with humans only. No bot is ever added.
 *       - 1 human    -> add exactly ONE bot and open a 5 s countdown, then start.
 *  4. If a human joins during the bot countdown, the bot is removed and the match
 *     starts at the countdown's end with humans only.
 *  5. Five humans start the match at once.
 * There is never more than one bot per match.
 */
export const SEARCH_WINDOW_MS = 10_000;
export const BOT_COUNTDOWN_MS = 5_000;
export const MAX_HUMANS = 5;

export type LobbyPhase = 'idle' | 'searching' | 'botCountdown';

export interface LobbyPlayer {
  readonly userId: string;
  readonly name: string;
}

export interface LobbyState {
  phase: LobbyPhase;
  humans: string[];
  botAdded: boolean;
  /** Server clock (ms since epoch) at which the current countdown finishes. */
  countdownEndsAt: number | null;
  serverTime: number;
}

export interface StartedMatch {
  readonly humans: LobbyPlayer[];
  readonly hasBot: boolean;
}

export interface MatchmakerEvents {
  onState(state: LobbyState, recipients: string[]): void;
  onStart(match: StartedMatch): void;
}

export class Matchmaker {
  private players: LobbyPlayer[] = [];
  private phase: LobbyPhase = 'idle';
  private botAdded = false;
  private countdownEndsAt: number | null = null;
  private timer: TimerHandle | null = null;

  constructor(private readonly scheduler: Scheduler, private readonly events: MatchmakerEvents) {}

  /** Returns false if the player is already waiting in the lobby. */
  join(player: LobbyPlayer): boolean {
    if (this.players.some((p) => p.userId === player.userId)) return false;

    if (this.phase === 'idle') this.openSearch();

    this.players.push(player);

    if (this.phase === 'botCountdown') {
      // A real human arrived: the bot is cancelled and the match is humans only.
      this.botAdded = false;
    }

    if (this.players.length >= MAX_HUMANS) {
      this.startNow();
      return true;
    }
    this.broadcast();
    return true;
  }

  /** Leaving removes the player; an empty lobby cancels all timers. */
  leave(userId: string): void {
    const before = this.players.length;
    this.players = this.players.filter((p) => p.userId !== userId);
    if (this.players.length === before) return;
    if (this.players.length === 0) {
      this.reset();
      return;
    }
    // A countdown must never start a human-only match alone: restore the single bot.
    if (this.phase === 'botCountdown' && this.players.length < 2) this.botAdded = true;
    this.broadcast();
  }

  state(): LobbyState {
    return {
      phase: this.phase,
      humans: this.players.map((p) => p.userId),
      botAdded: this.botAdded,
      countdownEndsAt: this.countdownEndsAt,
      serverTime: this.scheduler.now(),
    };
  }

  isWaiting(userId: string): boolean {
    return this.players.some((p) => p.userId === userId);
  }

  // ---------- internals ----------

  private openSearch(): void {
    this.phase = 'searching';
    this.countdownEndsAt = this.scheduler.now() + SEARCH_WINDOW_MS;
    this.timer = this.scheduler.setTimeout(() => this.onSearchEnded(), SEARCH_WINDOW_MS);
  }

  private onSearchEnded(): void {
    this.timer = null;
    if (this.players.length >= 2) {
      this.startNow();
      return;
    }
    // Exactly one human: add the single permitted bot and count down.
    this.phase = 'botCountdown';
    this.botAdded = true;
    this.countdownEndsAt = this.scheduler.now() + BOT_COUNTDOWN_MS;
    this.timer = this.scheduler.setTimeout(() => this.startNow(), BOT_COUNTDOWN_MS);
    this.broadcast();
  }

  private startNow(): void {
    if (this.timer) this.scheduler.clearTimeout(this.timer);
    this.timer = null;
    const humans = this.players.slice();
    const hasBot = this.botAdded && humans.length < 2;
    this.countdownEndsAt = null;
    this.botAdded = false;
    // The players now belong to the match; the lobby is cleared for the next search.
    this.players = [];
    this.phase = 'idle';
    this.events.onStart({ humans, hasBot });
  }

  private reset(): void {
    if (this.timer) this.scheduler.clearTimeout(this.timer);
    this.timer = null;
    this.players = [];
    this.phase = 'idle';
    this.botAdded = false;
    this.countdownEndsAt = null;
  }

  private broadcast(): void {
    const state = this.state();
    this.events.onState(state, this.players.map((p) => p.userId));
  }
}
