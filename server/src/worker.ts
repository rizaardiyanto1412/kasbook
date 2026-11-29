import { DurableObject } from "cloudflare:workers";
import { createApp, createLedgerApp } from "./app.js";
import { OWNER, sqlBlobs, type Blobs, type Deps, type Platform, type Sql } from "./db.js";

// Cloudflare Workers entry. D1 holds the accounts and the owner's ledger (the data of a server that
// predates accounts stays where it was). Every other account gets a Durable Object of its own (class
// Ledger) with the same tables in its private SQLite storage. Receipt photos go to R2 when the RECEIPTS
// bucket is bound (under users/<id>/ for accounts), otherwise into the ledger's own `blobs` table.

interface Env {
  DB: D1Database;
  LEDGER: DurableObjectNamespace<Ledger>;
  RECEIPTS?: R2Bucket;
  API_TOKEN: string;
  /** "true" lets anyone create an account. Set it as a secret so deploys keep it. */
  ALLOW_SIGNUP?: string;
}

/** D1 and Durable Object SQL take no booleans or undefined. */
const bindable = (params: unknown[]) => params.map((p) => (p === undefined ? null : typeof p === "boolean" ? (p ? 1 : 0) : p));

function d1(db: D1Database): Sql {
  return {
    async all(query, ...params) {
      return (await db.prepare(query).bind(...bindable(params)).all()).results as any[];
    },
    async first(query, ...params) {
      return (await db.prepare(query).bind(...bindable(params)).first()) as any;
    },
    async run(query, ...params) {
      await db.prepare(query).bind(...bindable(params)).run();
    },
    async batch(statements) {
      if (statements.length) await db.batch(statements.map((s) => db.prepare(s.query).bind(...bindable(s.params))));
    },
  };
}

function doSql(storage: DurableObjectStorage): Sql {
  const exec = (query: string, params: unknown[]) => storage.sql.exec(query, ...(bindable(params) as SqlStorageValue[])).toArray();
  return {
    async all(query, ...params) {
      return exec(query, params) as any[];
    },
    async first(query, ...params) {
      return (exec(query, params)[0] ?? null) as any;
    },
    async run(query, ...params) {
      exec(query, params);
    },
    async batch(statements) {
      storage.transactionSync(() => {
        for (const s of statements) exec(s.query, s.params);
      });
    },
  };
}

function r2(bucket: R2Bucket, prefix = ""): Blobs {
  return {
    async put(key, body, contentType) {
      await bucket.put(prefix + key, body, { httpMetadata: { contentType } });
    },
    async get(key) {
      const obj = await bucket.get(prefix + key);
      return obj ? { body: obj.body, contentType: obj.httpMetadata?.contentType ?? "application/octet-stream" } : null;
    },
    async delete(key) {
      await bucket.delete(prefix + key);
    },
  };
}

/** One account's ledger. Reachable only through the Worker, which signs the caller in first. */
export class Ledger extends DurableObject<Env> {
  private app?: ReturnType<typeof createLedgerApp>;

  async fetch(req: Request): Promise<Response> {
    const userId = req.headers.get("x-moneybook-user") ?? "";
    if (!userId || userId === OWNER) return new Response("Bad request", { status: 400 });
    if (new URL(req.url).pathname === "/__drop") {
      if (this.env.RECEIPTS) {
        const prefix = `users/${userId}/`;
        let cursor: string | undefined;
        do {
          const page = await this.env.RECEIPTS.list({ prefix, cursor });
          if (page.objects.length) await this.env.RECEIPTS.delete(page.objects.map((o) => o.key));
          cursor = page.truncated ? page.cursor : undefined;
        } while (cursor);
      }
      await this.ctx.storage.deleteAll();
      this.app = undefined;
      return Response.json({ ok: true });
    }
    if (!this.app) {
      const sql = doSql(this.ctx.storage);
      const deps: Deps = { sql, blobs: this.env.RECEIPTS ? r2(this.env.RECEIPTS, `users/${userId}/`) : sqlBlobs(sql) };
      this.app = createLedgerApp(() => deps);
    }
    return this.app.fetch(req);
  }
}

// One D1 wrapper and owner ledger per isolate, so migrations run once.
let cached: { db: D1Database; sql: Sql; owner: ReturnType<typeof createLedgerApp> } | undefined;

const app = createApp((c): Platform => {
  const env = c.env as Env;
  if (!cached || cached.db !== env.DB) {
    const sql = d1(env.DB);
    const deps: Deps = { sql, blobs: env.RECEIPTS ? r2(env.RECEIPTS) : sqlBlobs(sql) };
    cached = { db: env.DB, sql, owner: createLedgerApp(() => deps) };
  }
  const { sql, owner } = cached;
  const stub = (userId: string) => env.LEDGER.get(env.LEDGER.idFromName(userId));
  const tagged = (req: Request, userId: string) => {
    const out = new Request(req);
    out.headers.set("x-moneybook-user", userId);
    return out;
  };
  return {
    central: sql,
    ownerToken: env.API_TOKEN ?? "",
    allowSignup: env.ALLOW_SIGNUP === "true",
    async ledger(userId, req) {
      if (userId === OWNER) return owner.fetch(req);
      return stub(userId).fetch(tagged(req, userId));
    },
    async dropLedger(userId) {
      if (userId === OWNER) throw new Error("The owner's ledger can't be dropped");
      const res = await stub(userId).fetch(tagged(new Request("https://ledger/__drop", { method: "POST" }), userId));
      if (!res.ok) throw new Error(`Could not delete the account's data (${res.status})`);
    },
  };
});

export default app;
