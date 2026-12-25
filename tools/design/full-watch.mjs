// Every watch screen in the chosen dial look.
import { watch, clock, save, tapLogic, f, W, H as HT } from "./lib.mjs";
import { BG, CARD, DEEP, CREAM, MIST, RED, INK, REST, LINE, font, fonts, look, G, svg, at, s, col, btn, head, pt, ring, ray, dot, hand, nums, ticks, H, day, mine, mini, wave } from "./dial.mjs";

const put = (name, title, size, screen, opt = {}) =>
  save(name, { title, w: W, h: HT, fonts, css: opt.css, logic: opt.logic, holes: opt.holes, body: watch(size, { ...look, screen: opt.bg ?? BG }, screen) });

// ---------------------------------------------------------------- touch
for (const size of [42, 46]) {
  const g = G[size], { cx, cy, R, k } = g;
  const vals = { spin: ["rotate(0deg)", "rotate(375deg)"], stamp: ["0", "1"], sub: ["3 分鐘前", "已送出"] };
  put(size === 42 ? "W11-partner-42" : "W12-partner-46", "對方", size, `<button type="button" onClick="{{ send }}" aria-label="碰一下小滿" style="position: absolute; left: 0; top: 0; width: ${g.w}px; height: ${g.h}px; border: 0; padding: 0; background: ${BG}; color: ${CREAM}; font-family: inherit; cursor: pointer; overflow: hidden">
${svg(g.w, g.h, day(cx, cy, R, k)
    + hand(cx, cy, R - 58 * k, R + 4 * k, H(23.15), RED, 6 * k)
    + `<g style="opacity: {{stamp}}; transition: opacity .2s .8s">${dot(cx, cy, R - 72 * k, H(23.15), 8 * k, CREAM)}</g>`
    + mine(cx, cy, R, H(22.15), k, "transform: {{spin}}; transition: transform .9s cubic-bezier(.4,0,.2,1)"))}
${col(cy - 62 * k, [s("72", 78 * k, { lh: 1, ls: -2 }), s("BPM", 23 * k), s("{{sub}}", 23 * k, { fw: 400, c: MIST })])}
${at("小滿 23:09", { x: g.tx - 2, y: g.ty, fs: 27, lh: 1.3 })}
${at(size === 42 ? "睡 7:12" : "睡眠 7:12", { x: g.tx - 2, b: 18, fs: size === 42 ? 24 : 26 })}${at("平靜", { r: g.tx - 2, b: 18, fs: size === 42 ? 24 : 26 })}
</button>${clock(size)}`, { logic: tapLogic(vals), holes: vals });
}

// What arrives on the wrist when the app is closed.
put("W13-received-42", "收到想你", 42, svg(374, 446, mini(64, 44, 23)
  + `<line x1="44" y1="194" x2="330" y2="194" stroke="${LINE}" stroke-width="4" stroke-linecap="round"></line>`
  + [0, 1, 2, 3, 4, 5, 6].map((i) => `<line x1="${44 + i * 47.6}" y1="206" x2="${44 + i * 47.6}" y2="${i % 3 ? 212 : 217}" stroke="${MIST}" stroke-width="2"></line>`).join("")
  + [0, 0.45, 0.9, 2.4, 2.85].map((v) => `<circle cx="${f(44 + v * 47.6)}" cy="194" r="11" fill="${RED}"></circle>`).join(""))
  + at("小滿碰了你", { x: 40, y: 80, fs: 44 }) + at("剛剛・敲了 5 下", { x: 41, y: 136, fs: 25, fw: 400, c: MIST })
  + btn("回碰", { x: 40, y: 240, w: 294, h: 80, fs: 33 }) + btn("感受", { x: 40, y: 330, w: 294, h: 80, fs: 33, kind: "card" }) + clock(42));

{ // Record a rhythm: the ring is six seconds long.
  const { cx, cy, R, k } = G[46], a = (sec) => (sec / 6) * 360, taps = [0, 0.4, 0.8, 1.7, 2.25];
  put("W14-rhythm-46", "敲節奏", 46, svg(416, 496, ticks(cx, cy, R, 60, 10, { k, gaps: [0, 60, 120, 180, 240, 300] })
    + nums(cx, cy, R - 9 * k, [0, 1, 2, 3, 4, 5].map((i) => [i, i * 60]), 23)
    + ring(cx, cy, R - 38, 0, a(2.7), MIST, 4) + taps.map((v) => dot(cx, cy, R - 38, a(v), 12, CREAM)).join("")
    + hand(cx, cy, R - 62, R + 4, a(2.7), CREAM, 6))
    + col(178, [s("5 下", 58, { lh: 1.1 }), s("2.7 秒", 27, { fw: 400, c: MIST })]) + btn("送出", { x: 143, y: 292, w: 130, h: 64 }) + head(46, "敲節奏"));
}

