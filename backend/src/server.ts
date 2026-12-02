import pg from 'pg';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { createApp } from './app.js';
import { TokenService } from './auth.js';
import { MemoryWalletStore, WalletStore } from './store/wallet.js';
import { PostgresWalletStore } from './store/postgres.js';

// Configuration comes only from the environment. Nothing secret is stored in the repository.
const port = Number(process.env.PORT ?? 8080);
const secret = process.env.TP_AUTH_SECRET ?? '';
const databaseUrl = process.env.DATABASE_URL ?? '';

if (secret.length < 32) {
  console.error('TP_AUTH_SECRET must be set to at least 32 characters.');
  process.exit(1);
}

let wallet: WalletStore;
if (databaseUrl) {
  const pool = new pg.Pool({ connectionString: databaseUrl, max: 10, ssl: process.env.DATABASE_SSL === 'false' ? false : { rejectUnauthorized: true } });
  const here = dirname(fileURLToPath(import.meta.url));
  const schema = readFileSync(join(here, '..', 'db', 'schema.sql'), 'utf8');
  await pool.query(schema);
  wallet = new PostgresWalletStore(pool);
} else {
  if (process.env.NODE_ENV === 'production') {
    console.error('DATABASE_URL is required in production; refusing to store points in memory.');
    process.exit(1);
  }
  console.warn('DATABASE_URL not set: using in-memory wallet (development only).');
  wallet = new MemoryWalletStore();
}

const app = createApp({ wallet, tokens: new TokenService(secret) });
app.server.listen(port, () => console.log(`Teen Patti backend listening on :${port}`));

const shutdown = async () => {
  await app.close();
  process.exit(0);
};
process.on('SIGTERM', () => void shutdown());
process.on('SIGINT', () => void shutdown());
