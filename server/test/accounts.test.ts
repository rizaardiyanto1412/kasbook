import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { createApp } from "../src/app.js";
import { hashPassword } from "../src/auth.js";
import { nodePlatform, sqlite } from "../src/node-adapters.js";

const OWNER_TOKEN = "owner-token";

function server(opts: { allowSignup?: boolean; dir?: string; central?: ReturnType<typeof sqlite> } = {}) {
  const dir = opts.dir ?? fs.mkdtempSync(path.join(os.tmpdir(), "moneybook-acct-"));
  const platform = nodePlatform(dir, { ownerToken: OWNER_TOKEN, allowSignup: opts.allowSignup ?? true, central: opts.central ?? sqlite(":memory:") });
  const app = createApp(() => platform);
  let n = 0;
  const call = async (method: string, url: string, token: string, body?: unknown, headers: Record<string, string> = {}) => {
    const res = await app.request(url, {
      method,
      headers: {
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        "Content-Type": "application/json",
        // A different address per request, so the per-IP sign-up limit doesn't get in the way.
        "x-forwarded-for": headers["x-forwarded-for"] ?? `10.0.0.${++n}`,
        ...headers,
      },
      body: (body === undefined ? undefined : body instanceof Uint8Array ? body : JSON.stringify(body)) as any,
    });
    const text = await res.text();
    let json: any;
    try { json = JSON.parse(text); } catch { json = text; }
    return { status: res.status, json };
  };
  const signUp = async (email: string, password = "password1") => {
    const r = await call("POST", "/api/auth/register", "", { email, password });
    assert.equal(r.status, 201, JSON.stringify(r.json));
    return r.json.session as string;
  };
  return { app, dir, call, signUp };
}

test("sign-up is closed unless the server allows it", async () => {
  const { call } = server({ allowSignup: false });
  assert.equal((await call("GET", "/api/auth/status", "")).json.signup, false);
  const r = await call("POST", "/api/auth/register", "", { email: "a@example.com", password: "password1" });
  assert.equal(r.status, 403);
});

test("sign-up validates, rejects duplicates, and is rate limited per address", async () => {
  const { call, signUp } = server();
  assert.equal((await call("GET", "/api/auth/status", "")).json.signup, true);
  assert.equal((await call("POST", "/api/auth/register", "", { email: "nope", password: "password1" })).status, 400);
  assert.equal((await call("POST", "/api/auth/register", "", { email: "a@example.com", password: "short" })).status, 400);
  await signUp("a@example.com");
  const dup = await call("POST", "/api/auth/register", "", { email: " A@Example.com ", password: "password1" });
  assert.equal(dup.status, 409);

  const ip = { "x-forwarded-for": "203.0.113.9" };
  for (let i = 0; i < 5; i++) {
    assert.equal((await call("POST", "/api/auth/register", "", { email: `r${i}@example.com`, password: "password1" }, ip)).status, 201);
  }
  assert.equal((await call("POST", "/api/auth/register", "", { email: "r9@example.com", password: "password1" }, ip)).status, 429);
});

test("each account sees only its own data", async () => {
  const { call, signUp } = server();
  const a = await signUp("a@example.com");
  const b = await signUp("b@example.com");

  const tx = await call("POST", "/api/transactions", a, { amount: 12, category: "Food", note: "A's lunch" });
  assert.equal(tx.status, 201, JSON.stringify(tx.json));
  await call("POST", "/api/accounts", a, { name: "A's bank", group: "Accounts" });
  await call("PATCH", "/api/settings", a, { currency: "IDR" });

  // B starts with an empty, freshly seeded ledger.
  assert.deepEqual((await call("GET", "/api/transactions", b)).json, []);
  assert.equal((await call("GET", `/api/transactions/${tx.json.id}`, b)).status, 404);
  assert.equal((await call("PATCH", `/api/transactions/${tx.json.id}`, b, { amount: 1 })).status, 404);
  assert.equal((await call("DELETE", `/api/transactions/${tx.json.id}`, b)).status, 404);
  const bSync = (await call("GET", "/api/sync?since=0", b)).json;
  assert.equal(bSync.transactions.length, 0);
  assert.ok(!bSync.accounts.some((x: any) => x.name === "A's bank"));
  assert.equal((await call("GET", "/api/settings", b)).json.currency, "USD");

  // A still has everything, untouched by B's attempts.
  const aList = (await call("GET", "/api/transactions", a)).json;
  assert.equal(aList.length, 1);
  assert.equal(aList[0].amount, 12);
  assert.equal((await call("GET", "/api/settings", a)).json.currency, "IDR");

  // The owner's ledger is separate from both.
  assert.deepEqual((await call("GET", "/api/transactions", OWNER_TOKEN)).json, []);
  await call("POST", "/api/transactions", OWNER_TOKEN, { amount: 99 });
  assert.equal((await call("GET", "/api/transactions", a)).json.length, 1);
});

