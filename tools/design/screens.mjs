// Watch screens for the working prototype. Everything is drawn once at 416 x 496 (46 mm) and scaled by 0.899 for 42 mm.
import { f, arc } from "./lib.mjs";
import { BG, CARD, DEEP, CREAM, MIST, RED, REST, LINE, G, svg, at, s, col, pt, ring, ray, dot, nums, H, mini, wave } from "./dial.mjs";

export const { cx, cy, R, k } = G[46];
const W = 416, HH = 496, OFF = "#3E6470";

// Two people. Each watch shows the other person's data.
export const people = {
  L: { id: "L", size: 42, me: "阿樹", other: "小滿", otherH: 23.15, myH: 22.15, hr: 72, sleep: "7:12", dir: 48, dirName: "東北 48°", sky: "8° 晴", ago: "1 分鐘前", arc: [0.17, 7.4],
    moves: [0, 0, 0, 0, 0, 0, 0, 0.3, 0.8, 0.3, 0.15, 0.25, 0.7, 0.35, 0.1, 0.2, 0.3, 0.45, 0.95, 0.6, 0.25, 0.3, 0.1, 0], signals: [[8.1, 0], [12.55, 0], [18.8, 1], [21.4, 0]],
    stages: [["c", 0.17, 0.75], ["d", 0.75, 1.45], ["c", 1.45, 2.05], ["r", 2.05, 2.4], ["c", 2.4, 3.1], ["d", 3.1, 3.5], ["c", 3.5, 4.05], ["r", 4.05, 4.6], ["w", 4.6, 4.76], ["c", 4.76, 5.7], ["r", 5.7, 6.3], ["c", 6.3, 7.1], ["r", 7.1, 7.53]], deep: "1:04", rem: "1:50" },
  R: { id: "R", size: 46, me: "小滿", other: "阿樹", otherH: 22.15, myH: 23.15, hr: 64, sleep: "6:38", dir: 228, dirName: "西南 228°", sky: "19° 多雲", ago: "剛剛", arc: [-0.5, 6.2],
    moves: [0, 0, 0, 0, 0, 0, 0.25, 0.55, 0.9, 0.2, 0.15, 0.2, 0.6, 0.3, 0.2, 0.15, 0.25, 0.3, 0.7, 0.85, 0.3, 0.2, 0, 0], signals: [[7.1, 1], [11.55, 1], [17.8, 0], [20.4, 1]],
    stages: [["c", -0.5, 0.2], ["d", 0.2, 1.1], ["c", 1.1, 2.0], ["r", 2.0, 2.4], ["c", 2.4, 3.3], ["d", 3.3, 3.65], ["c", 3.65, 4.3], ["r", 4.3, 4.9], ["c", 4.9, 5.6], ["r", 5.6, 6.2]], deep: "1:15", rem: "1:36" },
};
const week = (name, val, unit, age, values, lo, hi) => ({ name, val, unit, age, week: values, lo, hi });
export const data = {
  R: [week("心率", "72", "BPM", "3 分", [74, 71, 76, 73, 70, 75, 72], "70", "76"), week("步數", "6,120", "步", "12 分", [8000, 5200, 9100, 7000, 3800, 10000, 6120], "3,800", "10,000"), week("變異", "48", "毫秒", "2 時", [39, 44, 36, 41, 52, 43, 48], "36", "52"),
    week("睡眠", "7:12", "小時", "今早", [6.4, 7.6, 5.9, 7.1, 8, 6.8, 7.2], "5:54", "8:00"), week("靜止", "58", "BPM", "今早", [60, 59, 61, 58, 57, 59, 58], "57", "61"), week("血氧", "97", "%", "昨晚", [96, 97, 97, 95, 98, 96, 97], "95", "98"), week("呼吸", "14.5", "次/分", "昨晚", [14.1, 14.8, 14.3, 15, 14.6, 14.2, 14.5], "14.1", "15.0")],
  L: [week("心率", "64", "BPM", "1 分", [66, 69, 65, 70, 67, 63, 64], "63", "70"), week("步數", "8,342", "步", "6 分", [7200, 9900, 6100, 8800, 10400, 5600, 8342], "5,600", "10,400"), week("變異", "55", "毫秒", "3 時", [49, 52, 58, 47, 50, 56, 55], "47", "58"),
    week("睡眠", "6:38", "小時", "今早", [7, 6.2, 6.9, 5.8, 7.4, 6.5, 6.63], "5:48", "7:24"), week("靜止", "54", "BPM", "今早", [55, 54, 56, 55, 53, 54, 54], "53", "56"), week("血氧", "98", "%", "昨晚", [97, 98, 96, 98, 97, 98, 98], "96", "98"), week("呼吸", "13.8", "次/分", "昨晚", [13.9, 14.2, 13.5, 13.7, 14, 13.6, 13.8], "13.5", "14.2")],
};

const tr = (x, y, r, n, len, w, c) => {
  const q = f(r - len / 2), step = (2 * Math.PI * q) / n;
  return `<circle cx="${x}" cy="${y}" r="${q}" fill="none" stroke="${c}" stroke-width="${f(len)}" stroke-dasharray="${f(w)} ${(step - f(w)).toFixed(3)}" stroke-dashoffset="${f(f(w) / 2)}" transform="rotate(-90 ${x} ${y})"></circle>`;
};
const blanks = (x, y, r, angles, size, bg = BG) => angles.map((a) => { const [px, py] = pt(x, y, r, a); return `<circle cx="${px}" cy="${py}" r="${f(size)}" fill="${bg}"></circle>`; }).join("");
export const face24 = (x, y, r, q) => tr(x, y, r, 96, 7 * q, 1.6 * q, MIST) + tr(x, y, r, 24, 13 * q, 3 * q, CREAM) + blanks(x, y, r - 9 * q, [0, 90, 180, 270], 15 * q) + nums(x, y, r - 9 * q, [["0", 0], ["6", 90], ["12", 180], ["18", 270]], 21 * q);
const turn = (hole, inner, time = "1.6s cubic-bezier(.4,0,.2,1)", x = cx, y = cy, more = "") => `<g style="transform-origin: ${x}px ${y}px; transform: rotate({{ ${hole} }}deg); transition: transform ${time}${more}">${inner}</g>`;
const spoke = (x, y, r1, r2, c, w, halo = BG) => ray(x, y, r1, r2, 0, halo, w * 2, "butt") + ray(x, y, r1, r2, 0, c, w);