{ // Complications on a plain face.
  const y = 408, c = [96, 208, 320];
  const X = (h) => 52 + (h / 24) * 312;
  put("W15-face-46", "錶面小工具", 46, svg(416, 496, `<rect x="30" y="208" width="356" height="130" rx="34" fill="${BG}"></rect>`
    + `<line x1="52" y1="308" x2="364" y2="308" stroke="${LINE}" stroke-width="10" stroke-linecap="round"></line><line x1="${f(X(0.4))}" y1="308" x2="${f(X(7.2))}" y2="308" stroke="${REST}" stroke-width="10" stroke-linecap="round"></line>`
    + `<line x1="${f(X(23.15))}" y1="294" x2="${f(X(23.15))}" y2="322" stroke="${RED}" stroke-width="6" stroke-linecap="round"></line>`
    + mini(c[0], y, 50, BG) + `<circle cx="${c[1]}" cy="${y}" r="50" fill="${BG}"></circle><circle cx="${c[2]}" cy="${y}" r="50" fill="${BG}"></circle>`
    + `<path d="M${c[2] + 15} ${y - 36} L${c[2] + 8} ${y - 6} L${c[2] - 1} ${y - 20} L${c[2] - 15} ${y - 27} Z" fill="${RED}" stroke="${RED}" stroke-width="4" stroke-linejoin="round"></path>`)
    + at("22:09", { x: 0, r: 0, y: 56, fs: 128, fw: 400, lh: 1.1, al: "center", c: "#FFFFFF", ex: "letter-spacing: -4px" }) + at("12 月 26 日 週六", { x: 0, r: 0, y: 28, fs: 25, al: "center", c: MIST })
    + at("小滿", { x: 52, y: 222, fs: 29 }) + at("72 BPM", { r: 52, y: 222, fs: 29 }) + at("3 分鐘前", { x: 52, y: 260, fs: 24, fw: 400, c: MIST }) + at("平靜", { r: 52, y: 260, fs: 24, fw: 400, c: MIST })
    + at("951", { x: 158, w: 100, y: 376, fs: 36, al: "center" }) + at("天", { x: 158, w: 100, y: 414, fs: 24, al: "center" })
    + at("2104", { x: 270, w: 100, y: 408, fs: 27, al: "center" }), { bg: "#000000" });
}

put("W16-stack-46", "智慧堆疊", 46, svg(416, 496, `<rect x="18" y="82" width="380" height="216" rx="46" fill="${BG}"></rect><rect x="18" y="310" width="380" height="150" rx="46" fill="${BG}"></rect>` + mini(112, 190, 74, DEEP)
  + `<line x1="50" y1="424" x2="366" y2="424" stroke="${LINE}" stroke-width="8" stroke-linecap="round"></line><line x1="50" y1="424" x2="240" y2="424" stroke="${CREAM}" stroke-width="8" stroke-linecap="round"></line>`)
  + at("小滿", { x: 208, y: 104, fs: 33 }) + at("72 BPM", { x: 208, y: 146, fs: 25 }) + at("3 分鐘前", { x: 208, y: 176, fs: 24, fw: 400, c: MIST }) + btn("碰一下", { x: 204, y: 216, w: 166, h: 64, fs: 27 })
  + at("在一起 951 天", { x: 50, y: 330, fs: 31 }) + at("三週年還有 145 天", { x: 50, y: 372, fs: 25, fw: 400, c: MIST }) + clock(46), { bg: "#000000" });

