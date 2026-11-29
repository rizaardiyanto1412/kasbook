// Accounts: email + password sign-in, device sessions, and one API token per account (for AI/MCP clients).
// The owner (the first account) also signs in with the server's API_TOKEN, which works like its API token.
// Uses WebCrypto only, so the same code runs on Workers and Node.

import { CENTRAL_SCHEMA, OWNER, schemaStatements, type Sql } from "./db.js";
import { ApiError } from "./service.js";

const ITERATIONS = 100_000;               // Workers' PBKDF2 maximum
const SESSION_MS = 365 * 24 * 3600_000;   // sliding: renewed when used
const RENEW_AFTER_MS = 24 * 3600_000;
const MAX_FAILS = 5;                      // wrong passwords per account
const MAX_IP_FAILS = 30;                  // wrong passwords per IP address, across accounts
const FAIL_WINDOW_MS = 15 * 60_000;
const MAX_SIGNUPS = 5;                    // new accounts per IP address
const SIGNUP_WINDOW_MS = 3600_000;

const enc = new TextEncoder();
const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const b64url = (bytes: Uint8Array) => b64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const randomToken = (prefix: string) => prefix + b64url(crypto.getRandomValues(new Uint8Array(32)));

async function pbkdf2(password: string, salt: Uint8Array<ArrayBuffer>, iterations: number) {
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt, iterations }, key, 256));
}

async function sha256(s: string) {
  return b64(new Uint8Array(await crypto.subtle.digest("SHA-256", enc.encode(s))));
}

function sameBytes(a: Uint8Array, b: Uint8Array) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

export function timingSafeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export async function hashPassword(password: string) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  return `pbkdf2-sha256$${ITERATIONS}$${b64(salt)}$${b64(await pbkdf2(password, salt, ITERATIONS))}`;
}

async function verifyPassword(password: string, stored: string | null) {
  if (!stored) {
    // Same work as a real check, so a missing account takes as long as a wrong password.
    await pbkdf2(password, new Uint8Array(16), ITERATIONS);
    return false;
  }
  const [, iter, salt, hash] = stored.split("$");
  return sameBytes(await pbkdf2(password, unb64(salt), Number(iter)), unb64(hash));
}

const normEmail = (e: unknown) => String(e ?? "").trim().toLowerCase();

function validLogin(body: Record<string, unknown>) {
  const email = normEmail(body.email);
  const password = String(body.password ?? "");
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) throw new ApiError(400, "Enter a valid email");
  if (password.length < 8) throw new ApiError(400, "Password must be at least 8 characters");
  if (password.length > 1024) throw new ApiError(400, "Password is too long");
  return { email, password };
}

interface User { id: string; email: string | null; password: string | null }

const getUser = (sql: Sql, id: string) => sql.first<User>("SELECT id, email, password FROM users WHERE id = ?", id);

// ---------- schema ----------

const migrated = new WeakSet<Sql>();

/** Creates the account tables and, on a single-user server, makes its login the owner's account. */
export async function migrateCentral(sql: Sql) {
  if (migrated.has(sql)) return;
  await sql.batch(schemaStatements(CENTRAL_SCHEMA).map((query) => ({ query, params: [] })));
  try {
    await sql.run(`ALTER TABLE sessions ADD COLUMN user_id TEXT NOT NULL DEFAULT '${OWNER}'`);
  } catch (e) {
    if (!/duplicate column/i.test(String((e as Error)?.message ?? e))) throw e;
  }
  await sql.run(
    `INSERT OR IGNORE INTO users (id, email, password, created_at)
     VALUES (?, (SELECT value FROM auth WHERE key = 'email'), (SELECT value FROM auth WHERE key = 'password'), ?)`,
    OWNER, Date.now());
  migrated.add(sql);
}

// ---------- rate limits ----------

async function throttleState(sql: Sql, key: string, windowMs: number) {
  const row = await sql.first<{ n: number; since: number }>("SELECT n, since FROM throttle WHERE key = ?", key);
  const now = Date.now();
  return !row || now - row.since >= windowMs ? { n: 0, since: now } : row;
}

async function assertAllowed(sql: Sql, key: string, max: number, windowMs: number) {
  const s = await throttleState(sql, key, windowMs);
  if (s.n >= max) {
    const mins = Math.max(1, Math.ceil((windowMs - (Date.now() - s.since)) / 60_000));
    throw new ApiError(429, `Too many attempts. Try again in ${mins} minute${mins > 1 ? "s" : ""}.`);
  }
}