export const show = (hole, inner, on = false) => `<sc-if value="{{ ${hole} }}" hint-placeholder-val="{{ ${on} }}">${inner}</sc-if>\n`;
const layer = (inner, bg = BG) => `<div class="enter" style="position: absolute; left: 0; top: 0; width: ${W}px; height: ${HH}px; overflow: hidden; background: ${bg}">${inner}</div>`;
export const B = (label, on, { x, y, w, h = 66, kind = "solid", fs = 30, attr = "" }) => `<button type="button" onClick="{{ ${on} }}"${attr ? ` ${attr}` : ""} style="position: absolute; left: ${x}px; top: ${y}px; width: ${w}px; height: ${h}px; border: 0; padding: 0; border-radius: ${f(h / 2)}px; background: ${kind === "solid" ? CREAM : CARD}; color: ${kind === "solid" ? BG : CREAM}; font-family: inherit; font-size: ${fs}px; font-weight: 700; cursor: pointer; touch-action: none">${label}</button>`;
const clockT = (p) => at(`{{ ${p.id}.clock }}`, { r: 48, y: 28, fs: 32, c: "#FFFFFF" });
const title = (t) => at(t, { x: 46, y: 29, fs: 30, lh: 1.28 });
const back = (p, t) => `<button type="button" onClick="{{ ${p.id}.back }}" aria-label="返回" style="position: absolute; left: 32px; top: 18px; height: 60px; border: 0; padding: 0 12px 0 6px; display: flex; align-items: center; gap: 8px; background: transparent; color: ${CREAM}; font-family: inherit; font-size: 30px; font-weight: 700; cursor: pointer"><svg aria-hidden="true" width="22" height="30" viewBox="0 0 22 30"><path d="M16 5 L6 15 L16 25" fill="none" stroke="${MIST}" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round"></path></svg>${t}</button>`;
const mask = (id, x, y, r, w, hole) => `<mask id="${id}" maskUnits="userSpaceOnUse" x="0" y="0" width="${W}" height="${HH}"><circle cx="${x}" cy="${y}" r="${r}" fill="none" stroke="#fff" stroke-width="${w}" stroke-dasharray="{{ ${hole} }}" transform="rotate(-90 ${x} ${y})"></circle></mask>`;

const glyph = {
  mood: `<circle r="24" fill="none" stroke="${CREAM}" stroke-width="5"></circle><path d="M-10 8 C-5 14 5 14 10 8" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round"></path><circle cx="-8" cy="-6" r="3.5" fill="${CREAM}"></circle><circle cx="8" cy="-6" r="3.5" fill="${CREAM}"></circle>`,
  voice: `<rect x="-10" y="-26" width="20" height="34" rx="10" fill="none" stroke="${CREAM}" stroke-width="5"></rect><path d="M-20 0 C-20 24 20 24 20 0 M0 18 V28" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round"></path>`,
  doodle: `<path d="M-22 20 C-14 -26 0 30 6 -4 C10 -24 20 -10 24 -22" fill="none" stroke="${CREAM}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"></path>`,
  clip: `<path d="M-28 2 H-14 L-7 -18 L5 20 L12 2 H28" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path>`,
  heart: `<path d="M0 22 C-30 0 -23 -22 -8 -20 C-3 -19 0 -14 0 -10 C0 -14 3 -19 8 -20 C23 -22 30 0 0 22 Z" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linejoin="round"></path>`,
  breathe: `<circle r="9" fill="${CREAM}"></circle><circle r="23" fill="none" stroke="${CREAM}" stroke-width="5"></circle>`,
  workout: `<path d="M-17 18 L-3 -1 L-15 -11 L3 -19 L15 -5 M-3 -1 L8 18" fill="none" stroke="${CREAM}" stroke-width="5.5" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="12" cy="-24" r="6" fill="${CREAM}"></circle>`,
  date: `<circle cx="-10" r="17" fill="none" stroke="${CREAM}" stroke-width="5"></circle><circle cx="10" r="17" fill="none" stroke="${CREAM}" stroke-width="5"></circle>`,
};
const grid = (p, t, items) => {
  const c = [[115, 178], [301, 178], [115, 366], [301, 366]];
  return layer(svg(W, HH, items.map(([g], i) => `<circle cx="${c[i][0]}" cy="${c[i][1]}" r="86" fill="${DEEP}"></circle>${tr(c[i][0], c[i][1], 83, 12, 6, 1.4, MIST)}${tr(c[i][0], c[i][1], 83, 4, 10, 2.4, CREAM)}<g transform="translate(${c[i][0]} ${c[i][1] - 16}) scale(1.1)">${glyph[g]}</g>`).join(""))
    + items.map(([g, label], i) => `<button type="button" onClick="{{ ${p.id}.${g} }}" style="position: absolute; left: ${c[i][0] - 86}px; top: ${c[i][1] - 86}px; width: 172px; height: 172px; border: 0; border-radius: 86px; padding: 96px 0 0; background: transparent; color: ${CREAM}; font-family: inherit; font-size: ${label.length > 2 ? 27 : 30}px; font-weight: 700; line-height: 1.2; cursor: pointer; touch-action: none">${label}</button>`).join("") + title(t) + clockT(p));
};
const pager = (p) => `<div aria-hidden="true" style="position: absolute; right: 10px; top: ${cy - 44}px; display: flex; flex-direction: column; gap: 9px">${[0, 1, 2, 3, 4].map((n) => `<span style="width: 9px; height: 9px; border-radius: 5px; background: {{ ${p.id}.d${n} }}"></span>`).join("")}</div>`;