// ---------------------------------------------------------------- heartbeat
const PARTNER = [70, 71, 71, 73, 75, 76, 74, 73, 71, 72, 74, 73, 72], ME = [66, 66, 65, 64, 63, 64, 65, 66, 66, 65, 64, 64, 64];
const path = (v, x, y) => v.map((b, i) => `${i ? "L" : "M"}${x(i)} ${y(b)}`).join(" ");
const beatCss = (n, x, y) => `@keyframes ${n}{0%{transform:scale(1)}16%{transform:scale(1.5)}60%{transform:scale(1)}}\n.${n}{animation:${n} .833s ease-out infinite;transform-origin:${x}px ${y}px}`;
{
  const x = (i) => f(74 + i * 21.5), y = (b) => f(326 - (b - 65) * 7);
  const grid = [70, 80].map((b) => `<line x1="74" y1="${y(b)}" x2="346" y2="${y(b)}" stroke="${LINE}" stroke-width="2"></line><text x="62" y="${y(b) + 8}" text-anchor="end" font-size="22" fill="${MIST}">${b}</text>`).join("");
  const axis = `<text x="74" y="342" font-size="22" fill="${MIST}">60 秒前</text><text x="346" y="342" text-anchor="end" font-size="22" fill="${MIST}">現在</text>`;
  put("W21-heart-42", "即時心跳", 42, svg(374, 446, grid + `<path d="${path(PARTNER, x, y)}" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><circle class="wbeat" cx="${x(12)}" cy="${y(72)}" r="10" fill="${RED}" stroke="${BG}" stroke-width="4"></circle>` + axis, "最近 60 秒心率，目前 72")
    + `<div style="position: absolute; left: 40px; right: 34px; top: 74px; display: flex; align-items: flex-end; gap: 14px">${s("72", 124, { lh: 1, ls: -5 })}<span style="display: flex; flex-direction: column; padding-bottom: 14px">${s("BPM", 27)}${s("2 秒前", 24, { fw: 400, c: MIST })}</span></div>`
    + btn("按住感受", { x: 58, y: 358, w: 258 }) + head(42, "小滿"), { css: beatCss("wbeat", 332, 277) });
  const cut = PARTNER.slice(0, 9);
  put("W23-lost-42", "心跳中斷", 42, svg(374, 446, grid + `<path d="${path(cut, x, y)}" fill="none" stroke="${MIST}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="${x(8)}" cy="${y(71)}" r="8" fill="${BG}" stroke="${MIST}" stroke-width="4"></circle>`
    + `<rect x="${x(8) + 16}" y="${y(80)}" width="${f(346 - x(8) - 16)}" height="${f(y(70) - y(80))}" rx="10" fill="${DEEP}"></rect>` + axis, "心率資料中斷，最後一筆 71")
    + `<div style="position: absolute; left: 40px; right: 34px; top: 74px; display: flex; align-items: flex-end; gap: 14px">${s("71", 124, { lh: 1, ls: -5, c: MIST })}<span style="display: flex; flex-direction: column; padding-bottom: 14px">${s("BPM", 27, { c: MIST })}${s("18 秒前", 24)}</span></div>`
    + `<div style="position: absolute; left: 58px; top: 358px; width: 258px; height: 66px; display: flex; align-items: center; justify-content: center; border-radius: 33px; background: ${CARD}">${s("重新連線中", 28)}</div>` + head(42, "小滿"));
}
{ // Both hearts on one axis.
  const x = (i) => f(76 + i * 24.6), y = (b) => f(334 - (b - 60) * 5.4);
  put("W22-both-46", "兩個人的心跳", 46, svg(416, 496, [60, 70, 80].map((b) => `<line x1="76" y1="${y(b)}" x2="384" y2="${y(b)}" stroke="${LINE}" stroke-width="2"></line><text x="64" y="${y(b) + 8}" text-anchor="end" font-size="22" fill="${MIST}">${b}</text>`).join("")
    + [[ME, CREAM, "wme"], [PARTNER, RED, "wyou"]].map(([v, c, n]) => `<path d="${path(v, x, y)}" fill="none" stroke="${c}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><circle class="${n}" cx="${x(12)}" cy="${y(v[12])}" r="10" fill="${c}" stroke="${BG}" stroke-width="4"></circle>`).join("")
    + `<circle cx="54" cy="104" r="8" fill="${RED}"></circle><circle cx="230" cy="104" r="8" fill="${CREAM}"></circle><text x="76" y="368" font-size="22" fill="${MIST}">60 秒前</text><text x="384" y="368" text-anchor="end" font-size="22" fill="${MIST}">現在</text>`, "小滿 72，我 64")
    + at("小滿", { x: 72, y: 87, fs: 27 }) + at("我", { x: 248, y: 87, fs: 27 }) + at("72", { x: 44, y: 116, fs: 92, lh: 1.05, ex: "letter-spacing: -3px" }) + at("64", { x: 220, y: 116, fs: 92, lh: 1.05, ex: "letter-spacing: -3px" })
    + btn("按住感受", { x: 48, y: 392, w: 212, h: 70 }) + btn("停止", { x: 270, y: 392, w: 98, h: 70, kind: "card", fs: 27 }) + head(46, "心跳"), { css: `${beatCss("wyou", x(12), y(72))}\n${beatCss("wme", x(12), y(64)).replace(".833s", ".938s")}` });
}
{ // Holding hands: the two hands of the dial lie side by side.
  const { cx, cy, R, k } = G[46];
  put("W24-hands-46", "牽手", 46, svg(416, 496, ticks(cx, cy, R, 60, 5, { k })
    + ring(cx, cy, R - 34, 4, 252, RED, 8) + ring(cx, cy, R - 48, 4, 252, CREAM, 8)
    + `<g class="hold">${ray(cx, cy, 70, R - 12, 252 - 2.6, RED, 11)}${ray(cx, cy, 70, R - 12, 252 + 2.6, CREAM, 11)}</g>`)
    + col(214, [s("牽著", 50, { lh: 1.15 }), s("0:42", 32, { c: MIST })]) + at("放開就結束", { x: 0, r: 0, b: 18, fs: 25, fw: 400, al: "center", c: MIST }) + head(46, "牽手"),
    { css: "@keyframes hold{0%,100%{opacity:1}50%{opacity:.7}}\n.hold{animation:hold 1.6s ease-in-out infinite}" });
}