async function count(sql: Sql, key: string, windowMs: number) {
  const s = await throttleState(sql, key, windowMs);
  await sql.run("INSERT INTO throttle (key, n, since) VALUES (?,?,?) ON CONFLICT(key) DO UPDATE SET n = excluded.n, since = excluded.since",
    key, s.n + 1, s.since);
}

const clear = (sql: Sql, key: string) => sql.run("DELETE FROM throttle WHERE key = ?", key);

/** Checks the account's password, counting failures so guessing gets locked out. */
async function confirmPassword(sql: Sql, user: User, password: string, wrong: string, status: number) {
  const key = `pw:${user.id}`;
  await assertAllowed(sql, key, MAX_FAILS, FAIL_WINDOW_MS);
  if (!(await verifyPassword(password, user.password))) {
    await count(sql, key, FAIL_WINDOW_MS);
    throw new ApiError(status, wrong);
  }
  await clear(sql, key);
}

// ---------- who is calling ----------

export interface Caller {
  userId: string;
  /** True for an API token (the account's master key); false for a password session. */
  master: boolean;
}

/** Maps a bearer token (owner API_TOKEN, account API token, or session) to its account. */
export async function resolve(sql: Sql, token: string, ownerToken: string): Promise<Caller | null> {
  if (!token) return null;
  if (ownerToken && timingSafeEqual(token, ownerToken)) return { userId: OWNER, master: true };
  const hash = await sha256(token);
  if (token.startsWith("s_")) {
    const row = await sql.first<{ user_id: string; last_used: number; expires_at: number }>(
      "SELECT user_id, last_used, expires_at FROM sessions WHERE token_hash = ?", hash);
    const now = Date.now();
    if (!row || row.expires_at < now) return null;
    if (now - row.last_used > RENEW_AFTER_MS) {
      await sql.run("UPDATE sessions SET last_used = ?, expires_at = ? WHERE token_hash = ?", now, now + SESSION_MS, hash);
    }
    return { userId: row.user_id, master: false };
  }
  const row = await sql.first<{ user_id: string }>("SELECT user_id FROM api_tokens WHERE token_hash = ?", hash);
  return row ? { userId: row.user_id, master: true } : null;
}

// ---------- endpoints ----------

/** Signed in: this account. Signed out: whether email sign-in exists at all, and whether sign-up is open. */
export async function status(sql: Sql, caller: Caller | null, allowSignup: boolean) {
  if (caller) {
    const user = await getUser(sql, caller.userId);
    return { hasPassword: !!user?.password, email: user?.email ?? null, signup: allowSignup };
  }
  const any = await sql.first("SELECT 1 FROM users WHERE password IS NOT NULL LIMIT 1");
  return { hasPassword: !!any, email: null, signup: allowSignup };
}

async function newSession(sql: Sql, userId: string, label: string) {
  const now = Date.now();
  const session = randomToken("s_");
  await sql.run("INSERT INTO sessions (token_hash, label, created_at, last_used, expires_at, user_id) VALUES (?,?,?,?,?,?)",
    await sha256(session), label.slice(0, 120), now, now, now + SESSION_MS, userId);
  return session;
}

export async function register(sql: Sql, body: Record<string, unknown>, allowSignup: boolean, ip: string, label: string) {
  if (!allowSignup) throw new ApiError(403, "Sign-up is closed on this server");
  const ipKey = `signup:${ip}`;
  await assertAllowed(sql, ipKey, MAX_SIGNUPS, SIGNUP_WINDOW_MS);
  const { email, password } = validLogin(body);
  if (await sql.first("SELECT 1 FROM users WHERE email = ?", email)) throw new ApiError(409, "An account with this email already exists");
  const id = crypto.randomUUID();
  const token = randomToken("mb_");
  try {
    await sql.batch([
      { query: "INSERT INTO users (id, email, password, created_at) VALUES (?,?,?,?)", params: [id, email, await hashPassword(password), Date.now()] },
      { query: "INSERT INTO api_tokens (token_hash, token, user_id, created_at) VALUES (?,?,?,?)", params: [await sha256(token), token, id, Date.now()] },
    ]);
  } catch (e) {
    if (/unique/i.test(String((e as Error)?.message ?? e))) throw new ApiError(409, "An account with this email already exists");
    throw e;
  }
  await count(sql, ipKey, SIGNUP_WINDOW_MS);
  return { session: await newSession(sql, id, label) };
}

