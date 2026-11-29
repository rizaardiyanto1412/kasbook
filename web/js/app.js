// Moneybook iPhone web app: boot, login, tab shell and background sync.

import { api, auth } from "./api.js";
import { clearCache, db, loadCache, subscribe, sync } from "./store.js";
import { esc } from "./format.js";
import { flashIds } from "./components.js";
import { h, icons, popAll, popPage, renderStack, stack, toast } from "./ui.js";
import { arrive, play } from "./motion.js";
import { createTrans } from "./views/trans.js";
import { createStats } from "./views/stats.js";
import { createAccounts } from "./views/accounts.js";
import { createMore } from "./views/more.js";
import { openEntry } from "./views/entry.js";
import { beginSetup, openSetup, pendingSetup } from "./views/setup.js";
import { aurora, deviceCurrency, ledgerDemo, playDemo } from "./onboard.js";

const SYNC_MS = 15000;
const appEl = document.getElementById("app");
let shell = null;

// ---------- login ----------

/**
 * Sign-in screen. With a password set: email + password (a device session is stored).
 * Otherwise, or via "Use API token", the API token itself. A ?token= link pre-fills and submits it.
 * When the server allows sign-up, a welcome screen comes first; "Create an account" registers an
 * email + password, signs in and opens the first-run setup.
 */
async function showLogin(message = "", prefill = "") {
  shell = null;
  popAll();
  appEl.innerHTML = "";
  appEl.classList.add("auth");
  let hasPassword = false, signup = false;
  if (!prefill) { try { ({ hasPassword, signup = false } = await api("/api/auth/status", { token: "" })); } catch { /* offline: offer the token */ } }
  const signInMode = hasPassword ? "password" : "token";
  // Public servers greet visitors first. A ?token= link or an error message goes straight to the form.
  const welcome = signup && !prefill;
  if (welcome && !message) showWelcome(); else showForm(signInMode);

  // The welcome screen (same layout as the iPhone app): an aurora hero with the headline and the
  // "say it, it's booked" demo, a short paragraph, then the two ways in.
  function showWelcome() {
    appEl.innerHTML = "";
    const el = h(`<div class="login welcome">
      <div class="wel-hero">
        ${aurora()}
        <div class="wel-brand"><img src="/icons/icon-192.png" alt="">Kasbook</div>
        <h1>Just say what<br>you spent.</h1>
        <div class="wel-demo">${ledgerDemo()}</div>
      </div>
      <p class="wel-p">Kasbook turns a quick message into a tidy money book. Log by hand in a few taps, or let your AI assistant do it.</p>
      <div class="wel-btns">
        <button type="button" class="btn block kas primary" data-mode="register">Create an account</button>
        <button type="button" class="btn block kas secondary" data-mode="${signInMode}">I already have an account</button>
      </div>
    </div>`);
    appEl.appendChild(el);
    el.addEventListener("click", (e) => { const b = e.target.closest("[data-mode]"); if (b) showForm(b.dataset.mode); });
    arrive(el.querySelector(".wel-brand"), 0.05);
    arrive(el.querySelector("h1"), 0.12);
    arrive(el.querySelector(".wel-p"), 0.2);
    arrive(el.querySelector(".wel-btns"), 0.32);
    playDemo(el.querySelector(".wel-demo"), deviceCurrency());
  }

  function showForm(startMode) {
    let mode = startMode;
    const label = () => mode === "register" ? "Create account" : "Sign in";
    appEl.innerHTML = `<div class="login-wash">${aurora()}</div>`;
    const el = h(`<form class="login" autocomplete="on">
      ${welcome ? `<button type="button" class="icon-btn login-back" aria-label="Back">${icons.left}</button>` : ""}
      <img class="logo" src="/icons/icon-192.png" alt="">
      <h1></h1>
      <p class="hint"></p>
      <div class="fields"></div>
      <button class="btn block kas primary">Sign in</button>
      <div class="err">${esc(message)}</div>
      <button type="button" class="switch alt" hidden></button>
      <div class="login-foot"><button type="button" class="switch quiet" hidden></button></div>
    </form>`);
    message = "";
    appEl.appendChild(el);
    if (welcome) el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 200, easing: "ease-in-out" });
    const err = el.querySelector(".err");
    const btn = el.querySelector(".btn");
    const alt = el.querySelector(".alt");
    const quiet = el.querySelector(".quiet");

    const paint = () => {
      el.querySelector("h1").textContent = mode === "register" ? "Create your account" : "Welcome back";
      el.querySelector(".hint").textContent = mode === "register"
        ? "Your book is private to your account."
        : mode === "password"
        ? "Sign in to pick up where you left off."
        : hasPassword ? "Sign in with your API token."
        : "No password is set yet. Sign in with the API token, then set one in Settings → Password.";
      el.querySelector(".fields").innerHTML = mode === "register"
        ? `<input class="input" name="email" type="email" placeholder="Email" autocomplete="username" autocapitalize="off" required>
           <input class="input" name="password" type="password" placeholder="Password (at least 8 characters)" autocomplete="new-password" minlength="8" enterkeyhint="go" required style="margin-top:10px">`
        : mode === "password"
        ? `<input class="input" name="email" type="email" placeholder="Email" autocomplete="username" autocapitalize="off" required>
           <input class="input" name="password" type="password" placeholder="Password" autocomplete="current-password" enterkeyhint="go" required style="margin-top:10px">`
        : `<input class="input" name="token" type="password" placeholder="API token" autocapitalize="off" autocorrect="off" spellcheck="false" enterkeyhint="go" required>`;
      btn.textContent = label();
      // Main switch: create an account <-> sign in.
      alt.hidden = !(mode === "register" || signup);
      alt.textContent = mode === "register" ? "I already have an account" : "Create an account";
      // Low-emphasis switch at the bottom: email + password <-> API token.
      quiet.hidden = mode === "register" || !hasPassword;
      quiet.textContent = mode === "password" ? "Use API token instead" : "Sign in with email";
    };
    paint();
    const switchTo = (m) => { mode = m; err.textContent = ""; paint(); };
    alt.addEventListener("click", () => switchTo(mode === "register" ? signInMode : "register"));
    quiet.addEventListener("click", () => switchTo(mode === "password" ? "token" : "password"));
    el.querySelector(".login-back")?.addEventListener("click", showWelcome);

    el.addEventListener("submit", async (e) => {
      e.preventDefault();
      btn.disabled = true; btn.textContent = "Checking…"; err.textContent = "";
      try {
        let token;
        const registering = mode === "register";
        if (mode === "password" || registering) {
          const path = registering ? "/api/auth/register" : "/api/auth/login";
          token = (await api(path, { method: "POST", token: "", body: { email: el.email.value, password: el.password.value } })).session;
        } else {
          token = el.token.value.trim();
          await api("/api/settings", { token });
        }
        auth.set(token);
        clearCache();
        const setupKey = registering ? beginSetup(el.email.value) : null;
        await sync();
        await adoptDeviceTimezone();
        if (setupKey) sessionStorage.setItem("mb.tab", "trans");
        showApp();
        if (setupKey) startSetup({ key: setupKey });
      } catch (e2) {
        err.textContent = e2.status === 401 ? (mode === "token" ? "That token isn't valid." : e2.message) : e2.message;
        btn.disabled = false; btn.textContent = label();
      }
    });
    if (prefill) { el.token.value = prefill; el.requestSubmit(); }
  }
}

