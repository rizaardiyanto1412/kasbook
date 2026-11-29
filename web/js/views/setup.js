// First-run setup, shown once right after a new account is created:
// 1 currency, 2 starting balances, 3 tips. Progress is kept in localStorage so a reload resumes it.

import { api, auth } from "../api.js";
import { accounts, db, sync, upsertLocal } from "../store.js";
import { currencySymbol, digitsOf, esc, fractionDigits, moneyIn, parseAmount } from "../format.js";
import { icons, pushPage, stack, toast } from "../ui.js";
import { arrive, countTo, reducedMotion, spring } from "../motion.js";
import { aurora, deviceCurrency, finishMark, playFinish, setStep, stepBar } from "../onboard.js";
import { CURRENCIES } from "./more.js";

// ---------- progress (per server origin + account) ----------

const PREFIX = `mb.setup:${location.origin}:`;
/** The tail of the session token ties a pending setup to the sign-in that created it. */
const sid = () => auth.get().slice(-12);
const read = (key) => { try { return JSON.parse(localStorage.getItem(key) || "null"); } catch { return null; } };
const write = (key, v) => { try { localStorage.setItem(key, JSON.stringify(v)); } catch { /* private mode: setup just won't resume */ } };

/** Call right after POST /api/auth/register succeeds (the new session is already stored). */
export function beginSetup(email) {
  const key = PREFIX + String(email || "").trim().toLowerCase();
  write(key, { sid: sid(), step: 0 });
  return key;
}

/** A setup this session started and did not finish, or null. */
export function pendingSetup() {
  try {
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      if (!key?.startsWith(PREFIX)) continue;
      const v = read(key);
      if (v && !v.done && v.sid === sid()) return { key, step: v.step || 0 };
    }
  } catch { /* storage blocked */ }
  return null;
}

// The device currency lives with the onboarding kit; re-exported for callers of this module.
export { deviceCurrency };

/**
 * parseAmount, plus thousands separators: "2.500.000" or "1,250,000" anywhere, and "150.000"
 * when the currency has no cents (IDR, JPY…).
 */
function parseBalance(raw) {
  const v = raw.replace(/\s/g, "");
  if (/^-?\d{1,3}([.,]\d{3}){2,}$/.test(v) || (fractionDigits() === 0 && /^-?\d{1,3}[.,]\d{3}$/.test(v))) return Number(v.replace(/[.,]/g, ""));
  return parseAmount(v);
}

// ---------- the flow ----------

const heading = (t, sub) => `<h2 class="setup-h">${esc(t)}</h2><p class="setup-p">${esc(sub)}</p>`;

/** A small window of the indigo backdrop that shows a live amount. */
const amountCard = (caption) => `<div class="setup-amt">${aurora()}<span class="cap">${esc(caption)}</span><b class="v num"></b></div>`;

/** 1,250,000 for currencies without cents in daily use, 1,250.50 otherwise. */
const sampleAmount = (code) => digitsOf(code) === 0 ? 1250000 : 1250.5;

function accountIcon(a) {
  const kind = db.account_groups.get(a.group_id)?.kind || "";
  const name = a.name.toLowerCase();
  if (kind === "card" || name.includes("card")) return icons.card;
  if (name.includes("cash") || name.includes("wallet")) return icons.cash;
  if (kind === "liability") return icons.owe;
  return icons.bank;
}

const TIPS = [
  [icons.plus, "Tap + to log a purchase", "Pick a category and an account, type the amount, and save."],
  [icons.left, "Look back in time", "The arrows at the top move between months."],
  [icons.sparkle, "Let your AI log it for you", "Connect Claude or another assistant in Settings → AI Assistant. Then just say what you spent."],
];

/**
 * Open the setup page. opts: {key, step, onFinish}. onFinish runs once when the user
 * finishes, skips to the end and starts, or closes the page.
 * Steps slide forward and back; the amounts on screen react as the choices change.
 */