export const screens = {
  face: (p) => {
    const i = p.id, y = 408, c = [96, 208, 320], X = (h) => f(52 + ((((h % 24) + 24) % 24) / 24) * 312), [a, b] = p.arc;
    const bar = a < 0 ? `<line x1="${X(a)}" y1="308" x2="364" y2="308" stroke="${REST}" stroke-width="10" stroke-linecap="round"></line><line x1="52" y1="308" x2="${X(b)}" y2="308" stroke="${REST}" stroke-width="10" stroke-linecap="round"></line>` : `<line x1="${X(a)}" y1="308" x2="${X(b)}" y2="308" stroke="${REST}" stroke-width="10" stroke-linecap="round"></line>`;
    const [t1, t2, t3, t4] = [[24, 0], [18, 140], [4, 180], [18, -140]].map(([r, d]) => pt(c[2], y - 18, r, p.dir + d));
    return layer(svg(W, HH, `<rect x="30" y="208" width="356" height="130" rx="34" fill="${BG}"></rect><line x1="52" y1="308" x2="364" y2="308" stroke="${LINE}" stroke-width="10" stroke-linecap="round"></line>${bar}<line x1="${X(p.otherH)}" y1="294" x2="${X(p.otherH)}" y2="322" stroke="${RED}" stroke-width="6" stroke-linecap="round"></line>`
      + mini(c[0], y, 50, BG) + `<circle cx="${c[1]}" cy="${y}" r="50" fill="${BG}"></circle><circle cx="${c[2]}" cy="${y}" r="50" fill="${BG}"></circle><path d="M${t1} L${t2} L${t3} L${t4} Z" fill="${RED}" stroke="${RED}" stroke-width="4" stroke-linejoin="round"></path>`)
      + at(`{{ ${i}.clock }}`, { x: 0, r: 0, y: 56, fs: 128, fw: 400, lh: 1.1, al: "center", c: "#FFFFFF", ex: "letter-spacing: -4px" }) + at(`{{ ${i}.top }}`, { x: 0, r: 0, y: 28, fs: 25, al: "center", c: MIST })
      + at(p.other, { x: 52, y: 222, fs: 29 }) + at(`${p.hr} BPM`, { r: 52, y: 222, fs: 29 }) + at(p.ago === "剛剛" ? "1 分鐘前" : "3 分鐘前", { x: 52, y: 260, fs: 24, fw: 400, c: MIST }) + at(`{{ ${i}.oMood }}`, { r: 52, y: 260, fs: 24, fw: 400, c: MIST })
      + at("951", { x: 158, w: 100, y: 376, fs: 36, al: "center" }) + at("天", { x: 158, w: 100, y: 414, fs: 24, al: "center" }) + at("2104", { x: 270, w: 100, y: 412, fs: 25, al: "center" })
      + `<div style="position: absolute; left: 0; top: 0; width: ${W}px; height: ${HH}px; background: #000; opacity: {{ ${i}.dim }}"></div>`
      + `<button type="button" onClick="{{ ${i}.open }}" aria-label="點小工具，打開 App" style="position: absolute; left: 24px; top: 200px; width: 368px; height: 268px; border: 0; padding: 0; background: transparent; cursor: pointer; touch-action: none"></button>`, "#000000");
  },
  p0: (p) => {
    const i = p.id, [a, b] = p.arc;
    return layer(`<button type="button" data-hold="dial" onClick="{{ ${i}.tap }}" aria-label="碰一下${p.other}，按住可以牽手" style="position: absolute; left: 0; top: 0; width: ${W}px; height: ${HH}px; border: 0; padding: 0; background: ${BG}; color: ${CREAM}; font-family: inherit; cursor: pointer; touch-action: none">
${svg(W, HH, face24(cx, cy, R, k) + ring(cx, cy, R - 32 * k, H(a), H(b), REST, 13 * k) + p.moves.map((v, h) => (v ? ray(cx, cy, R - 42 * k, R - (42 - 21 * v) * k, H(h + 0.5), CREAM, 8 * k) : "")).join("") + p.signals.map(([h, m]) => dot(cx, cy, R - 57 * k, H(h), 6 * k, m ? CREAM : RED, !!m)).join("")
    + turn(`${i}.oA`, spoke(cx, cy, R - 58 * k, R + 4 * k, RED, 6 * k))
    + `<g style="opacity: {{ ${i}.sentO }}; transition: opacity .2s .7s">${dot(cx, cy, R - 73 * k, H(p.otherH), 7 * k, CREAM, true)}</g><g style="opacity: {{ ${i}.gotO }}; transition: opacity .2s">${dot(cx, cy, R - 57 * k, H(p.otherH - 0.8), 6 * k, RED)}</g>`
    + turn(`${i}.mA`, (() => { const [x1, y1] = pt(cx, cy, R - 15 * k, 0), [x2, y2] = pt(cx, cy, R + 5 * k, -3.6), [x3, y3] = pt(cx, cy, R + 5 * k, 3.6); return `<path d="M${x1} ${y1} L${x2} ${y2} L${x3} ${y3} Z" fill="${CREAM}" stroke="${BG}" stroke-width="${f(3 * k)}" stroke-linejoin="round"></path>`; })(), "1s cubic-bezier(.4,0,.2,1)"))}
${show(`${i}.cNum`, col(cy - 62 * k, [s(p.hr, 78 * k, { lh: 1, ls: -2 }), s("BPM", 23 * k), `<span style="font-size: 25.5px; line-height: 1.3; font-weight: 400; color: {{ ${i}.subC }}">{{ ${i}.sub }}</span>`]), true)}
${show(`${i}.cTap`, col(cy - 58, [s(`{{ ${i}.tapN }} 下`, 60, { lh: 1.1 }), `<span style="position: relative; display: block; width: 180px; height: 44px; margin-top: 14px"><span style="position: absolute; left: 0; right: 0; top: 20px; height: 4px; border-radius: 2px; background: ${LINE}"></span><sc-for list="{{ ${i}.dots }}" as="d" hint-placeholder-count="1"><span style="position: absolute; left: {{ d.x }}px; top: 13px; width: 18px; height: 18px; margin-left: -9px; border-radius: 9px; background: ${CREAM}"></span></sc-for></span>`]))}
${show(`${i}.cGot`, col(cy - 66, [`<span style="display: block; width: 74px; height: 74px; border-radius: 37px; background: ${RED}; animation: {{ ${i}.pulse }}"></span>`, `<span style="margin-top: 12px; font-size: 29px; font-weight: 700; line-height: 1.3">{{ ${i}.gotTxt }}</span>`]))}
</button>` + `<span style="position: absolute; left: 44px; top: 29px; font-size: 28px; font-weight: 700; line-height: 1.3; pointer-events: none">${p.other} {{ ${i}.otherClock }}</span>` + at(`睡眠 ${p.sleep}`, { x: 44, b: 18, fs: 26, ex: "pointer-events: none" }) + at(`{{ ${i}.oMood }}`, { r: 44, b: 18, fs: 26, ex: "pointer-events: none" }) + clockT(p));
  },
  p1: (p) => grid(p, "傳送", [["mood", "心情"], ["voice", "語音"], ["doodle", "塗鴉"], ["clip", "心跳"]]),
  p2: (p) => grid(p, "一起 951 天", [["heart", "感受心跳"], ["breathe", "呼吸"], ["workout", "運動"], ["date", "約會"]]),
  p3: (p) => layer(`<div style="position: absolute; left: 34px; right: 34px; top: 78px; display: flex; flex-direction: column">${data[p.id === "L" ? "R" : "L"].map((m, n) => {
    const lo = Math.min(...m.week), hi = Math.max(...m.week), q = (m.week[6] - lo) / (hi - lo);
    return `<button type="button" onClick="{{ ${p.id}.${n === 3 ? "sleep" : `metric${n}`} }}" style="display: grid; grid-template-columns: 60px 84px minmax(0, 1fr) 64px; align-items: center; column-gap: 12px; height: 54px; box-sizing: border-box; border: 0; border-top: 2px solid ${LINE}; padding: 0; background: transparent; color: ${CREAM}; font-family: inherit; cursor: pointer; touch-action: none"><span style="font-size: 26px; font-weight: 700; line-height: 1; text-align: left">${m.name}</span><svg aria-hidden="true" width="84" height="20" viewBox="0 0 84 20"><line x1="4" y1="10" x2="80" y2="10" stroke="${MIST}" stroke-width="4" stroke-linecap="round"></line><circle cx="${f(6 + q * 72)}" cy="10" r="8" fill="${RED}" stroke="${BG}" stroke-width="4"></circle></svg><span style="font-size: 33px; font-weight: 700; line-height: 1; text-align: right">${m.val}${m.unit === "%" ? "%" : ""}</span><span style="font-size: 23px; line-height: 1; text-align: right; color: ${MIST}">${m.age}</span></button>`;
  }).join("")}</div>` + title(`${p.other}今天`) + clockT(p)),
  p4: (p) => {
    const y = 240, r = 168, q = 1.4, a = p.dir, tip = pt(cx, y, r - 28, a), l = pt(cx, y, r - 72, a - 11), e = pt(cx, y, r - 72, a + 11), m = pt(cx, y, r - 62, a);
    return layer(svg(W, HH, tr(cx, y, r, 72, 7 * q, 1.6 * q, MIST) + tr(cx, y, r, 12, 13 * q, 3 * q, CREAM) + blanks(cx, y, r - 14, [0, 90, 180, 270], 21) + nums(cx, y, r - 14, [["北", 0], ["東", 90], ["南", 180], ["西", 270]], 29) + `<path d="M${tip} L${e} L${m} L${l} Z" fill="${RED}" stroke="${RED}" stroke-width="6" stroke-linejoin="round"></path>`, `${p.other}在${p.dirName}`)
      + col(202, [s("2,104", 66, { lh: 1, ls: -2 }), s("公里", 27), s(p.ago, 24, { fw: 400, c: MIST })]) + title(p.dirName) + at(`{{ ${p.id}.otherClock }}`, { x: 44, b: 22, fs: 27 }) + at(p.sky, { r: 44, b: 22, fs: 27 }) + clockT(p));
  },
  mood: (p) => {
    const words = ["平靜", "開心", "想你", "興奮", "放鬆", "專心", "累了", "緊張", "難過", "煩躁", "生氣", "不適"], i = p.id;
    return layer(svg(W, HH, turn(`${i}.moodA`, spoke(cx, cy, 84, R - 44, CREAM, 7), ".18s ease-out")) + words.map((w, n) => { const [x, y] = pt(cx, cy, R - 14, n * 30); return `<button type="button" onClick="{{ ${i}.pick${n} }}" style="position: absolute; left: ${f(x - 32)}px; top: ${f(y - 22)}px; width: 64px; height: 44px; border: 0; padding: 0; background: transparent; color: {{ ${i}.m${n} }}; font-family: inherit; font-size: 25px; font-weight: 700; cursor: pointer; touch-action: none">${w}</button>`; }).join("")
      + col(200, [s(`{{ ${i}.moodWord }}`, 46, { lh: 1.15 })]) + B("送出", `${i}.sendMood`, { x: 150, y: 262, w: 116, h: 58, fs: 28 }) + at("心率比平常快一點", { x: 0, r: 0, b: 14, fs: 24, fw: 400, al: "center", c: MIST }) + back(p, "心情") + clockT(p));
  },
  doodle: (p) => {
    const i = p.id, line = (h, c) => `<path d="{{ ${i}.${h} }}" fill="none" stroke="${c}" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"></path>`;
    return layer(show(`${i}.blank`, at("用手指畫", { x: 0, r: 0, y: 220, fs: 30, fw: 400, al: "center", c: MIST })) + svg(W, HH, line("dc", CREAM) + line("dr", RED) + line("db", REST)) + `<div data-pad="1" style="position: absolute; left: 0; top: 0; width: ${W}px; height: ${HH}px; cursor: crosshair; touch-action: none"></div>`
      + `<div style="position: absolute; left: 40px; top: 398px; width: 222px; height: 68px; border-radius: 34px; background: ${CARD}; display: flex; align-items: center; justify-content: space-between; padding: 0 12px; box-sizing: border-box">${[["ink0", "i0", CREAM, "米白"], ["ink1", "i1", RED, "紅"], ["ink2", "i2", REST, "藍"]].map(([on, h, c, l]) => `<button type="button" onClick="{{ ${i}.${on} }}" aria-label="${l}" style="width: 48px; height: 60px; border: 0; padding: 0; background: transparent; cursor: pointer"><span style="display: block; width: 28px; height: 28px; margin: 0 auto; border-radius: 22px; background: ${c}; outline: 3px solid {{ ${i}.${h} }}; outline-offset: 4px"></span></button>`).join("")}<button type="button" onClick="{{ ${i}.undo }}" aria-label="復原" style="width: 44px; height: 60px; border: 0; padding: 0; background: transparent; cursor: pointer"><svg aria-hidden="true" width="36" height="36" viewBox="0 0 36 36"><path d="M28 14 H8 M16 6 L8 14 L16 22 M28 14 C36 14 36 28 26 28 H18" fill="none" stroke="${CREAM}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"></path></svg></button></div>`
      + B("送出", `${i}.sendDoodle`, { x: 272, y: 398, w: 104, h: 68, fs: 27 }) + back(p, "塗鴉") + clockT(p));
  },
  drawn: (p) => {
    const i = p.id, line = (h, c) => `<path d="{{ ${i}.${h} }}" fill="none" stroke="${c}" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"></path>`;
    return layer(svg(W, HH, line("rc", CREAM) + line("rr", RED) + line("rb", REST), `${p.other}的塗鴉`) + title(`${p.other}畫的`) + B("回碰", `${i}.a`, { x: 44, y: 398, w: 200, h: 68 }) + B("重播", `${i}.b`, { x: 256, y: 398, w: 116, h: 68, kind: "card", fs: 27 }) + clockT(p));
  },
  voice: (p) => {
    const i = p.id, y = 234, r = 153, n = 60;
    return layer(svg(W, HH, mask(`${i}vm`, cx, y, 128, 90, `${i}.recDash`) + Array.from({ length: n }, (_, q) => dot(cx, y, r - 8, q * 6, 3, OFF)).join("") + `<g mask="url(#${i}vm)">${Array.from({ length: n }, (_, q) => ray(cx, y, r - 14 - 38 * wave(q), r - 4, q * 6 + 1, CREAM, 8)).join("")}</g>` + turn(`${i}.recA`, spoke(cx, y, 80, r + 4, CREAM, 6), ".1s linear", cx, y))
      + col(190, [s(`{{ ${i}.recT }}`, 54, { lh: 1.1, ls: -1 }), s("最長 30 秒", 24, { fw: 400, c: MIST })]) + B("取消", `${i}.back`, { x: 56, y: 406, w: 138, h: 66, kind: "card", fs: 28 }) + B("送出", `${i}.sendRec`, { x: 206, y: 406, w: 154, h: 66, fs: 29 }) + title("語音") + clockT(p));
  },
  clip: (p) => {
    const i = p.id, y = 234, r = 153, beats = Array.from({ length: 16 }, (_, q) => (q + 0.5) * 22.5);
    return layer(svg(W, HH, mask(`${i}cm`, cx, y, 128, 90, `${i}.recDash`) + tr(cx, y, r, 60, 9, 2, MIST) + tr(cx, y, r, 12, 15, 3.4, CREAM) + `<g mask="url(#${i}cm)">${beats.map((a) => dot(cx, y, r - 36, a, 11, CREAM)).join("")}</g>` + turn(`${i}.recA`, spoke(cx, y, r - 18, r + 8, CREAM, 8), ".1s linear", cx, y))
      + col(178, [s(p.id === "L" ? "64" : "72", 72, { lh: 1, ls: -2 }), s("BPM", 26), s(`{{ ${i}.recT }} / 0:15`, 24, { fw: 400, c: MIST })]) + B("取消", `${i}.back`, { x: 56, y: 406, w: 138, h: 66, kind: "card", fs: 28 }) + B("送出", `${i}.sendRec`, { x: 206, y: 406, w: 154, h: 66, fs: 29 }) + title("我的心跳") + clockT(p));
  },
  wait: (p) => layer(svg(W, HH, tr(cx, cy, R, 60, 7 * k, 1.6 * k, MIST) + tr(cx, cy, R, 12, 13 * k, 3 * k, CREAM) + `<g class="seek" style="transform-origin: ${cx}px ${cy}px; transform: rotate(230deg); opacity: .55">${spoke(cx, cy, 104, R - 26, RED, 10)}</g>${spoke(cx, cy, 104, R - 26, CREAM, 10)}`)
    + col(214, [s(`等${p.other}`, 40, { lh: 1.2 }), s(`{{ ${p.id}.act }}`, 26, { fw: 400, c: MIST })]) + B("取消", `${p.id}.back`, { x: 148, y: 312, w: 120, h: 58, kind: "card", fs: 27 }) + title("一起") + clockT(p)),
  hands: (p) => {
    const i = p.id, arcs = (h, r, c) => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${c}" stroke-width="8" stroke-dasharray="{{ ${i}.${h} }}" style="opacity: {{ ${i}.arcO }}; transition: stroke-dasharray 1s linear, opacity .6s" transform="rotate(-90 ${cx} ${cy})"></circle>`;
    const one = (hole, o, c) => `<g style="transform-origin: ${cx}px ${cy}px; transform: rotate({{ ${i}.${hole} }}deg); opacity: {{ ${i}.${o} }}; transition: transform .7s cubic-bezier(.4,0,.2,1), opacity .4s">${ray(cx, cy, 74, R - 12, 0, c, 11)}</g>`;
    return layer(svg(W, HH, tr(cx, cy, R, 60, 7 * k, 1.6 * k, MIST) + tr(cx, cy, R, 12, 13 * k, 3 * k, CREAM) + arcs("hD1", 142, RED) + arcs("hD2", 128, CREAM) + one("otA", "otO", RED) + one("meA", "meO", CREAM))
      + col(216, [s(`{{ ${i}.hT }}`, 40, { lh: 1.2 }), s(`{{ ${i}.hS }}`, 27, { c: MIST })]) + at(`{{ ${i}.hF }}`, { x: 0, r: 0, b: 16, fs: 25, fw: 400, al: "center", c: MIST }) + title("牽手") + clockT(p));
  },
  heart: (p) => {
    const i = p.id, X = (n) => f(76 + n * 24.6), Y = (b) => f(334 - (b - 60) * 5.4);
    const end = (h, c, d) => `<circle cx="${X(12)}" cy="{{ ${i}.${h} }}" r="10" fill="${c}" stroke="${BG}" stroke-width="4" style="transform-box: fill-box; transform-origin: center; animation: beat {{ ${i}.${d} }} ease-out infinite"></circle>`;
    return layer(svg(W, HH, [60, 70, 80].map((b) => `<line x1="76" y1="${Y(b)}" x2="384" y2="${Y(b)}" stroke="${LINE}" stroke-width="2"></line><text x="64" y="${f(Y(b) + 8)}" text-anchor="end" font-size="23" fill="${MIST}">${b}</text>`).join("")
      + `<path d="{{ ${i}.pM }}" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><path d="{{ ${i}.pO }}" fill="none" stroke="${RED}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path>${end("yM", CREAM, "beatM")}${end("yO", RED, "beatO")}<circle cx="54" cy="104" r="8" fill="${RED}"></circle><circle cx="230" cy="104" r="8" fill="${CREAM}"></circle><text x="384" y="370" text-anchor="end" font-size="23" fill="${MIST}">現在</text>`)
      + at(`{{ ${i}.feelS }}`, { x: 76, y: 348, fs: 23, fw: 400, c: MIST }) + at(p.other, { x: 72, y: 87, fs: 27 }) + at("我", { x: 248, y: 87, fs: 27 }) + at(`{{ ${i}.hrO }}`, { x: 44, y: 116, fs: 92, lh: 1.05, ex: "letter-spacing: -3px" }) + at(`{{ ${i}.hrM }}`, { x: 220, y: 116, fs: 92, lh: 1.05, ex: "letter-spacing: -3px" })
      + B(`{{ ${i}.feelT }}`, `${i}.feelKey`, { x: 48, y: 392, w: 212, h: 70, attr: `data-hold="feel"` }) + B("停止", `${i}.stop`, { x: 270, y: 392, w: 98, h: 70, kind: "card", fs: 27 }) + title("心跳") + clockT(p));
  },
  breathe: (p) => {
    const y = 250;
    return layer(svg(W, HH, ring(cx, y, R - 9, 4, 116, REST, 13) + ring(cx, y, R - 9, 124, 176, MIST, 13) + ring(cx, y, R - 9, 184, 356, LINE, 13) + `<circle class="lung" style="transform-origin: ${cx}px ${y}px" cx="${cx}" cy="${y}" r="114" fill="${CARD}"></circle><g class="sweep" style="transform-origin: ${cx}px ${y}px">${ray(cx, y, 124, R + 4, -2.2, RED, 9)}${ray(cx, y, 124, R + 4, 2.2, CREAM, 9)}</g>`)
      + `<div style="position: absolute; left: 0; right: 0; top: 214px; height: 70px; text-align: center; font-size: 52px; font-weight: 700; line-height: 70px; color: ${CREAM}"><span class="in" style="position: absolute; left: 0; right: 0">吸氣</span><span class="keep" style="position: absolute; left: 0; right: 0; opacity: 0">停一下</span><span class="out" style="position: absolute; left: 0; right: 0; opacity: 0">吐氣</span></div>`
      + `<span style="position: absolute; left: 50px; bottom: 22px; display: flex; align-items: center; gap: 8px; font-size: 28px; font-weight: 700; line-height: 1.2"><span style="width: 16px; height: 16px; border-radius: 8px; background: ${RED}"></span>{{ ${p.id}.hrO }}</span><span style="position: absolute; right: 50px; bottom: 22px; display: flex; align-items: center; gap: 8px; font-size: 28px; font-weight: 700; line-height: 1.2"><span style="width: 16px; height: 16px; border-radius: 8px; background: ${CREAM}"></span>{{ ${p.id}.hrM }}</span>` + title("呼吸") + clockT(p));
  },
  workout: (p) => {
    const i = p.id, x = (km) => f(52 + (km / 3) * 312), you = i === "L" ? 2.41 : 2.21, me = i === "L" ? 2.21 : 2.41;
    const lane = (y, name, bpm, km, pace, c) => `<div style="position: absolute; left: 44px; right: 40px; top: ${y}px; display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: end"><span style="display: flex; flex-direction: column"><span style="display: flex; align-items: center; gap: 10px"><span style="width: 16px; height: 16px; border-radius: 8px; background: ${c}"></span>${s(name, 26)}</span><span style="display: flex; align-items: baseline; gap: 6px">${s(`{{ ${i}.${bpm} }}`, 66, { lh: 1.05, ls: -2 })}${s("BPM", 22, { c: MIST })}</span></span><span style="display: flex; flex-direction: column; align-items: flex-end; padding-bottom: 6px">${s(`{{ ${i}.${km} }} 公里`, 28)}${s(pace, 24, { fw: 400, c: MIST })}</span></div>`;
    return layer(svg(W, HH, `<line x1="52" y1="368" x2="364" y2="368" stroke="${LINE}" stroke-width="6" stroke-linecap="round"></line>` + [0, 1, 2, 3].map((n) => `<line x1="${x(n)}" y1="358" x2="${x(n)}" y2="378" stroke="${MIST}" stroke-width="3"></line>`).join("") + `<circle cx="${x(me)}" cy="368" r="13" fill="${CREAM}" stroke="${BG}" stroke-width="4"></circle><circle cx="${x(you)}" cy="368" r="13" fill="${RED}" stroke="${BG}" stroke-width="4"></circle>`)
      + lane(80, p.other, "hrRunO", "kmO", i === "L" ? "7:38 / 公里" : "8:19 / 公里", RED) + lane(214, "我", "hrRunM", "kmM", i === "L" ? "8:19 / 公里" : "7:38 / 公里", CREAM) + B("打氣", `${i}.cheer`, { x: 48, y: 398, w: 212, h: 68 }) + B("結束", `${i}.stop`, { x: 270, y: 398, w: 98, h: 68, kind: "card", fs: 27 }) + title(`{{ ${i}.cheerT }}`) + clockT(p));
  },
  date: (p) => {
    const i = p.id, a = (h) => (h - 18) * 60;
    return layer(svg(W, HH, tr(cx, cy, R, 72, 8.4, 1.9, MIST) + tr(cx, cy, R, 6, 15.6, 3.6, CREAM) + blanks(cx, cy, R - 10, [0, 60, 120, 180, 240, 300], 18) + nums(cx, cy, R - 10, [18, 19, 20, 21, 22, 23].map((h) => [h, a(h)]), 23) + ray(cx, cy, R - 62, R - 40, a(22.15), CREAM, 7) + spoke(cx, cy, 0, 0, BG, 0))
      + col(202, [s("開始了", 44, { lh: 1.2 }), s(`{{ ${i}.dateT }}`, 28), s("正在記錄", 24, { fw: 400, c: MIST })]) + B("結束", `${i}.stop`, { x: 148, y: 330, w: 120, h: 58, kind: "card", fs: 27 }) + title("約會中") + clockT(p));
  },
  notif: (p) => {
    const i = p.id;
    return layer(svg(W, HH, mini(72, 50, 26)) + `<div style="position: absolute; left: 44px; right: 24px; top: 88px; display: flex; flex-direction: column; gap: 2px">${s(`{{ ${i}.nT }}`, 46, { lh: 1.25 })}${s(`{{ ${i}.nS }}`, 26, { fw: 400, c: MIST })}</div>`
      + show(`${i}.nLine`, `<div style="position: absolute; left: 44px; top: 196px; width: 328px; height: 64px"><span style="position: absolute; left: 0; right: 0; top: 22px; height: 4px; border-radius: 2px; background: ${LINE}"></span><sc-for list="{{ ${i}.nDots }}" as="d" hint-placeholder-count="1"><span style="position: absolute; left: {{ d.x }}px; top: 24px; width: {{ d.z }}px; height: {{ d.z }}px; margin-left: {{ d.g }}px; margin-top: {{ d.g }}px; border-radius: 20px; background: ${RED}; opacity: {{ d.o }}"></span></sc-for>${at(`{{ ${i}.nL }}`, { x: 0, y: 38, fs: 21, fw: 400, c: MIST })}${at(`{{ ${i}.nR }}`, { r: 0, y: 38, fs: 21, fw: 400, c: MIST })}</div>`)
      + show(`${i}.nMood`, `<div style="position: absolute; left: 44px; top: 210px; width: 328px; height: 30px">${Array.from({ length: 12 }, (_, n) => `<span style="position: absolute; left: ${f(9 + n * 27.3)}px; top: 9px; width: 10px; height: 10px; border-radius: 5px; background: ${OFF}"></span>`).join("")}<span style="position: absolute; left: {{ ${i}.nMoodX }}px; top: 0; width: 28px; height: 28px; margin-left: -14px; border-radius: 14px; background: ${RED}"></span></div>`)
      + show(`${i}.nVoice`, (() => { const bars = (c) => Array.from({ length: 28 }, (_, n) => `<span style="flex: none; width: 6px; height: ${f(8 + 40 * wave(n))}px; border-radius: 3px; background: ${c}"></span>`).join(""), row = (c) => `<div style="width: 328px; height: 52px; display: flex; align-items: center; justify-content: space-between">${bars(c)}</div>`; return `<div style="position: absolute; left: 44px; top: 200px; width: 328px; height: 52px">${row(OFF)}<div style="position: absolute; left: 0; top: 0; width: {{ ${i}.nW }}px; height: 52px; overflow: hidden">${row(CREAM)}</div></div>`; })())
      + show(`${i}.nMeet`, svg(W, HH, `<line x1="60" y1="224" x2="356" y2="224" stroke="${LINE}" stroke-width="4" stroke-linecap="round" stroke-dasharray="2 14"></line><circle cx="150" cy="224" r="15" fill="${RED}"></circle><circle cx="266" cy="224" r="13.5" fill="${BG}" stroke="${CREAM}" stroke-width="4"></circle>`))
      + B(`{{ ${i}.nA }}`, `${i}.a`, { x: 44, y: 274, w: 328, h: 84, fs: 34 }) + B(`{{ ${i}.nB }}`, `${i}.b`, { x: 44, y: 370, w: 328, h: 84, fs: 34, kind: "card" }) + clockT(p));
  },
  info: (p) => layer(svg(W, HH, tr(cx, 248, R, 60, 7 * k, 1.6 * k, OFF)) + `<div style="position: absolute; left: 52px; right: 52px; top: 0; height: ${HH}px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6px; text-align: center">${s(`{{ ${p.id}.iT }}`, 40, { lh: 1.25 })}${s(`{{ ${p.id}.iS }}`, 27, { fw: 400, c: MIST })}</div>`),
  sleep: (p) => {
    const y = 252, a = (h) => (h / 12) * 360, band = { w: [R - 22, CREAM], r: [R - 40, "#9AD3EE"], c: [R - 58, REST], d: [R - 76, "#2A86B5"] };
    return layer(svg(W, HH, tr(cx, y, R, 60, 7 * k, 1.6 * k, MIST) + tr(cx, y, R, 12, 13 * k, 3 * k, CREAM) + blanks(cx, y, R - 10, [0, 90, 180, 270], 17) + nums(cx, y, R - 10, [["12", 0], ["3", 90], ["6", 180], ["9", 270]], 23) + p.stages.map(([t, x1, x2]) => ring(cx, y, band[t][0], a(x1) + 1, a(x2) - 1, band[t][1], 14, "butt")).join("")
      + `<circle cx="62" cy="454" r="9" fill="#2A86B5"></circle><circle cx="226" cy="454" r="9" fill="#9AD3EE"></circle>`, "睡眠階段") + col(208, [s(p.sleep, 51, { lh: 1.05, ls: -1 }), s("小時", 25, { fw: 400, c: MIST })]) + at(`深 ${p.deep}`, { x: 80, y: 438, fs: 27 }) + at(`動眼 ${p.rem}`, { x: 244, y: 438, fs: 27 }) + back(p, "睡眠") + clockT(p));
  },
  trend: (p) => {
    const i = p.id;
    return layer(`<div style="position: absolute; left: 46px; top: 80px; display: flex; align-items: baseline; gap: 8px">${s(`{{ ${i}.wVal }}`, 78, { lh: 1.05, ls: -2 })}${s(`{{ ${i}.wUnit }}`, 26, { c: MIST })}</div>` + svg(W, HH, `<line x1="60" y1="220" x2="354" y2="220" stroke="${LINE}" stroke-width="2"></line><line x1="60" y1="330" x2="354" y2="330" stroke="${LINE}" stroke-width="2"></line><path d="{{ ${i}.wPath }}" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="354" cy="{{ ${i}.wY }}" r="12" fill="${RED}" stroke="${BG}" stroke-width="4"></circle>` + ["日", "一", "二", "三", "四", "五", "六"].map((d, n) => `<text x="${60 + n * 49}" y="376" text-anchor="middle" font-size="24" font-weight="700" fill="${n === 6 ? CREAM : MIST}">${d}</text>`).join(""))
      + at(`七天 {{ ${i}.wLo }}–{{ ${i}.wHi }}`, { x: 0, r: 0, y: 408, fs: 27, al: "center" }) + at(`{{ ${i}.wAge }}`, { r: 48, y: 122, fs: 25, fw: 400, c: MIST }) + back(p, `{{ ${i}.wName }}`) + clockT(p));
  },
};
export const flags = { face: "face", p0: "p0", p1: "p1", p2: "p2", p3: "p3", p4: "p4", mood: "isMood", doodle: "isDoodle", drawn: "isDrawn", voice: "isVoice", clip: "isClip", wait: "isWait", hands: "isHands", heart: "isHeart", breathe: "isBreathe", workout: "isWorkout", date: "isDate", notif: "isNotif", info: "isInfo", sleep: "isSleep", trend: "isTrend" };
export const watchFace = (p, first) => Object.entries(flags).map(([key, flag]) => show(`${p.id}.${flag}`, screens[key](p), key === first)).join("") + show(`${p.id}.pages`, pager(p), first === "p0");
// Motion used by the screens.
export const motion = `@keyframes beat{0%{transform:scale(1)}16%{transform:scale(1.5)}60%,100%{transform:scale(1)}}
@keyframes enter{from{opacity:.2;transform:translateY(14px)}to{opacity:1;transform:none}}
@keyframes seek{from{transform:rotate(230deg)}to{transform:rotate(340deg)}}
@keyframes sweep{from{transform:rotate(0deg)}to{transform:rotate(360deg)}}
@keyframes lung{0%{transform:scale(.62)}33%,50%{transform:scale(1.12)}100%{transform:scale(.62)}}
@keyframes wIn{0%,33%{opacity:1}34%,100%{opacity:0}}
@keyframes wKeep{0%,33%{opacity:0}34%,50%{opacity:1}51%,100%{opacity:0}}
@keyframes wOut{0%,50%{opacity:0}51%,100%{opacity:1}}
${[0, 1].map((n) => `@keyframes pulse${n}{0%{transform:scale(.55)}40%{transform:scale(1.18)}100%{transform:scale(1)}}`).join("\n")}
.enter{animation:enter .22s ease-out}.seek{animation:seek 2.4s ease-in-out infinite alternate}.sweep{animation:sweep 12s linear infinite}.lung{animation:lung 12s ease-in-out infinite}.in{animation:wIn 12s linear infinite}.keep{animation:wKeep 12s linear infinite}.out{animation:wOut 12s linear infinite}`;
