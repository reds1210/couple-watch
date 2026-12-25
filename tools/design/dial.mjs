// The chosen direction: a dual-time dial. Red hand = partner, cream hand = me.
import { polar, arc, f, SZ, clock } from "./lib.mjs";

export const BG = "#0A2F3C", CARD = "#0F3D4C", DEEP = "#06222C", CREAM = "#F4EBD3", MIST = "#9DBBC5", RED = "#F0442E", INK = "#041A22", REST = "#45ADDE", LINE = "#24505F";
export const font = "B612, 'PingFang TC', 'Noto Sans TC', sans-serif";
export const fonts = ["B612:wght@400;700", "Noto+Sans+TC:wght@500;700"];
export const look = { ground: "#C6D3D6", shadow: "#A9BABF", strap: "#17323D", metal: ["#EDEFF1", "#9AA3A9"], screen: BG, font };
export const G = {
  42: { w: 374, h: 446, cx: 187, cy: 234, R: 158, k: 1, tx: 42, ty: 25, fs: 28 },
  46: { w: 416, h: 496, cx: 208, cy: 262, R: 176, k: 1.11, tx: 46, ty: 29, fs: 30 },
};

export const svg = (w, h, inner, label, extra = "") =>
  `<svg ${label ? `role="img" aria-label="${label}"` : `aria-hidden="true"`} width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="position: absolute; left: 0; top: 0; font-family: inherit${extra}">${inner}</svg>`;
export const at = (s, { x, r, y, b, fs = 26, fw = 700, c = CREAM, al, w, lh = 1.2, ex = "" }) =>
  `<span style="position: absolute; ${x !== undefined ? `left: ${x}px; ` : ""}${r !== undefined ? `right: ${r}px; ` : ""}${y !== undefined ? `top: ${y}px; ` : ""}${b !== undefined ? `bottom: ${b}px; ` : ""}${w ? `width: ${w}px; ` : ""}${al ? `text-align: ${al}; ` : ""}font-size: ${fs}px; font-weight: ${fw}; line-height: ${lh}; color: ${c}${ex ? `; ${ex}` : ""}">${s}</span>`;
export const s = (text, fs, { fw = 700, c = CREAM, lh = 1.3, ls = 0, ex = "" } = {}) =>
  `<span style="font-size: ${f(fs)}px; font-weight: ${fw}; line-height: ${lh}; color: ${c}${ls ? `; letter-spacing: ${ls}px` : ""}${ex ? `; ${ex}` : ""}">${text}</span>`;
export const col = (y, items, { x = 0, r = 0, gap = 0, al = "center" } = {}) =>
  `<div style="position: absolute; left: ${x}px; right: ${r}px; top: ${f(y)}px; display: flex; flex-direction: column; align-items: ${al}; gap: ${gap}px">${items.join("")}</div>`;
export const btn = (label, { x, y, w, h = 66, kind = "solid", fs = 30 }) =>
  `<button type="button" style="position: absolute; left: ${x}px; top: ${y}px; width: ${w}px; height: ${h}px; border: 0; padding: 0; border-radius: ${h / 2}px; background: ${kind === "solid" ? CREAM : kind === "ink" ? INK : CARD}; color: ${kind === "solid" ? BG : CREAM}; font-family: inherit; font-size: ${fs}px; font-weight: 700">${label}</button>`;
export const head = (size, title, c = CREAM) => at(title, { x: G[size].tx, y: G[size].ty, fs: G[size].fs, lh: 1.28, c }) + clock(size);

// Angles below are degrees clockwise from the top.
export const pt = (cx, cy, r, a) => polar(cx, cy, r, a - 90);
export const ring = (cx, cy, r, a, b, color, w, cap = "round") => `<path d="${arc(cx, cy, f(r), a - 90, b - 90)}" fill="none" stroke="${color}" stroke-width="${f(w)}" stroke-linecap="${cap}"></path>`;
export const ray = (cx, cy, r1, r2, a, color, w, cap = "round") => {
  const [x1, y1] = pt(cx, cy, r1, a), [x2, y2] = pt(cx, cy, r2, a);
  return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${color}" stroke-width="${f(w)}" stroke-linecap="${cap}"></line>`;
};
export const dot = (cx, cy, r, a, size, color, hollow = false) => {
  const [x, y] = pt(cx, cy, r, a);
  return hollow ? `<circle cx="${x}" cy="${y}" r="${f(size - 1.5)}" fill="${BG}" stroke="${color}" stroke-width="3"></circle>` : `<circle cx="${x}" cy="${y}" r="${f(size)}" fill="${color}"></circle>`;
};
export const hand = (cx, cy, r1, r2, a, color, w, { halo = BG, ex = "" } = {}) =>
  `<g style="transform-origin: ${cx}px ${cy}px${ex ? `; ${ex}` : ""}">${ray(cx, cy, r1, r2, a, halo, w * 2, "butt")}${ray(cx, cy, r1, r2, a, color, w)}</g>`;
