// Pieces shared by the welcome screen and the first-run setup (same design as the iPhone app's
// OnboardingKit.swift): the drifting indigo backdrop, the "say it, it's booked" demo, the step bar and
// the finish mark. Every animation has a reduced-motion path that keeps the meaning without the movement.

import { digitsOf, esc, moneyIn } from "./format.js";
import { reducedMotion, spring } from "./motion.js";

// ---------- device currency ----------

const EURO = new Set("AT BE BG CY DE EE ES FI FR GR HR IE IT LT LU LV MT NL PT SI SK".split(" "));
const REGION_CURRENCY = {
  US: "USD", GB: "GBP", JP: "JPY", KR: "KRW", CN: "CNY", ID: "IDR", IN: "INR", SG: "SGD", MY: "MYR", TH: "THB",
  PH: "PHP", VN: "VND", TW: "TWD", HK: "HKD", AU: "AUD", NZ: "NZD", CA: "CAD", CH: "CHF", LI: "CHF", SE: "SEK",
  NO: "NOK", DK: "DKK", PL: "PLN", CZ: "CZK", HU: "HUF", TR: "TRY", AE: "AED", SA: "SAR", IL: "ILS", ZA: "ZAR",
  BR: "BRL", MX: "MXN", AR: "ARS", CL: "CLP", CO: "COP", NG: "NGN", EG: "EGP", PK: "PKR", BD: "BDT", KE: "KES",
  PE: "PEN", RO: "RON", RU: "RUB", UA: "UAH", LK: "LKR", NP: "NPR", MO: "MOP", KH: "KHR", MM: "MMK", QA: "QAR",
  KW: "KWD", MA: "MAD", GH: "GHS", IS: "ISK",
};

/** The currency of the device's region (explicit region tags first, then likely regions), else USD. */
export function deviceCurrency() {
  let fmtLocale = "";
  try { fmtLocale = Intl.NumberFormat().resolvedOptions().locale; } catch { /* old engine */ }
  const tags = [...(navigator.languages || []), navigator.language, fmtLocale].filter(Boolean);
  for (const maximize of [false, true]) {
    for (const tag of tags) {
      let region;
      try { const loc = new Intl.Locale(tag); region = (maximize ? loc.maximize() : loc).region; } catch { continue; }
      const cur = EURO.has(region) ? "EUR" : REGION_CURRENCY[region];
      if (cur) return cur;
    }
  }
  return "USD";
}

// ---------- backdrop ----------

/** A slow indigo mesh that drifts like ink in water. Paused while the tab is hidden and under reduced motion. */
export const aurora = () => `<div class="aurora" aria-hidden="true"><i></i><i></i><i></i><i></i></div>`;

// ---------- "Say it, it's booked" demo ----------

/** "45k", "1.2M", "4.50": how people say amounts out loud. */
function said(v, code) {
  const one = (x) => new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 }).format(x);
  if (v >= 1e6) return `${one(v / 1e6)}M`;
  if (v >= 1e4) return `${one(v / 1e3)}k`;
  const d = digitsOf(code);
  return new Intl.NumberFormat(undefined, { minimumFractionDigits: d, maximumFractionDigits: d }).format(v);
}

/** One example of what someone might tell their AI, and the ledger row it becomes. Amounts fit the currency. */
function samples(code) {
  const a = { IDR: [45000, 28000, 230000, 3500000], VND: [65000, 35000, 450000, 9000000], JPY: [1200, 480, 6400, 98000], KRW: [12000, 4500, 64000, 1200000] }[code]
    || [14.8, 4.5, 64, 1250];
  return [
    { said: `Ramen with Alex, ${said(a[0], code)}, cash`, emoji: "🍜", category: "Food", note: "Ramen with Alex", account: "Cash", amount: a[0] },
    { said: `Iced coffee ${said(a[1], code)} on my card`, emoji: "☕️", category: "Coffee", note: "Iced coffee", account: "Card", amount: a[1] },
    { said: `Groceries ${said(a[2], code)} from the bank`, emoji: "🛒", category: "Groceries", note: "Groceries", account: "Bank", amount: a[2] },
    { said: `Got paid ${said(a[3], code)} for the design job`, emoji: "💼", category: "Freelance", note: "Design job", account: "Bank", amount: a[3], income: true },
  ];
}

/** The demo's markup. It is decorative: screen readers get one sentence instead. */
export const ledgerDemo = () => `<div class="demo" aria-hidden="true">
    <div class="demo-said"><span class="bub">&nbsp;</span></div>
    <div class="demo-card"><div class="demo-h">Today</div><div class="demo-rows"></div></div>
  </div>
  <p class="sr-only">Example: you tell your AI what you spent, and Kasbook adds it to your book.</p>`;

const rowHtml = (s, code) => `<div class="demo-row">
  <span class="em">${s.emoji}</span>
  <span class="t"><b><span>${esc(s.note)}</span><i>✦</i></b><small>${esc(`${s.category} · ${s.account}`)}</small></span>
  <span class="amt ${s.income ? "inc" : "exp"}">${esc(moneyIn(s.amount, code))}</span></div>`;

const rowEl = (s, code) => { const t = document.createElement("template"); t.innerHTML = rowHtml(s, code).trim(); return t.content.firstElementChild; };

/**
 * Play the demo inside `root` (an element holding ledgerDemo()). A message types itself, then drops into
 * the ledger as a new row. Runs until `root` leaves the page; waits while the tab is hidden.
 */