export async function login(sql: Sql, body: Record<string, unknown>, ip: string, label: string) {
  const ipKey = `login:${ip}`;
  await assertAllowed(sql, ipKey, MAX_IP_FAILS, FAIL_WINDOW_MS);
  const email = normEmail(body.email);
  const user = email ? await sql.first<User>("SELECT id, email, password FROM users WHERE email = ?", email) : null;
  if (!user) {
    await verifyPassword(String(body.password ?? ""), null);
    await count(sql, ipKey, FAIL_WINDOW_MS);
    throw new ApiError(401, "Wrong email or password");
  }
  try {
    await confirmPassword(sql, user, String(body.password ?? ""), "Wrong email or password", 401);
  } catch (e) {
    if (e instanceof ApiError && e.status === 401) await count(sql, ipKey, FAIL_WINDOW_MS);
    throw e;
  }
  return { session: await newSession(sql, user.id, label) };
}

/** Set or change this account's login. `master` = an API token, so the current password isn't needed. */
export async function setPassword(sql: Sql, caller: Caller, body: Record<string, unknown>, keepSession?: string) {
  const { email, password } = validLogin(body);
  const user = await getUser(sql, caller.userId);
  if (!user) throw new ApiError(401, "Unauthorized");
  if (user.password && !caller.master) await confirmPassword(sql, user, String(body.current ?? ""), "Current password is wrong", 403);
  if (await sql.first("SELECT 1 FROM users WHERE email = ? AND id != ?", email, user.id)) {
    throw new ApiError(409, "An account with this email already exists");
  }
  await sql.run("UPDATE users SET email = ?, password = ? WHERE id = ?", email, await hashPassword(password), user.id);
  // A new password signs out this account's other devices.
  if (keepSession) await sql.run("DELETE FROM sessions WHERE user_id = ? AND token_hash != ?", user.id, await sha256(keepSession));
  else await sql.run("DELETE FROM sessions WHERE user_id = ?", user.id);
  return { hasPassword: true, email };
}

export async function logout(sql: Sql, token: string) {
  await sql.run("DELETE FROM sessions WHERE token_hash = ?", await sha256(token));
}

export async function logoutAll(sql: Sql, caller: Caller) {
  await sql.run("DELETE FROM sessions WHERE user_id = ?", caller.userId);
}

/** This account's API token. A password session must confirm the password, so a stolen session can't take the master key. */
export async function revealApiToken(sql: Sql, caller: Caller, body: Record<string, unknown>, ownerToken: string) {
  const user = await getUser(sql, caller.userId);
  if (!user) throw new ApiError(401, "Unauthorized");
  // 403, not 401: the apps treat 401 as "signed out".
  if (!caller.master) await confirmPassword(sql, user, String(body.password ?? ""), "Wrong password", 403);
  if (user.id === OWNER) return { token: ownerToken };
  const row = await sql.first<{ token: string }>("SELECT token FROM api_tokens WHERE user_id = ? ORDER BY created_at LIMIT 1", user.id);
  if (row) return { token: row.token };
  const token = randomToken("mb_");
  await sql.run("INSERT INTO api_tokens (token_hash, token, user_id, created_at) VALUES (?,?,?,?)", await sha256(token), token, user.id, Date.now());
  return { token };
}

/** Deletes the account and, through `dropLedger`, all its data. Asks for the password when the account has one. */
export async function deleteAccount(sql: Sql, caller: Caller, body: Record<string, unknown>, dropLedger: (userId: string) => Promise<void>) {
  if (caller.userId === OWNER) throw new ApiError(400, "The server owner's account can't be deleted");
  const user = await getUser(sql, caller.userId);
  if (!user) throw new ApiError(401, "Unauthorized");
  if (user.password) await confirmPassword(sql, user, String(body.password ?? ""), "Wrong password", 403);
  await dropLedger(user.id);
  await sql.batch([
    { query: "DELETE FROM sessions WHERE user_id = ?", params: [user.id] },
    { query: "DELETE FROM api_tokens WHERE user_id = ?", params: [user.id] },
    { query: "DELETE FROM throttle WHERE key = ?", params: [`pw:${user.id}`] },
    { query: "DELETE FROM users WHERE id = ?", params: [user.id] },
  ]);
  return { ok: true };
}