export function openSetup({ key, step = 0, onFinish }) {
  if (stack.some((p) => p.opts.className === "setup")) return;
  const suggested = deviceCurrency();
  let cur = db.settings.currency && db.settings.currency !== "USD" ? db.settings.currency : suggested;
  const amounts = {};
  let busy = false;
  let page = null;
  let pane = null;
  step = Math.min(Math.max(Number(step) || 0, 0), 2);

  const bookCurrency = () => db.settings.currency || cur;
  const visible = () => accounts().filter((a) => !a.hidden);
  const nextLabel = () => step === 2 ? "Start using Kasbook" : "Continue";

  pushPage({
    kind: "modal",
    className: "setup",
    html: `<header class="setup-hdr">
        <div class="setup-hrow">
          <button class="icon-btn" data-act="back" aria-label="Back">${icons.left}</button>
          <button class="setup-skip" data-act="skip">Skip</button>
        </div>
        ${stepBar()}
      </header>
      <div class="setup-stage"></div>
      <div class="setup-foot"><button class="btn block kas primary" data-act="next">Continue</button></div>`,
    onMount: (el, p) => {
      page = p;
      el.addEventListener("click", onClick);
      el.addEventListener("input", onInput);
      el.addEventListener("submit", (e) => { e.preventDefault(); onOther(e.target); });
      draw();
    },
    // Background syncs re-render pages; only refresh what depends on synced data so typed amounts stay.
    render: () => {
      if (!page || step !== 1) return;
      if (!pane.querySelector(".setup-bals") && visible().length) return draw();
      pane.querySelectorAll(".setup-bal .sym").forEach((x) => { x.textContent = currencySymbol(bookCurrency()); });
      showTotal(false);
    },
    onClose: () => { write(key, { done: true }); onFinish?.(); },
  });

  /** Show the current step. dir: 1 slides forward, -1 back, 0 swaps in place. */
  function draw(dir = 0) {
    const el = page.el;
    write(key, { sid: sid(), step });
    setStep(el.querySelector(".stepbar"), step);
    const back = el.querySelector("[data-act=back]"), skip = el.querySelector("[data-act=skip]");
    back.classList.toggle("off", step !== 1); back.disabled = step !== 1;
    skip.classList.toggle("off", step === 2); skip.disabled = step === 2;
    el.querySelector("[data-act=next]").textContent = nextLabel();

    const next = document.createElement("div");
    next.className = "scroll setup-pane";
    next.innerHTML = `<div class="setup-body${step === 2 ? " setup-done" : ""}">${step === 0 ? currencyStep() : step === 1 ? balanceStep() : doneStep()}</div>`;
    const old = pane;
    pane = next;
    el.querySelector(".setup-stage").appendChild(next);
    mountStep();
    if (!old) return;
    old.inert = true;
    if (!dir) { old.remove(); return; }
    const reduced = reducedMotion();
    const s = reduced ? { duration: 250, easing: "ease-in-out" } : spring(0.5, 0.88);
    const off = (d) => reduced ? { opacity: 0 } : { opacity: 0, transform: `translateX(${d * 100}%)` };
    const on = reduced ? { opacity: 1 } : { opacity: 1, transform: "none" };
    next.animate([off(dir), on], s);
    old.animate([on, off(-dir)], { ...s, fill: "forwards" }).finished.then(() => old.remove(), () => old.remove());
  }

  function mountStep() {
    if (step === 0) showSample();
    else if (step === 1) {
      showTotal(false);
      pane.querySelectorAll(".setup-bal").forEach((r, i) => arrive(r, 0.05 * i));
    } else {
      playFinish(pane.querySelector(".finish"));
      arrive(pane.querySelector(".setup-h"), 0.45);
      arrive(pane.querySelector(".setup-p"), 0.5);
      pane.querySelectorAll(".setup-tips li").forEach((li, i) => arrive(li, 0.6 + 0.08 * i));
    }
  }

  function currencyStep() {
    const extra = cur !== suggested && !CURRENCIES.includes(cur) ? [cur] : [];
    const list = [suggested, ...extra, ...CURRENCIES.filter((c) => c !== suggested)];
    return `${heading("Choose your currency", "Every amount in Kasbook uses it. You can change it later in Settings.")}
      ${amountCard("Your amounts will look like this")}
      <div class="setup-grid">${list.map((c) => `<button type="button" class="setup-cur${c === cur ? " on" : ""}" data-cur="${esc(c)}" aria-pressed="${c === cur}" aria-label="${esc(c)}, ${esc(currencySymbol(c))}">
        <b>${esc(c)}</b><small>${esc(currencySymbol(c))}</small></button>`).join("")}</div>
      <form class="setup-other"><input class="input" name="code" placeholder="Other code, e.g. NGN" maxlength="3" autocapitalize="characters" autocomplete="off" spellcheck="false" enterkeyhint="done" aria-label="Other currency code"></form>`;
  }

  function balanceStep() {
    const list = visible();
    const sym = esc(currencySymbol(bookCurrency()));
    return `${heading("Starting balances", "How much is in each account today? Leave one empty to start it at 0.")}
      ${amountCard("You're starting with")}
      ${list.length ? `<div class="setup-bals">${list.map((a) => {
        const ic = accountIcon(a);
        // Cards and loans are entered as negative numbers; the decimal keypad has no minus key.
        const mode = ic === icons.card || ic === icons.owe ? "text" : "decimal";
        return `<label class="setup-bal">
          <span class="ic">${ic}</span>
          <span class="n">${esc(a.name)}</span>
          <span class="sym">${sym}</span>
          <input class="input" data-acc="${a.id}" inputmode="${mode}" placeholder="0" autocomplete="off" enterkeyhint="next" aria-label="${esc(a.name)} starting balance" value="${esc(amounts[a.id] ?? (a.initial_balance ? String(a.initial_balance) : ""))}">
        </label>`;
      }).join("")}</div>
      <p class="setup-note">For a credit card, enter what you owe as a negative number, e.g. -250.</p>`
      : `<p class="setup-p">No accounts yet. You can add them later in Accounts.</p>`}`;
  }

  function doneStep() {
    return `${finishMark()}
      <h2 class="setup-h center">You're all set</h2>
      <p class="setup-p center">Three things that help on day one.</p>
      <ul class="setup-tips">${TIPS.map(([ic, t, d]) => `<li><span class="ic">${ic}</span><span><b>${esc(t)}</b><small>${esc(d)}</small></span></li>`).join("")}</ul>`;
  }

  /** Step 1's card: the sample amount in the chosen currency. */
  function showSample() {
    countTo(pane.querySelector(".setup-amt .v"), sampleAmount(cur), (v) => moneyIn(v, cur));
  }

  /** Step 2's card: the sum of the typed balances (unreadable boxes count as 0). */
  function showTotal(animate = true) {
    const v = pane.querySelector(".setup-amt .v");
    if (!v) return;
    let total = 0;
    for (const a of visible()) {
      const raw = String(amounts[a.id] ?? (a.initial_balance ? a.initial_balance : "")).trim();
      const n = raw ? parseBalance(raw) : 0;
      if (Number.isFinite(n)) total += n;
    }
    total = Math.round(total * 100) / 100;
    if (!animate) v._countVal = total;
    countTo(v, total, (x) => moneyIn(x, bookCurrency()), 350);
  }

  function onInput(e) {
    if (!e.target.dataset.acc) return;
    amounts[e.target.dataset.acc] = e.target.value;
    showTotal();
  }

  async function onClick(e) {
    const pick = e.target.closest("[data-cur]");
    if (pick) {
      cur = pick.dataset.cur;
      pane.querySelectorAll("[data-cur]").forEach((b) => { b.classList.toggle("on", b.dataset.cur === cur); b.setAttribute("aria-pressed", b.dataset.cur === cur); });
      showSample();
      return;
    }
    const btn = e.target.closest("[data-act]");
    const act = btn?.dataset.act;
    if (!act || busy || btn.disabled) return;
    if (act === "back" && step === 1) { step = 0; draw(-1); }
    else if (act === "skip" && step < 2) { step = 2; draw(1); }
    else if (act === "next") {
      if (step === 2) return page.close();
      busy = true; btn.disabled = true; btn.textContent = "Saving…";
      const ok = step === 0 ? await saveCurrency() : await saveBalances();
      busy = false; btn.disabled = false; btn.textContent = nextLabel();
      if (ok) { step++; draw(1); }
    }
  }

  /** "Other code": validate like Settings does, then select it. */
  function onOther(form) {
    const code = form.code.value.trim().toUpperCase();
    try { new Intl.NumberFormat("en", { style: "currency", currency: code }); } catch { return toast("Unknown currency code"); }
    cur = code;
    draw();
  }

  async function saveCurrency() {
    if (cur === db.settings.currency) return true;
    try {
      await api("/api/settings", { method: "PATCH", body: { currency: cur } });
      // A background sync already in flight can return the old settings; pull once more then.
      await sync().catch(() => {});
      if (db.settings.currency !== cur) await sync().catch(() => {});
      return true;
    } catch (err) { toast(err.message); return false; }
  }

  async function saveBalances() {
    const todo = [];
    for (const a of visible()) {
      const raw = String(amounts[a.id] ?? "").trim();
      if (!raw) continue;
      const v = parseBalance(raw);
      if (!Number.isFinite(v)) { toast(`Check the amount for ${a.name}`); return false; }
      if (v !== (a.initial_balance || 0)) todo.push([a.id, v]);
    }
    try {
      for (const [id, v] of todo) upsertLocal("accounts", await api(`/api/accounts/${id}`, { method: "PATCH", body: { initial_balance: v } }));
    } catch (err) { toast(err.message); return false; }
    if (todo.length) sync().catch(() => {});
    return true;
  }

  return page;
}