test("receipts belong to their account", async () => {
  const { call, signUp } = server();
  const a = await signUp("a@example.com");
  const b = await signUp("b@example.com");
  const { json: tx } = await call("POST", "/api/transactions", a, { amount: 3 });
  const png = new Uint8Array([137, 80, 78, 71, 9, 9]);
  const up = await call("POST", `/api/transactions/${tx.id}/receipt`, a, png, { "Content-Type": "image/png" });
  assert.equal(up.status, 200, JSON.stringify(up.json));
  const url = `/api/${up.json.receipt}`;
  assert.equal((await call("GET", url, a)).status, 200);
  assert.equal((await call("GET", url, b)).status, 404);
  assert.equal((await call("GET", url, OWNER_TOKEN)).status, 404);
});

test("every account has its own API token for MCP", async () => {
  const { app, call, signUp } = server();
  const a = await signUp("a@example.com");
  const b = await signUp("b@example.com");
  const tokenA = (await call("POST", "/api/auth/api-token", a, { password: "password1" })).json.token as string;
  const tokenB = (await call("POST", "/api/auth/api-token", b, { password: "password1" })).json.token as string;
  assert.match(tokenA, /^mb_/);
  assert.notEqual(tokenA, tokenB);
  assert.equal((await call("POST", "/api/auth/api-token", tokenA, {})).json.token, tokenA);

  const mcp = async (token: string, name: string, args: unknown) => {
    const res = await app.request(`/mcp/${token}`, {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } }),
    });
    return (await res.json() as any).result;
  };
  assert.equal((await mcp(tokenA, "add_transaction", { amount: 7, note: "Coffee" })).isError, undefined);
  assert.equal((await mcp(tokenA, "list_transactions", {})).structuredContent.items.length, 1);
  assert.equal((await mcp(tokenB, "list_transactions", {})).structuredContent.items.length, 0);
  assert.equal((await mcp(OWNER_TOKEN, "list_transactions", {})).structuredContent.items.length, 0);
  // The API token works for REST too, and sessions still don't open MCP.
  assert.equal((await call("GET", "/api/transactions", tokenA)).json.length, 1);
  assert.equal((await app.request("/mcp", { method: "POST", headers: { Authorization: `Bearer ${a}` }, body: "{}" })).status, 401);
});

test("signed-in status shows the account; signed-out status leaks no email", async () => {
  const { call, signUp } = server();
  const a = await signUp("a@example.com");
  assert.deepEqual((await call("GET", "/api/auth/status", a)).json, { hasPassword: true, email: "a@example.com", signup: true });
  assert.deepEqual((await call("GET", "/api/auth/status", "")).json, { hasPassword: true, email: null, signup: true });
});