// ---------------------------------------------------------------- how are you
{
  const rows = [["心率", "72", "3 分", 0.42], ["步數", "6,120", "12 分", 0.55], ["變異", "48", "2 時", 0.7], ["睡眠", "7:12", "今早", 0.8], ["靜止", "58", "今早", 0.3], ["血氧", "97%", "昨晚", 0.6], ["呼吸", "14.5", "昨晚", 0.5]];
  put("W31-numbers-46", "今日數字", 46, `<div style="position: absolute; left: 36px; right: 34px; top: 78px; display: flex; flex-direction: column; color: ${CREAM}">
${rows.map(([l, v, a, p]) => `<div style="display: grid; grid-template-columns: 60px 84px minmax(0, 1fr) 66px; align-items: center; column-gap: 12px; height: 54px; box-sizing: border-box; border-top: 2px solid ${LINE}"><span style="font-size: 26px; font-weight: 700; line-height: 1">${l}</span><svg aria-hidden="true" width="84" height="20" viewBox="0 0 84 20"><line x1="4" y1="10" x2="80" y2="10" stroke="${MIST}" stroke-width="4" stroke-linecap="round"></line><circle cx="${f(6 + p * 72)}" cy="10" r="8" fill="${RED}" stroke="${BG}" stroke-width="4"></circle></svg><span style="font-size: 33px; font-weight: 700; line-height: 1; text-align: right; font-variant-numeric: tabular-nums">${v}</span><span style="font-size: 23px; line-height: 1; text-align: right; color: ${MIST}">${a}</span></div>`).join("\n")}
</div>` + head(46, "小滿今天"));
}
{ // Sleep on a plain 12-hour face, one band per stage.
  const { cx, R } = G[42], cy = 226, a = (h) => (h / 12) * 360, B = { w: [R - 20, CREAM], r: [R - 36, "#9AD3EE"], c: [R - 52, REST], d: [R - 68, "#2A86B5"] };
  const st = [["c", 0.17, 0.75], ["d", 0.75, 1.45], ["c", 1.45, 2.05], ["r", 2.05, 2.4], ["c", 2.4, 3.1], ["d", 3.1, 3.5], ["c", 3.5, 4.05], ["r", 4.05, 4.6], ["w", 4.6, 4.76], ["c", 4.76, 5.7], ["r", 5.7, 6.3], ["c", 6.3, 7.1], ["r", 7.1, 7.53]];
  put("W32-sleep-42", "睡眠", 42, svg(374, 446, ticks(cx, cy, R, 60, 5, { gaps: [0, 90, 180, 270] }) + nums(cx, cy, R - 9, [["12", 0], ["3", 90], ["6", 180], ["9", 270]], 21)
    + st.map(([t, x1, x2]) => ring(cx, cy, B[t][0], a(x1) + 1, a(x2) - 1, B[t][1], 13, "butt")).join(""), "睡眠階段，00:10 到 07:32")
    + col(186, [s("7:12", 46, { lh: 1.05, ls: -1 }), s("小時", 23, { fw: 400, c: MIST })])
    + `<svg aria-hidden="true" width="374" height="40" viewBox="0 0 374 40" style="position: absolute; left: 0; top: 388px"><circle cx="54" cy="20" r="8" fill="#2A86B5"></circle><circle cx="202" cy="20" r="8" fill="#9AD3EE"></circle></svg>`
    + at("深 1:04", { x: 70, y: 393, fs: 25 }) + at("動眼 1:50", { x: 218, y: 393, fs: 25 }) + head(42, "睡眠"));
}
{
  const cx = 208, cy = 240, r = 168, k = 1.4, a = 48, tip = pt(cx, cy, r - 28, a), l = pt(cx, cy, r - 72, a - 11), q = pt(cx, cy, r - 72, a + 11), m = pt(cx, cy, r - 62, a);
  put("W33-compass-46", "位置", 46, svg(416, 496, ticks(cx, cy, r, 72, 6, { k, gaps: [0, 90, 180, 270], gap: 6 }) + nums(cx, cy, r - 14, [["北", 0], ["東", 90], ["南", 180], ["西", 270]], 29)
    + `<path d="M${tip} L${q} L${m} L${l} Z" fill="${RED}" stroke="${RED}" stroke-width="6" stroke-linejoin="round"></path>`, "小滿在東北方 48 度")
    + col(202, [s("2,104", 66, { lh: 1, ls: -2 }), s("公里", 27), s("1 分鐘前", 24, { fw: 400, c: MIST })])
    + at("東北 48°", { x: 46, y: 29, fs: 28, lh: 1.3 }) + at("23:09", { x: 44, b: 22, fs: 27 }) + at("8° 晴", { r: 44, b: 22, fs: 27 }) + clock(46));
}
{ // The month as a 28-day ring; the hollow band is only an estimate.
  const { cx, cy, R, k } = G[46], a = (d) => ((d - 1) / 28) * 360;
  put("W34-cycle-46", "經期", 46, svg(416, 496, ticks(cx, cy, R, 28, 7, { k: 1.3, gaps: [], minor: MIST })
    + ring(cx, cy, R - 42, a(1), a(5.6), RED, 18) + `<path d="${ring(cx, cy, R - 68, a(26) , a(32), RED, 3).match(/d="([^"]+)"/)[1]}" fill="none" stroke="${RED}" stroke-width="5" stroke-linecap="round" stroke-dasharray="2 12"></path>`
    + hand(cx, cy, R - 60, R + 4, a(26), RED, 6), "28 天週期的第 26 天")
    + col(196, [s("還有", 26), s("3 天", 62, { lh: 1.1 }), s("推算 12/29", 27), s("±3 天", 24, { fw: 400, c: MIST })]) + at("第 26 天", { x: 0, r: 0, b: 16, fs: 25, al: "center" }) + head(46, "經期"));
}
put("W35-alert-42", "異常提醒", 42, at("小滿", { x: 42, y: 25, fs: 28, lh: 1.28, c: INK }) + at("心率偏高", { x: 40, y: 74, fs: 46, c: INK })
  + `<div style="position: absolute; left: 40px; top: 128px; display: flex; align-items: flex-end; gap: 12px">${s("132", 108, { lh: 1, ls: -4, c: INK })}<span style="display: flex; flex-direction: column; padding-bottom: 12px">${s("BPM", 26, { c: INK })}${s("21:57", 26, { c: INK })}</span></div>`
  + at("沒在活動時超過 120", { x: 41, y: 246, fs: 27, lh: 1.3, c: INK }) + at("已經 10 分鐘", { x: 41, y: 282, fs: 27, lh: 1.3, c: INK }) + btn("打電話", { x: 40, y: 336, w: 294, h: 78, fs: 32, kind: "ink" }) + clock(42), { bg: RED });
{
  const { cx, cy, R, k } = G[42];
  put("W36-dimmed-42", "手腕放下時", 42, svg(374, 446, ticks(cx, cy, R, 24, 6, { gaps: [0, 90, 180, 270], major: "#6E6A5F", minor: "#3E565E" }) + nums(cx, cy, R - 9, [["0", 0], ["6", 90], ["12", 180], ["18", 270]], 21, "#6E6A5F")
    + hand(cx, cy, R - 58, R + 4, H(23.15), "#A33424", 6, { halo: "#000000" }))
    + col(200, [s("小滿", 40, { c: "#8D8778" }), s("23:09", 27, { c: "#6E6A5F" })]) + clock(42, "22:09", "#8A8A8A"), { bg: "#000000" });
}