/** First-run setup after sign-up; finishing or closing it lands on the Transactions tab. */
function startSetup(pending) {
  openSetup({ ...pending, onFinish: () => shell?.select("trans") });
}

/** The API expects clients to set the user's timezone; do it once if it's still the default. */
async function adoptDeviceTimezone() {
  const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
  if (tz && db.settings.timezone === "UTC" && tz !== "UTC") {
    try { await api("/api/settings", { method: "PATCH", body: { timezone: tz } }); await sync(); } catch { /* not critical */ }
  }
}

function logout(message = "") {
  // A password session is revoked on the server too; the API token is left alone.
  if (auth.get().startsWith("s_")) api("/api/auth/logout", { method: "POST" }).catch(() => {});
  auth.clear();
  clearCache();
  showLogin(message);
}

// ---------- tab shell ----------

/** The first tab shows today's date, e.g. "10/13". */
const todayLabel = () => { const d = new Date(); return `${String(d.getMonth() + 1).padStart(2, "0")}/${String(d.getDate()).padStart(2, "0")}`; };
const TABS = [
  ["trans", todayLabel, () => icons.book],
  ["stats", () => "Stats", () => icons.stats],
  ["accounts", () => "Accounts", () => icons.accounts],
  ["more", () => "Settings", () => icons.gear],
];

/** Sidebar labels on desktop, where the date label would be cryptic. */
const DESK = { trans: "Transactions" };

