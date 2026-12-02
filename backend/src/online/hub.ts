import { randomUUID } from 'node:crypto';
import type { WebSocket } from 'ws';
import { Matchmaker, LobbyState, StartedMatch, MAX_HUMANS } from './matchmaker.js';
import { Match, MatchConfig } from './match.js';
import { Scheduler } from '../time.js';
import { WalletStore } from '../store/wallet.js';
import { RandomInt } from '../rules/cards.js';
import { GameAction } from '../game/table.js';

export interface HubDeps {
  readonly wallet: WalletStore;
  readonly scheduler: Scheduler;
  readonly randomInt: RandomInt;
  readonly random: () => number;
  readonly matchConfig: MatchConfig;
  readonly displayNameOf: (userId: string) => string;
}

/** Keeps the socket connections, lobby and active matches together. Every message is validated here. */
export class Hub {
  private sockets = new Map<string, Set<WebSocket>>();
  private matches = new Map<string, Match>();
  private userMatch = new Map<string, string>();
  private leaveTimers = new Map<string, ReturnType<typeof setTimeout>>();
  readonly matchmaker: Matchmaker;

  constructor(private readonly deps: HubDeps) {
    this.matchmaker = new Matchmaker(deps.scheduler, {
      onState: (state, recipients) => recipients.forEach((u) => this.send(u, { type: 'queue.state', state: publicLobby(state) })),
      onStart: (m) => void this.startMatch(m),
    });
  }

  attach(userId: string, socket: WebSocket): void {
    const set = this.sockets.get(userId) ?? new Set<WebSocket>();
    set.add(socket);
    this.sockets.set(userId, set);
    const pending = this.leaveTimers.get(userId);
    if (pending) {
      clearTimeout(pending);
      this.leaveTimers.delete(userId);
    }
    void this.deps.wallet.getBalance(userId).then((balance) => {
      this.send(userId, { type: 'hello', userId, balance, maxHumans: MAX_HUMANS, buyIn: this.deps.matchConfig.buyIn });
    });
    const matchId = this.userMatch.get(userId);
    if (matchId) {
      const match = this.matches.get(matchId);
      if (match) this.send(userId, { type: 'match.state', matchId, view: match.viewFor(userId), resumed: true });
    } else if (this.matchmaker.isWaiting(userId)) {
      this.send(userId, { type: 'queue.state', state: publicLobby(this.matchmaker.state()) });
    }
  }

  detach(userId: string, socket: WebSocket): void {
    const set = this.sockets.get(userId);
    if (!set) return;
    set.delete(socket);
    if (set.size > 0) return;
    this.sockets.delete(userId);
    // Brief grace period so a flaky network does not drop a player out of the lobby.
    if (this.matchmaker.isWaiting(userId)) {
      const t = setTimeout(() => {
        this.leaveTimers.delete(userId);
        if (!this.sockets.has(userId)) this.matchmaker.leave(userId);
      }, 15_000);
      this.leaveTimers.set(userId, t);
    }
  }

  async handleMessage(userId: string, raw: string): Promise<void> {
    let msg: Record<string, unknown>;
    try {
      msg = JSON.parse(raw) as Record<string, unknown>;
    } catch {
      return this.error(userId, 'BAD_JSON', 'Message is not valid JSON');
    }
    switch (msg.type) {
      case 'ping':
        return this.send(userId, { type: 'pong', serverTime: this.deps.scheduler.now() });
      case 'queue.join':
        return this.queueJoin(userId);
      case 'queue.leave':
        this.matchmaker.leave(userId);
        return;
      case 'table.action':
        return this.tableAction(userId, msg);
      default:
        return this.error(userId, 'UNKNOWN_MESSAGE', `Unknown message type ${String(msg.type)}`);
    }
  }

  // ---------- handlers ----------