// ---------------------------------------------------------------- send something
const glyph = {
  mood: `<circle r="24" fill="none" stroke="${CREAM}" stroke-width="5"></circle><path d="M-10 8 C-5 14 5 14 10 8" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round"></path><circle cx="-8" cy="-6" r="3.5" fill="${CREAM}"></circle><circle cx="8" cy="-6" r="3.5" fill="${CREAM}"></circle>`,
  voice: `<rect x="-10" y="-26" width="20" height="34" rx="10" fill="none" stroke="${CREAM}" stroke-width="5"></rect><path d="M-20 0 C-20 24 20 24 20 0 M0 18 V28" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round"></path>`,
  draw: `<path d="M-22 20 C-14 -26 0 30 6 -4 C10 -24 20 -10 24 -22" fill="none" stroke="${CREAM}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"></path>`,
  tap: `<circle cx="-20" cy="0" r="7" fill="${CREAM}"></circle><circle cx="-2" cy="0" r="7" fill="${CREAM}"></circle><circle cx="23" cy="0" r="7" fill="${CREAM}"></circle>`,
};
{
  const c = [[103, 158, "mood", "心情"], [271, 158, "voice", "語音"], [103, 326, "draw", "塗鴉"], [271, 326, "tap", "節奏"]];
  put("W41-send-42", "傳送", 42, svg(374, 446, c.map(([x, y, g]) => `<circle cx="${x}" cy="${y}" r="78" fill="${DEEP}"></circle>${ticks(x, y, 75, 12, 3, { k: 0.7 })}<g transform="translate(${x} ${y - 14})">${glyph[g]}</g>`).join(""))
    + c.map(([x, y, , l]) => `<button type="button" style="position: absolute; left: ${x - 78}px; top: ${y - 78}px; width: 156px; height: 156px; border: 0; border-radius: 78px; padding: 88px 0 0; background: transparent; color: ${CREAM}; font-family: inherit; font-size: 27px; font-weight: 700; line-height: 1.2">${l}</button>`).join("") + head(42, "傳送"));
}
{ // Turn the crown: my cream hand points at a word.
  const { cx, cy, R } = G[46], w = ["平靜", "開心", "想你", "興奮", "放鬆", "專心", "累了", "緊張", "難過", "煩躁", "生氣", "不適"];
  put("W42-mood-46", "心情", 46, svg(416, 496, w.map((t, i) => nums(cx, cy, R - 14, [[t, i * 30]], i === 1 ? 28 : 24, i === 1 ? CREAM : MIST)).join("") + hand(cx, cy, 82, R - 42, 30, CREAM, 7))
    + col(208, [s("開心", 48, { lh: 1.15 }), s("心率比平常快一點", 22, { fw: 400, c: MIST })], { x: 110, r: 110 }).replace("font-size: 22px;", "font-size: 22px; text-align: center;") + btn("送出", { x: 148, y: 326, w: 120, h: 60, fs: 28 }) + head(46, "心情"));
}
{ // Thirty seconds around the ring, the level as rays.
  const cx = 187, cy = 210, R = 138, n = 60;
  put("W43-voice-42", "語音", 42, svg(374, 446, Array.from({ length: n }, (_, i) => (i < 25 ? ray(cx, cy, R - 12 - 34 * wave(i), R - 4, i * 6, CREAM, 7) : dot(cx, cy, R - 8, i * 6, 3, MIST))).join("") + hand(cx, cy, 72, R + 4, 150, CREAM, 6))
    + col(170, [s("0:12", 48, { lh: 1.1, ls: -1 }), s("最長 30 秒", 22, { fw: 400, c: MIST })]) + btn("取消", { x: 50, y: 364, w: 124, h: 62, kind: "card", fs: 27 }) + btn("送出", { x: 184, y: 364, w: 140, h: 62, fs: 28 }) + head(42, "語音"));
}
{
  const line = (d, c, w = 9) => `<path d="${d}" fill="none" stroke="${c}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"></path>`;
  put("W44-doodle-46", "塗鴉", 46, svg(416, 496, line("M126 214 C112 170 112 136 122 112 C140 118 156 132 166 148 C190 140 222 140 246 148 C258 130 274 118 292 112 C302 138 302 172 288 214 C304 270 268 314 206 314 C146 314 110 270 126 214 Z", CREAM)
    + line("M172 214 C172 208 178 204 184 206 M232 206 C238 204 244 208 244 214", CREAM) + line("M200 246 L214 246 L207 256 Z", RED) + line("M207 258 C204 272 190 274 184 266 M207 258 C210 272 224 274 230 266", CREAM)
    + line("M108 240 L70 232 M108 258 L72 266 M304 240 L344 232 M304 258 L342 266", CREAM, 7) + line("M318 170 C304 150 322 134 332 150 C342 134 360 150 346 170 L332 186 Z", RED)
    + `<rect x="40" y="398" width="222" height="68" rx="34" fill="${CARD}"></rect>` + [[78, CREAM], [130, RED], [182, REST]].map(([x, c], i) => `<circle cx="${x}" cy="432" r="${i ? 15 : 17}" fill="${c}"></circle>${i ? "" : `<circle cx="${x}" cy="432" r="24" fill="none" stroke="${CREAM}" stroke-width="3"></circle>`}`).join("")
    + `<path d="M242 426 H222 M230 418 L222 426 L230 434 M242 426 C252 426 252 442 240 442 H232" fill="none" stroke="${CREAM}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"></path>`)
    + btn("送出", { x: 272, y: 398, w: 104, h: 68, fs: 27 }) + head(46, "塗鴉"));
}