function showApp() {
  appEl.innerHTML = "";
  appEl.classList.remove("auth");
  const root = h(`<section class="page root">
    <div class="panes" style="flex:1;min-height:0;position:relative"></div>
    <button class="fab" aria-label="Add transaction">${icons.plus}<span>Add</span></button>
    <nav class="tabbar"><div class="brand"><img src="/icons/icon-192.png" alt="">Kasbook</div>${TABS.map(([k, l, ic]) => `<button data-tab="${k}">${ic()}<span>${l()}</span><i>${DESK[k] || l()}</i></button>`).join("")}</nav>
  </section>`);
  appEl.appendChild(root);
  const views = {
    trans: createTrans(),
    stats: createStats(),
    accounts: createAccounts(),
    more: createMore({ onLogout: () => logout() }),
  };
  const panes = root.querySelector(".panes");
  for (const [k, v] of Object.entries(views)) {
    v.el.dataset.pane = k;
    v.el.style.position = "absolute";
    v.el.style.inset = "0";
    panes.appendChild(v.el);
  }
  shell = { root, views, tab: sessionStorage.getItem("mb.tab") || "trans", dirty: new Set() };

  const select = (tab) => {
    shell.tab = tab;
    sessionStorage.setItem("mb.tab", tab);
    for (const [k, v] of Object.entries(views)) v.el.classList.toggle("hidden", k !== tab);
    root.querySelectorAll(".tabbar button").forEach((b) => b.classList.toggle("on", b.dataset.tab === tab));
    root.querySelector(".fab").classList.toggle("hidden", !views[tab].fab);
    if (shell.dirty.has(tab) || !views[tab].rendered) { views[tab].render(); views[tab].rendered = true; shell.dirty.delete(tab); }
  };
  root.querySelector(".tabbar").addEventListener("click", (e) => {
    const b = e.target.closest("[data-tab]");
    if (!b) return;
    // Pages that keep the tab bar (an account's ledger) close when you switch tabs, like the app.
    if (stack.length) { popAll(); if (b.dataset.tab === shell.tab) return; }
    if (b.dataset.tab === shell.tab) views[shell.tab].el.querySelector(".scroll")?.scrollTo({ top: 0, behavior: "smooth" });
    else {
      select(b.dataset.tab);
      const v = views[b.dataset.tab];
      play(v.el, "fade");
      play(v.el.querySelector(".pie-wrap svg"), "sweep");
      play(b.querySelector("svg"), "pop");
    }
  });
  // Desktop: pages open as a side panel over a dimmed root; clicking the dim area closes the top one.
  root.addEventListener("click", (e) => { if (e.target === root && stack.length) popPage(); });
  root.querySelector(".fab").addEventListener("click", () => {
    openEntry({ date: shell.tab === "trans" ? views.trans.newEntryDate() : undefined });
  });
  shell.select = select;
  select(shell.tab);
}

/** Re-render the visible tab now; others lazily when selected. */
function refreshViews() {
  if (!shell) return;
  for (const k of Object.keys(shell.views)) shell.dirty.add(k);
  const v = shell.views[shell.tab];
  v.render(); v.rendered = true; shell.dirty.delete(shell.tab);
  renderStack();
}

subscribe((info) => {
  if (info?.newIds?.length) {
    flashIds(info.newIds);
    const ai = info.newIds.filter((id) => db.transactions.get(id)?.source === "ai").length;
    if (ai) toast(`✨ ${ai} new transaction${ai > 1 ? "s" : ""} from your AI`, 2600);
  }
  refreshViews();
});

// ---------- background sync ----------

let timer = null;
function startSyncLoop() {
  clearInterval(timer);
  timer = setInterval(() => { if (document.visibilityState === "visible" && auth.get() && shell) quietSync(); }, SYNC_MS);
}
function quietSync() {
  sync().catch((e) => { if (e.status !== 401) refreshMoreSoon(); });
}
function refreshMoreSoon() { if (shell?.tab === "more") shell.views.more.render(); }

document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && auth.get() && shell) { quietSync(); startSyncLoop(); }
});
window.addEventListener("online", () => auth.get() && shell && quietSync());
window.addEventListener("mb:unauthorized", () => logout("Your token was rejected. Please sign in again."));

// Escape closes the top sheet, then the top page (desktop keyboards).
document.addEventListener("keydown", (e) => {
  if (e.key !== "Escape" || !shell) return;
  const bgs = document.querySelectorAll(".sheet-bg.in");
  if (bgs.length) bgs[bgs.length - 1].click();
  else if (stack.length) popPage();
});

// The first tab's date label should follow the calendar.
setInterval(() => {
  const b = shell?.root.querySelector('[data-tab="trans"] span');
  if (b && b.textContent !== todayLabel()) b.textContent = todayLabel();
}, 60000);

// ---------- boot ----------

// A link like /?token=… signs in directly; the token is removed from the address bar right away.
const linkToken = new URLSearchParams(location.search).get("token");
if (linkToken) history.replaceState(null, "", location.pathname);

if (linkToken && linkToken !== auth.get()) {
  showLogin("", linkToken);
} else if (auth.get()) {
  loadCache();
  showApp();
  quietSync();
  // A reload during the first-run setup reopens it at the same step.
  const pending = pendingSetup();
  if (pending) startSetup(pending);
} else {
  showLogin();
}
startSyncLoop();

if ("serviceWorker" in navigator && location.protocol !== "file:") {
  navigator.serviceWorker.register("/sw.js").catch(() => {});
}