export const nums = (cx, cy, r, list, fs, c = CREAM) => list.map(([label, a]) => {
  const [x, y] = pt(cx, cy, r, a);
  return `<text x="${x}" y="${f(y + fs * 0.36)}" text-anchor="middle" font-size="${f(fs)}" font-weight="700" fill="${c}">${label}</text>`;
}).join("");
export const ticks = (cx, cy, r, n, every, { k = 1, gaps = [], gap = 5, major = CREAM, minor = MIST, o = 1 } = {}) => {
  let out = "";
  for (let i = 0; i < n; i++) {
    const a = (i / n) * 360;
    if (gaps.some((g) => Math.abs(((a - g + 540) % 360) - 180) < gap)) continue;
    const big = i % every === 0;
    out += ray(cx, cy, r, r - (big ? 13 : 7) * k, a, big ? major : minor, (big ? 3 : 1.6) * k, "butt");
  }
  return o === 1 ? out : `<g opacity="${o}">${out}</g>`;
};

export const H = (hour) => (hour / 24) * 360;
const moves = [0, 0, 0, 0, 0, 0, 0, 0.3, 0.8, 0.3, 0.15, 0.25, 0.7, 0.35, 0.1, 0.2, 0.3, 0.45, 0.95, 0.6, 0.25, 0.3, 0.1, 0];
const signals = [[8.1, 0], [12.55, 0], [18.8, 1], [21.4, 0], [22.67, 1]];
// The partner's day in the partner's own local time.
export const day = (cx, cy, r, k = 1) => ticks(cx, cy, r, 96, 4, { k, gaps: [0, 90, 180, 270] })
  + nums(cx, cy, r - 9 * k, [["0", 0], ["6", 90], ["12", 180], ["18", 270]], 21 * k)
  + ring(cx, cy, r - 32 * k, H(0.17), H(7.4), REST, 13 * k)
  + moves.map((v, h) => (v ? ray(cx, cy, r - 42 * k, r - (42 - 21 * v) * k, H(h + 0.5), CREAM, 8 * k) : "")).join("")
  + signals.map(([h, mine]) => dot(cx, cy, r - 57 * k, H(h), 6 * k, mine ? CREAM : RED, !!mine)).join("");
// A small cream pointer on the rim: my own local time.
export const mine = (cx, cy, r, a, k = 1, ex = "") => {
  const [x1, y1] = pt(cx, cy, r - 15 * k, a), [x2, y2] = pt(cx, cy, r + 5 * k, a - 3.6), [x3, y3] = pt(cx, cy, r + 5 * k, a + 3.6);
  return `<g style="transform-origin: ${cx}px ${cy}px${ex ? `; ${ex}` : ""}"><path d="M${x1} ${y1} L${x2} ${y2} L${x3} ${y3} Z" fill="${CREAM}" stroke="${BG}" stroke-width="${f(3 * k)}" stroke-linejoin="round"></path></g>`;
};
export const mini = (cx, cy, r, bg = DEEP) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${bg}"></circle>` + ticks(cx, cy, r - 3, 24, 6, { k: r / 95, major: CREAM, minor: MIST })
  + ring(cx, cy, r * 0.66, H(0.17), H(7.4), REST, r * 0.13) + hand(cx, cy, r * 0.2, r * 0.92, H(23.15), RED, r * 0.09, { halo: bg });
export const wave = (i) => 0.5 + 0.28 * Math.sin(i * 1.7) + 0.22 * Math.sin(i * 0.63 + 1);
export const size = SZ;