test("password changes and sign-outs stay inside one account", async () => {
  const { call, signUp } = server();
  const a = await signUp("a@example.com");
  const b = await signUp("b@example.com");
  // B can't take A's email.
  assert.equal((await call("PUT", "/api/auth/password", b, { email: "a@example.com", password: "password2", current: "password1" })).status, 409);
  // A signs out everywhere; B stays signed in.
  assert.equal((await call("POST", "/api/auth/logout-all", a)).status, 200);
  assert.equal((await call("GET", "/api/accounts", a)).status, 401);
  assert.equal((await call("GET", "/api/accounts", b)).status, 200);
  // A signs in again with the password.
  const again = await call("POST", "/api/auth/login", "", { email: "a@example.com", password: "password1" });
  assert.equal(again.status, 200);
  assert.equal((await call("POST", "/api/auth/login", "", { email: "a@example.com", password: "wrong-one" })).status, 401);
  assert.equal((await call("POST", "/api/auth/login", "", { email: "nobody@example.com", password: "password1" })).status, 401);
});

test("deleting an account removes its login, tokens and data", async () => {
  const { call, signUp, dir } = server();
  const a = await signUp("a@example.com");
  const b = await signUp("b@example.com");
  await call("POST", "/api/transactions", a, { amount: 5 });
  await call("POST", "/api/transactions", b, { amount: 6 });
  const tokenA = (await call("POST", "/api/auth/api-token", a, { password: "password1" })).json.token;
  const usersDir = path.join(dir, "users");
  assert.equal(fs.readdirSync(usersDir).length, 2);

  assert.equal((await call("DELETE", "/api/auth/account", a, {})).status, 403);
  assert.equal((await call("DELETE", "/api/auth/account", a, { password: "wrong-one" })).status, 403);
  const del = await call("DELETE", "/api/auth/account", a, { password: "password1" });
  assert.equal(del.status, 200, JSON.stringify(del.json));

  assert.equal((await call("GET", "/api/accounts", a)).status, 401);
  assert.equal((await call("GET", "/api/accounts", tokenA)).status, 401);
  assert.equal((await call("POST", "/api/auth/login", "", { email: "a@example.com", password: "password1" })).status, 401);
  assert.equal(fs.readdirSync(usersDir).length, 1);
  assert.equal((await call("GET", "/api/transactions", b)).json.length, 1);

  // The email is free again, and the new account starts empty.
  const a2 = await signUp("a@example.com");
  assert.deepEqual((await call("GET", "/api/transactions", a2)).json, []);

  // The owner can't delete itself.
  assert.equal((await call("DELETE", "/api/auth/account", OWNER_TOKEN, {})).status, 400);
});

test("a single-user server keeps its login, sessions and data as the owner", async () => {
  // Build a database the way the single-user version left it.
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "moneybook-legacy-"));
  const file = path.join(dir, "moneybook.db");
  const legacy = sqlite(file);
  await legacy.run("CREATE TABLE auth (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
  await legacy.run("CREATE TABLE sessions (token_hash TEXT PRIMARY KEY, label TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, last_used INTEGER NOT NULL, expires_at INTEGER NOT NULL)");
  await legacy.run("INSERT INTO auth VALUES ('email', 'me@example.com'), ('password', ?)", await hashPassword("oldpass123"));
  const session = "s_legacy-session-token";
  const hash = Buffer.from(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(session))).toString("base64");
  await legacy.run("INSERT INTO sessions VALUES (?, 'old phone', ?, ?, ?)", hash, Date.now(), Date.now(), Date.now() + 86400_000);
  legacy.close();

  const { call } = server({ dir, central: sqlite(file), allowSignup: false });
  // The old session still works, and it is the owner's.
  await call("POST", "/api/transactions", OWNER_TOKEN, { amount: 42, note: "Old data" });
  const list = await call("GET", "/api/transactions", session);
  assert.equal(list.status, 200, JSON.stringify(list.json));
  assert.equal(list.json[0].note, "Old data");
  // The old email and password still sign in.
  const login = await call("POST", "/api/auth/login", "", { email: "me@example.com", password: "oldpass123" });
  assert.equal(login.status, 200);
  assert.equal((await call("GET", "/api/transactions", login.json.session)).json.length, 1);
  assert.equal((await call("POST", "/api/auth/api-token", login.json.session, { password: "oldpass123" })).json.token, OWNER_TOKEN);
});