export function playDemo(root, code) {
  const sayEl = root.querySelector(".demo-said");
  const bub = root.querySelector(".bub");
  const rows = root.querySelector(".demo-rows");
  const list = samples(code);
  const alive = () => root.isConnected;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms)).then(() => document.hidden
    ? new Promise((r) => document.addEventListener("visibilitychange", function on() { if (!document.hidden) { document.removeEventListener("visibilitychange", on); r(); } }))
    : undefined);
  rows.replaceChildren(...[list[3], list[2], list[1]].map((s) => rowEl(s, code)));

  const showBubble = (on) => {
    const s = spring(0.55, 0.8);
    sayEl.style.transition = reducedMotion() ? "opacity .3s ease-in-out"
      : on ? "opacity .25s ease-out, transform .25s ease-out, filter .25s ease-out"
      : `opacity ${s.duration}ms ${s.easing}, transform ${s.duration}ms ${s.easing}, filter ${s.duration}ms ${s.easing}`;
    sayEl.classList.toggle("on", on);
  };

  const insert = (s) => {
    const old = [...rows.children];
    const tops = old.map((r) => r.offsetTop);
    const el = rowEl(s, code);
    rows.prepend(el);
    const leaving = old.length >= 3 ? old.at(-1) : null;
    if (leaving) Object.assign(leaving.style, { position: "absolute", left: "0", right: "0", top: `${tops.at(-1)}px` });
    if (reducedMotion()) {
      el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, easing: "ease-in-out" });
      leaving?.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 300, easing: "ease-in-out", fill: "forwards" }).finished.then(() => leaving.remove(), () => leaving.remove());
      return;
    }
    const sp = spring(0.55, 0.8);
    // New rows fall in from where the message was: down, out of a soft blur.
    el.animate([
      { opacity: 0, filter: "blur(6px)", transform: "translateY(-46px) scale(.94)" },
      { opacity: 1, filter: "blur(0px)", transform: "none" },
    ], sp);
    old.forEach((r, k) => {
      if (r === leaving) return;
      const dy = tops[k] - r.offsetTop;
      if (dy) r.animate([{ transform: `translateY(${dy}px)` }, { transform: "none" }], sp);
    });
    leaving?.animate([{ opacity: 1 }, { opacity: 0 }], { duration: Math.round(sp.duration * 0.6), easing: "ease-out", fill: "forwards" })
      .finished.then(() => leaving.remove(), () => leaving.remove());
  };

  (async () => {
    for (let i = 0; alive(); i++) {
      const s = list[i % list.length];
      bub.textContent = " ";
      showBubble(true);
      if (reducedMotion()) bub.textContent = s.said;
      else {
        for (let k = 1; k <= s.said.length; k++) {
          bub.textContent = s.said.slice(0, k);
          await sleep(s.said[k - 1] === " " ? 45 : 32);
          if (!alive()) return;
        }
      }
      await sleep(550);
      if (!alive()) return;
      showBubble(false);
      insert(s);
      await sleep(2100);
    }
  })();
}

// ---------- step bar ----------

/** Three segments that fill as the steps go by. */
export const stepBar = (count = 3) =>
  `<div class="stepbar" role="img">${"<i><b></b></i>".repeat(count)}</div>`;

export function setStep(bar, step) {
  bar.querySelectorAll("i").forEach((seg, i) => seg.classList.toggle("on", i <= step));
  bar.setAttribute("aria-label", `Step ${step + 1} of ${bar.children.length}`);
}

// ---------- finish mark ----------

/** A ring that draws itself around a check, with a short burst of the ledger's colours. */
export const finishMark = () => `<div class="finish" aria-hidden="true">
    ${Array.from({ length: 12 }, (_, i) => `<span class="spark" style="--r:${i * 30 + 8}deg;--h:${i % 2 ? 8 : 12}px;--c:var(--${["accent", "inc", "exp", "ai"][i % 4]})"><span></span></span>`).join("")}
    <span class="disc"></span>
    <svg viewBox="0 0 170 170"><defs><linearGradient id="fin-g" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" style="stop-color:var(--accent-soft)"/><stop offset="1" style="stop-color:var(--accent)"/></linearGradient></defs>
      <circle class="ring" cx="85" cy="85" r="52" pathLength="100" transform="rotate(-90 85 85)"/>
      <path class="check" d="M65 86.5 L79.4 100 L105 70" pathLength="100"/></svg>
  </div>`;

/** Play the finish mark once it is on the page. */
export function playFinish(el) {
  if (!el) return;
  const ring = el.querySelector(".ring"), check = el.querySelector(".check"), disc = el.querySelector(".disc");
  if (reducedMotion()) {
    el.querySelectorAll(".spark").forEach((s) => s.remove());
    el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 300, easing: "ease-in" });
    return;
  }
  disc.animate([{ transform: "scale(.7)" }, { transform: "none" }], spring(0.5, 0.6));
  ring.animate([{ strokeDashoffset: 100 }, { strokeDashoffset: 0 }], { duration: 600, easing: "ease-out", fill: "backwards" });
  check.animate([{ strokeDashoffset: 100 }, { strokeDashoffset: 0 }], { duration: 350, delay: 400, easing: "ease-out", fill: "backwards" });
  el.querySelectorAll(".spark > span").forEach((s) => {
    s.animate([{ transform: "translateY(-44px)", opacity: 1 }, { transform: "translateY(-78px)", opacity: 0 }],
      { duration: 900, delay: 350, easing: "ease-out", fill: "forwards" });
  });
}
