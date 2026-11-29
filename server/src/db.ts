// Runtime-neutral storage interfaces. The Worker backs them with D1 + R2,
// the VPS/Node entry with node:sqlite + the filesystem.

export interface Sql {
  all<T = Record<string, unknown>>(query: string, ...params: unknown[]): Promise<T[]>;
  first<T = Record<string, unknown>>(query: string, ...params: unknown[]): Promise<T | null>;
  run(query: string, ...params: unknown[]): Promise<void>;
  /** Runs statements atomically. */
  batch(statements: { query: string; params: unknown[] }[]): Promise<void>;
}

export interface Blob {
  body: ArrayBuffer | ReadableStream;
  contentType: string;
}

export interface Blobs {
  put(key: string, body: ArrayBuffer, contentType: string): Promise<void>;
  get(key: string): Promise<Blob | null>;
  delete(key: string): Promise<void>;
}

/** One user's ledger: their tables and their receipt photos. */
export interface Deps {
  sql: Sql;
  blobs: Blobs;
}

/** The account id of the server owner: the first account, reached with the API_TOKEN. Its ledger lives in the main database. */
export const OWNER = "owner";

/** What the runtime gives the app: the shared accounts database and a way to reach each user's ledger. */
export interface Platform {
  /** Accounts, sessions and API tokens. */
  central: Sql;
  /** The owner's API token (API_TOKEN). */
  ownerToken: string;
  /** When true, anyone can create an account. */
  allowSignup: boolean;
  /** Handles a ledger request (REST or MCP) for one user. */
  ledger(userId: string, req: Request): Promise<Response>;
  /** Deletes all of one user's ledger data and receipts. Never called for the owner. */
  dropLedger(userId: string): Promise<void>;
}

/** Each user's data: the same tables in a database of its own. */
export const SCHEMA = `
CREATE TABLE IF NOT EXISTS account_groups (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'asset',
  sort INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS accounts (
  id TEXT PRIMARY KEY,
  group_id TEXT NOT NULL,
  name TEXT NOT NULL,
  initial_balance REAL NOT NULL DEFAULT 0,
  currency TEXT,
  include_in_totals INTEGER NOT NULL DEFAULT 1,
  hidden INTEGER NOT NULL DEFAULT 0,
  note TEXT NOT NULL DEFAULT '',
  sort INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS categories (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  name TEXT NOT NULL,
  icon TEXT NOT NULL DEFAULT '',
  parent_id TEXT,
  sort INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS transactions (
  id TEXT PRIMARY KEY,
  type TEXT NOT NULL,
  date TEXT NOT NULL,
  amount REAL NOT NULL,
  account_id TEXT NOT NULL,
  to_account_id TEXT,
  category_id TEXT,
  note TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  receipt TEXT,
  source TEXT NOT NULL DEFAULT 'app',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_tx_date ON transactions(date);
CREATE INDEX IF NOT EXISTS idx_tx_updated ON transactions(updated_at);
CREATE TABLE IF NOT EXISTS budgets (
  id TEXT PRIMARY KEY,
  category_id TEXT,
  month TEXT,
  amount REAL NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS blobs (
  key TEXT PRIMARY KEY,
  content_type TEXT NOT NULL,
  data BLOB NOT NULL
);
CREATE TABLE IF NOT EXISTS settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
`;

/**
 * The shared accounts database. On a server that predates accounts, `auth` holds the single login and
 * `sessions` has no user_id; auth.migrateCentral() moves both to the owner.
 */
export const CENTRAL_SCHEMA = `
CREATE TABLE IF NOT EXISTS auth (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  email TEXT UNIQUE,
  password TEXT,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  label TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  last_used INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS api_tokens (
  token_hash TEXT PRIMARY KEY,
  token TEXT NOT NULL,
  user_id TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_api_tokens_user ON api_tokens(user_id);
CREATE TABLE IF NOT EXISTS throttle (
  key TEXT PRIMARY KEY,
  n INTEGER NOT NULL,
  since INTEGER NOT NULL
);
`;

export function schemaStatements(schema = SCHEMA): string[] {
  return schema.split(";").map((s) => s.trim()).filter(Boolean);
}

/** Receipt photos in a `blobs` table of the ledger database (rows are capped at about 2 MB). */
export function sqlBlobs(sql: Sql): Blobs {
  return {
    async put(key, body, contentType) {
      if (body.byteLength > 1_900_000) throw new BlobTooLarge();
      await sql.run("INSERT OR REPLACE INTO blobs (key, content_type, data) VALUES (?,?,?)", key, contentType, body);
    },
    async get(key) {
      const row = await sql.first<{ content_type: string; data: number[] | ArrayBuffer | Uint8Array }>("SELECT content_type, data FROM blobs WHERE key=?", key);
      if (!row) return null;
      const d = row.data;
      const data = d instanceof ArrayBuffer ? d : d instanceof Uint8Array ? d.slice().buffer : new Uint8Array(d).buffer;
      return { body: data, contentType: row.content_type };
    },
    async delete(key) {
      await sql.run("DELETE FROM blobs WHERE key=?", key);
    },
  };
}

export class BlobTooLarge extends Error {
  constructor() {
    super("Receipt too large for database storage (max ~1.9 MB); enable R2 or shrink the photo");
  }
}
