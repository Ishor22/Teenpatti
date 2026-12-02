-- Teen Patti persistent schema (PostgreSQL 14+).
-- Virtual game points only. No real-money fields exist anywhere in this schema.

CREATE TABLE IF NOT EXISTS accounts (
  user_id     TEXT PRIMARY KEY,
  balance     BIGINT NOT NULL CHECK (balance >= 0),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Append-only ledger. Every balance change is one row. idempotency_key prevents duplicate transactions.
CREATE TABLE IF NOT EXISTS ledger (
  id               UUID PRIMARY KEY,
  idempotency_key  TEXT NOT NULL UNIQUE,
  user_id          TEXT NOT NULL REFERENCES accounts(user_id),
  amount           BIGINT NOT NULL CHECK (amount <> 0),
  reason           TEXT NOT NULL,
  match_id         TEXT,
  balance_after    BIGINT NOT NULL CHECK (balance_after >= 0),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ledger_user_time ON ledger (user_id, created_at DESC);

-- Match records for game history. Hotspot matches are never written here.
CREATE TABLE IF NOT EXISTS matches (
  id          TEXT PRIMARY KEY,
  mode        TEXT NOT NULL CHECK (mode IN ('online_bot', 'online_human')),
  has_bot     BOOLEAN NOT NULL,
  boot        BIGINT NOT NULL,
  buy_in      BIGINT NOT NULL,
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at    TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS match_players (
  match_id     TEXT NOT NULL REFERENCES matches(id),
  user_id      TEXT NOT NULL REFERENCES accounts(user_id),
  final_chips  BIGINT NOT NULL CHECK (final_chips >= 0),
  net          BIGINT NOT NULL,
  PRIMARY KEY (match_id, user_id)
);
