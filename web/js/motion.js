// Motion for changes the user asked for (tab, month, mode). Background sync re-renders stay still.

import { num } from "./format.js";

const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const KINDS = ["m-fade", "m-next", "m-prev", "m-pop", "m-sweep"];

/** True when the system asks for less motion. */
export const reducedMotion = () => reduced.matches;

/** Replay a CSS animation class on `el` (see "Motion" in styles.css). */
export function play(el, kind) {
  if (!el || !kind || reduced.matches) return;
  el.classList.remove(...KINDS);
  void el.offsetWidth; // restart the animation
  el.classList.add(`m-${kind}`);
  const done = (e) => { if (e.target === el) { el.classList.remove(`m-${kind}`); el.removeEventListener("animationend", done); } };
  el.addEventListener("animationend", done);
}

/** Count the strip's amounts up from the values shown before this render. */
export function countUp(wrap, animate) {
  const cells = [...wrap.querySelectorAll("[data-n]")];
  const prev = wrap._shown || [];
  wrap._shown = cells.map((c) => Number(c.dataset.n));
  if (!animate || reduced.matches) return;
  const t0 = performance.now(), ms = 520;
  const ease = (x) => 1 - Math.pow(1 - x, 3);
  const frame = (now) => {
    const k = ease(Math.min((now - t0) / ms, 1));
    cells.forEach((c, i) => {
      if (!c.isConnected) return;
      const to = wrap._shown[i], from = prev[i] ?? 0;
      c.textContent = num(from + (to - from) * k);
    });
    if (k < 1) requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
}

// ---------- springs (same parameters as SwiftUI's .spring(response:dampingFraction:)) ----------

const linearOK = typeof CSS !== "undefined" && CSS.supports?.("animation-timing-function", "linear(0, 1)");
const springs = new Map();

/** {duration (ms), easing} for a spring, as a CSS linear() curve (a close cubic-bezier on old engines). */
export function spring(response = 0.55, damping = 0.825) {
  const key = `${response}/${damping}`;
  if (springs.has(key)) return springs.get(key);
  const w0 = (2 * Math.PI) / response;
  const zw = damping * w0;
  const duration = Math.min(1400, Math.round((-Math.log(0.002) / zw) * 1000));
  let easing;
  if (!linearOK) easing = damping < 0.8 ? "cubic-bezier(.34, 1.3, .64, 1)" : "cubic-bezier(.22, 1, .36, 1)";
  else {
    const wd = w0 * Math.sqrt(Math.max(1 - damping * damping, 1e-6));
    const x = (t) => damping >= 1
      ? 1 - Math.exp(-w0 * t) * (1 + w0 * t)
      : 1 - Math.exp(-zw * t) * (Math.cos(wd * t) + (zw / wd) * Math.sin(wd * t));
    const n = 40, pts = [];
    for (let i = 0; i <= n; i++) pts.push(i === n ? 1 : +x((duration / 1000) * (i / n)).toFixed(4));
    easing = `linear(${pts.join(", ")})`;
  }
  const s = { duration, easing };
  springs.set(key, s);
  return s;
}

/** Fade and lift `el` in once, after `delay` seconds (SwiftUI Arrive). Reduced motion: fade only. */
export function arrive(el, delay = 0) {
  if (!el) return;
  const s = spring(0.6, 0.85);
  const frames = reduced.matches ? [{ opacity: 0 }, { opacity: 1 }] : [{ opacity: 0, transform: "translateY(18px)" }, { opacity: 1, transform: "none" }];
  el.animate(frames, { duration: reduced.matches ? 250 : s.duration, easing: reduced.matches ? "ease" : s.easing, delay: delay * 1000, fill: "backwards" });
}

/**
 * Animate a number shown in `el` from the value it shows now to `to`, formatted with `fmt`.
 * Reduced motion: the new value appears at once.
 */
export function countTo(el, to, fmt, ms = 450) {
  if (!el) return;
  cancelAnimationFrame(el._countRaf);
  const from = Number.isFinite(el._countVal) ? el._countVal : to;
  el._countVal = to;
  if (from === to || reduced.matches) { el.textContent = fmt(to); return; }
  const t0 = performance.now();
  const frame = (now) => {
    const k = Math.min((now - t0) / ms, 1);
    const e = 1 - Math.pow(1 - k, 3);
    el.textContent = fmt(k < 1 ? from + (to - from) * e : to);
    if (k < 1) el._countRaf = requestAnimationFrame(frame);
  };
  el._countRaf = requestAnimationFrame(frame);
}

// The moving backdrops stop while the tab is hidden (see .aurora in styles.css).
document.addEventListener("visibilitychange", () => document.documentElement.classList.toggle("bg-hidden", document.hidden));
