import http from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';
import { randomBytes, randomInt as cryptoRandomInt, randomUUID } from 'node:crypto';
import { TokenService } from './auth.js';
import { WalletStore } from './store/wallet.js';
import { Hub } from './online/hub.js';
import { DEFAULT_MATCH_CONFIG, MatchConfig } from './online/match.js';
import { Scheduler, SystemScheduler } from './time.js';

export const STARTING_POINTS = 10_000;
const MAX_BODY_BYTES = 4096;

export interface AppOptions {
  readonly wallet: WalletStore;
  readonly tokens: TokenService;
  readonly scheduler?: Scheduler;
  readonly matchConfig?: Partial<MatchConfig>;
  readonly random?: () => number;
}

export interface App {
  readonly server: http.Server;
  readonly hub: Hub;
  close(): Promise<void>;
}

export function createApp(opts: AppOptions): App {
  const scheduler = opts.scheduler ?? new SystemScheduler();
  const matchConfig: MatchConfig = { ...DEFAULT_MATCH_CONFIG, ...opts.matchConfig };
  const names = new Map<string, string>();
  const random = opts.random ?? (() => (cryptoRandomInt(1_000_000_000) / 1_000_000_000));

  const hub = new Hub({
    wallet: opts.wallet,
    scheduler,
    randomInt: (max) => cryptoRandomInt(max),
    random,
    matchConfig,
    displayNameOf: (userId) => names.get(userId) ?? 'Player',
  });

  const server = http.createServer(async (req, res) => {
    try {
      await route(req, res);
    } catch {
      sendJson(res, 500, { error: 'INTERNAL' });
    }
  });

  async function route(req: http.IncomingMessage, res: http.ServerResponse): Promise<void> {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (req.method === 'GET' && url.pathname === '/health') {
      return sendJson(res, 200, { ok: true, activeMatches: hub.activeMatchCount() });
    }
    if (req.method === 'POST' && url.pathname === '/api/guest') {
      await readBody(req); // drains the body; the endpoint takes no input
      const userId = randomUUID();
      names.set(userId, `Player${randomBytes(2).readUInt16BE(0) % 10000}`);
      await opts.wallet.createAccount(userId, STARTING_POINTS);
      return sendJson(res, 201, { userId, token: opts.tokens.issue(userId), startingPoints: STARTING_POINTS });
    }
    if (req.method === 'GET' && url.pathname === '/api/me') {
      const claims = authenticate(req);
      if (!claims) return sendJson(res, 401, { error: 'UNAUTHORIZED' });
      const balance = await opts.wallet.getBalance(claims.userId);
      if (balance === null) return sendJson(res, 404, { error: 'NO_ACCOUNT' });
      return sendJson(res, 200, { userId: claims.userId, name: names.get(claims.userId) ?? 'Player', balance });
    }
    if (req.method === 'GET' && url.pathname === '/api/history') {
      const claims = authenticate(req);
      if (!claims) return sendJson(res, 401, { error: 'UNAUTHORIZED' });
      const entries = await opts.wallet.history(claims.userId, 50);
      return sendJson(res, 200, { entries });
    }
    sendJson(res, 404, { error: 'NOT_FOUND' });
  }

  function authenticate(req: http.IncomingMessage): { userId: string } | null {
    const header = req.headers.authorization ?? '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : '';
    return token ? opts.tokens.verify(token) : null;
  }

  const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });
  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (url.pathname !== '/ws') {
      socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
      socket.destroy();
      return;
    }
    const claims = opts.tokens.verify(url.searchParams.get('token') ?? '');
    if (!claims) {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      socket.destroy();
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      wss.emit('connection', ws, claims.userId);
    });
  });

  wss.on('connection', (ws: WebSocket, userId: string) => {
    hub.attach(userId, ws);
    ws.on('message', (data) => {
      void hub.handleMessage(userId, data.toString());
    });
    ws.on('close', () => hub.detach(userId, ws));
    ws.on('error', () => hub.detach(userId, ws));
  });

  return {
    server,
    hub,
    close: () => new Promise<void>((resolve) => {
      for (const client of wss.clients) client.terminate();
      wss.close();
      server.close(() => resolve());
    }),
  };
}

function sendJson(res: http.ServerResponse, status: number, body: unknown): void {
  res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
  res.end(JSON.stringify(body));
}

function readBody(req: http.IncomingMessage): Promise<void> {
  return new Promise((resolve, reject) => {
    let size = 0;
    req.on('data', (chunk: Buffer) => {
      size += chunk.length;
      if (size > MAX_BODY_BYTES) {
        reject(new Error('body too large'));
        req.destroy();
      }
    });
    req.on('end', () => resolve());
    req.on('error', reject);
  });
}