  private async queueJoin(userId: string): Promise<void> {
    if (this.userMatch.has(userId)) return this.error(userId, 'ALREADY_IN_MATCH', 'Finish your current match first');
    const balance = await this.deps.wallet.getBalance(userId);
    if (balance === null) return this.error(userId, 'NO_ACCOUNT', 'Account not found');
    if (balance < this.deps.matchConfig.buyIn) {
      return this.error(userId, 'INSUFFICIENT_POINTS', `Need ${this.deps.matchConfig.buyIn} points to play online`);
    }
    const joined = this.matchmaker.join({ userId, name: this.deps.displayNameOf(userId) });
    if (!joined) this.error(userId, 'ALREADY_QUEUED', 'Already searching for a match');
  }

  private async tableAction(userId: string, msg: Record<string, unknown>): Promise<void> {
    const matchId = typeof msg.matchId === 'string' ? msg.matchId : '';
    const actionId = typeof msg.actionId === 'string' && msg.actionId.length > 0 && msg.actionId.length <= 128 ? msg.actionId : '';
    const action = parseAction(msg.action);
    const expectedVersion = Number.isInteger(msg.expectedVersion) ? (msg.expectedVersion as number) : undefined;
    if (!actionId) return this.error(userId, 'BAD_ACTION_ID', 'actionId is required (max 128 chars)');
    if (!action) return this.error(userId, 'BAD_ACTION', 'Unknown or malformed action');
    const match = this.matches.get(matchId);
    if (!match || this.userMatch.get(userId) !== matchId) return this.error(userId, 'NOT_IN_MATCH', 'You are not in this match');
    const result = match.handleAction(userId, action, actionId, expectedVersion);
    this.send(userId, { type: 'action.result', actionId, ...result });
  }

  // ---------- matches ----------

  private async startMatch(started: StartedMatch): Promise<void> {
    const id = randomUUID();
    const humans = started.humans;
    const match = new Match(id, humans, started.hasBot, this.deps.matchConfig, {
      wallet: this.deps.wallet,
      scheduler: this.deps.scheduler,
      randomInt: this.deps.randomInt,
      random: this.deps.random,
      send: (userId, message) => this.send(userId, message),
      onFinished: (matchId) => this.finishMatch(matchId),
    });
    for (const h of humans) this.userMatch.set(h.userId, id);
    this.matches.set(id, match);
    const ok = await match.start();
    if (!ok) this.finishMatch(id);
  }

  private finishMatch(matchId: string): void {
    const match = this.matches.get(matchId);
    if (!match) return;
    for (const u of match.humanIds()) {
      if (this.userMatch.get(u) === matchId) this.userMatch.delete(u);
    }
    match.dispose();
    this.matches.delete(matchId);
  }

  // ---------- transport ----------

  send(userId: string, message: unknown): void {
    const set = this.sockets.get(userId);
    if (!set) return;
    const data = JSON.stringify(message);
    for (const socket of set) {
      if (socket.readyState === socket.OPEN) socket.send(data);
    }
  }

  private error(userId: string, code: string, message: string): void {
    this.send(userId, { type: 'error', code, message });
  }

  activeMatchCount(): number {
    return this.matches.size;
  }
}

function publicLobby(state: LobbyState) {
  return {
    phase: state.phase,
    humanCount: state.humans.length,
    botAdded: state.botAdded,
    countdownEndsAt: state.countdownEndsAt,
    serverTime: state.serverTime,
  };
}

/** Validates the action shape from the client. Unknown fields are dropped. */
export function parseAction(value: unknown): GameAction | null {
  if (typeof value !== 'object' || value === null) return null;
  const v = value as { type?: unknown; amount?: unknown };
  const allowed = ['seen', 'chaal', 'raise', 'pack', 'show'];
  if (typeof v.type !== 'string' || !allowed.includes(v.type)) return null;
  if (v.type === 'raise') {
    if (!Number.isSafeInteger(v.amount)) return null;
    return { type: 'raise', amount: v.amount as number };
  }
  return { type: v.type as GameAction['type'] };
}