// ---------------------------------------------------------------- together
{
  const rows = [["一起運動", `<path d="M-14 14 L-2 -2 L-12 -10 L2 -16 L12 -4 M-2 -2 L6 14" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="9" cy="-19" r="5" fill="${CREAM}"></circle>`],
    ["同步呼吸", `<circle r="8" fill="${CREAM}"></circle><circle r="19" fill="none" stroke="${CREAM}" stroke-width="4"></circle>`], ["約會紀錄", `<path d="M0 18 C-24 0 -18 -18 -6 -16 C-2 -15 0 -11 0 -8 C0 -11 2 -15 6 -16 C18 -18 24 0 0 18 Z" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linejoin="round"></path>`]];
  put("W51-together-42", "一起", 42, svg(374, 446, "") + `<div style="position: absolute; left: 40px; top: 70px; display: flex; align-items: baseline; gap: 10px">${s("951", 76, { lh: 1.1, ls: -3 })}${s("天", 30)}</div>` + at("三週年", { x: 236, y: 92, fs: 25 }) + at("145 天後", { x: 236, y: 122, fs: 24, fw: 400, c: MIST })
    + `<div style="position: absolute; left: 26px; right: 26px; top: 168px; display: flex; flex-direction: column; gap: 9px">${rows.map(([l, g]) => `<button type="button" style="height: 78px; border: 0; padding: 0 22px; display: flex; align-items: center; gap: 18px; border-radius: 30px; background: ${CARD}; color: ${CREAM}; font-family: inherit; font-size: 30px; font-weight: 700"><svg aria-hidden="true" width="48" height="48" viewBox="-24 -24 48 48">${g}</svg>${l}</button>`).join("")}</div>` + head(42, "一起"));
}
{
  const x = (km) => f(52 + (km / 3) * 312);
  const lane = (y, name, bpm, km, pace, c) => `<div style="position: absolute; left: 44px; right: 40px; top: ${y}px; display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: end"><span style="display: flex; flex-direction: column"><span style="display: flex; align-items: center; gap: 10px"><span style="width: 16px; height: 16px; border-radius: 8px; background: ${c}"></span>${s(name, 26)}</span><span style="display: flex; align-items: baseline; gap: 6px">${s(bpm, 66, { lh: 1.05, ls: -2 })}${s("BPM", 22, { c: MIST })}</span></span><span style="display: flex; flex-direction: column; align-items: flex-end; padding-bottom: 6px">${s(`${km} 公里`, 28)}${s(pace, 24, { fw: 400, c: MIST })}</span></div>`;
  put("W52-workout-46", "一起運動", 46, svg(416, 496, `<line x1="52" y1="368" x2="364" y2="368" stroke="${LINE}" stroke-width="6" stroke-linecap="round"></line>` + [0, 1, 2, 3].map((i) => `<line x1="${x(i)}" y1="358" x2="${x(i)}" y2="378" stroke="${MIST}" stroke-width="3"></line>`).join("")
    + `<circle cx="${x(2.21)}" cy="368" r="13" fill="${CREAM}" stroke="${BG}" stroke-width="4"></circle><circle cx="${x(2.41)}" cy="368" r="13" fill="${RED}" stroke="${BG}" stroke-width="4"></circle>`)
    + lane(78, "小滿", "138", "2.41", "7:38 / 公里", RED) + lane(212, "我", "126", "2.21", "8:19 / 公里", CREAM) + btn("打氣", { x: 73, y: 398, w: 270, h: 68 }) + at("18:24", { x: 46, y: 28, fs: 32 }) + clock(46));
}
{ // Four seconds in, two held, six out: both hands move together.
  const { cx, R } = G[42], cy = 228;
  put("W53-breathe-42", "同步呼吸", 42, svg(374, 446, ring(cx, cy, R - 8, 4, 116, REST, 12) + ring(cx, cy, R - 8, 124, 176, MIST, 12) + ring(cx, cy, R - 8, 184, 356, LINE, 12)
    + `<circle class="lung" cx="${cx}" cy="${cy}" r="104" fill="${CARD}"></circle><g class="sweep" style="transform: rotate(62deg)">${ray(cx, cy, 112, R + 4, -2.2, RED, 8)}${ray(cx, cy, 112, R + 4, 2.2, CREAM, 8)}</g>`)
    + `<div style="position: absolute; left: 0; right: 0; top: 196px; height: 64px; text-align: center; font-size: 48px; font-weight: 700; line-height: 64px; color: ${CREAM}"><span class="in" style="position: absolute; left: 0; right: 0">吸氣</span><span class="keep" style="position: absolute; left: 0; right: 0; opacity: 0">停一下</span><span class="out" style="position: absolute; left: 0; right: 0; opacity: 0">吐氣</span></div>`
    + `<svg aria-hidden="true" width="374" height="40" viewBox="0 0 374 40" style="position: absolute; left: 0; top: 398px"><circle cx="52" cy="20" r="8" fill="${RED}"></circle><circle cx="276" cy="20" r="8" fill="${CREAM}"></circle></svg>` + at("66", { x: 68, y: 402, fs: 28 }) + at("62", { x: 292, y: 402, fs: 28 }) + head(42, "呼吸"),
    { css: `@keyframes sweep{from{transform:rotate(0deg)}to{transform:rotate(360deg)}}\n@keyframes lung{0%{transform:scale(.62)}33%,50%{transform:scale(1.12)}100%{transform:scale(.62)}}\n@keyframes wIn{0%,33%{opacity:1}34%,100%{opacity:0}}\n@keyframes wKeep{0%,33%{opacity:0}34%,50%{opacity:1}51%,100%{opacity:0}}\n@keyframes wOut{0%,50%{opacity:0}51%,100%{opacity:1}}\n.sweep,.lung{transform-origin:${cx}px ${cy}px}.sweep{animation:sweep 12s linear infinite}.lung{animation:lung 12s ease-in-out infinite}.in{animation:wIn 12s linear infinite}.keep{animation:wKeep 12s linear infinite}.out{animation:wOut 12s linear infinite}` });
}
{ // The evening from six to midnight; rays are heart rate, the red one is the peak.
  const { cx, cy, R, k } = G[46], a = (h) => (h - 18) * 60, from = 19.55, now = 22.15, bars = [];
  for (let h = from; h <= now; h += 1 / 12) { const hot = Math.abs(h - 21.23) < 0.05; bars.push(ray(cx, cy, R - 62, R - 62 + (hot ? 40 : 10 + 20 * wave(h * 9)), a(h), hot ? RED : CREAM, 7)); }
  put("W54-date-46", "約會紀錄", 46, svg(416, 496, ticks(cx, cy, R, 72, 12, { k: 1.2, gaps: [0, 60, 120, 180, 240, 300], gap: 6 }) + nums(cx, cy, R - 10, [18, 19, 20, 21, 22, 23].map((h) => [h, a(h)]), 23) + bars.join(""))
    + col(196, [s("2:36", 58, { lh: 1.05, ls: -2 }), s("心動 21:14", 25), s("118 BPM", 23, { fw: 400, c: MIST })]) + at("3,208 步", { x: 46, b: 20, fs: 26 }) + at("2 個地點", { r: 44, b: 20, fs: 26 }) + head(46, "約會中"));
}
export { font };
