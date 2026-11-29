import fs from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import { createLedgerApp } from "./app.js";
import { OWNER, type Blobs, type Platform, type Sql } from "./db.js";

// node:sqlite + filesystem implementations of the storage interfaces.

export function sqlite(file: string): Sql & { close(): void } {
  const db = new DatabaseSync(file);
  db.exec("PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000;");
  const p = (params: unknown[]) => params as any[];
  return {
    async all(query, ...params) {
      return db.prepare(query).all(...p(params)) as any[];
    },
    async first(query, ...params) {
      return (db.prepare(query).get(...p(params)) as any) ?? null;
    },
    async run(query, ...params) {
      db.prepare(query).run(...p(params));
    },
    async batch(statements) {
      db.exec("BEGIN");
      try {
        for (const s of statements) db.prepare(s.query).run(...p(s.params));
        db.exec("COMMIT");
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      }
    },
    close() {
      db.close();
    },
  };
}

export function disk(root: string): Blobs {
  const resolve = (key: string) => {
    const full = path.resolve(root, key);
    if (!full.startsWith(root + path.sep)) throw new Error("Invalid key");
    return full;
  };
  return {
    async put(key, body, contentType) {
      const file = resolve(key);
      fs.mkdirSync(path.dirname(file), { recursive: true });
      fs.writeFileSync(file, Buffer.from(body));
      fs.writeFileSync(file + ".type", contentType);
    },
    async get(key) {
      const file = resolve(key);
      if (!fs.existsSync(file)) return null;
      const contentType = fs.existsSync(file + ".type") ? fs.readFileSync(file + ".type", "utf8") : "application/octet-stream";
      const buf = fs.readFileSync(file);
      return { body: buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength) as ArrayBuffer, contentType };
    },
    async delete(key) {
      fs.rmSync(resolve(key), { force: true });
      fs.rmSync(resolve(key) + ".type", { force: true });
    },
  };
}

/**
 * Accounts in DATA_DIR/moneybook.db. The owner's ledger shares that file (and DATA_DIR/receipts), as on a
 * single-user server; every other account gets DATA_DIR/users/<id>/ledger.db and its own receipts folder.
 */
export function nodePlatform(dataDir: string, opts: { ownerToken: string; allowSignup: boolean; central?: ReturnType<typeof sqlite> }): Platform {
  const central = opts.central ?? sqlite(path.join(dataDir, "moneybook.db"));
  const ledgers = new Map<string, { app: ReturnType<typeof createLedgerApp>; close(): void }>();
  const userDir = (id: string) => {
    if (!/^[0-9a-f-]{36}$/.test(id)) throw new Error("Invalid account id");
    return path.join(dataDir, "users", id);
  };
  const open = (id: string) => {
    let l = ledgers.get(id);
    if (!l) {
      if (id === OWNER) {
        const deps = { sql: central, blobs: disk(dataDir) };
        l = { app: createLedgerApp(() => deps), close() {} };
      } else {
        const dir = userDir(id);
        fs.mkdirSync(dir, { recursive: true });
        const sql = sqlite(path.join(dir, "ledger.db"));
        const deps = { sql, blobs: disk(dir) };
        l = { app: createLedgerApp(() => deps), close: () => sql.close() };
      }
      ledgers.set(id, l);
    }
    return l;
  };
  return {
    central,
    ownerToken: opts.ownerToken,
    allowSignup: opts.allowSignup,
    async ledger(userId, req) {
      return open(userId).app.fetch(req);
    },
    async dropLedger(userId) {
      if (userId === OWNER) throw new Error("The owner's ledger can't be dropped");
      ledgers.get(userId)?.close();
      ledgers.delete(userId);
      fs.rmSync(userDir(userId), { recursive: true, force: true });
    },
  };
}
