// States that were still missing: joining, nothing shared yet, received items, more numbers, ending the pairing.
import { readFileSync } from "node:fs";
import { save, watch, W, H as BH, f } from "./lib.mjs";
import { BG, CARD, DEEP, CREAM, MIST, RED, LINE, fonts, look, G, svg, at, s, col, H, hand, mine, ray, pt } from "./dial.mjs";
import { MINI as D, tabs, phone, h1, pic } from "./full-phone.mjs";
import { state } from "./states.mjs";
import { face24, B, cx, cy, R, k } from "./screens.mjs";

const btn = (kind) => `display: flex; align-items: center; justify-content: center; box-sizing: border-box; height: 54px; border: 0; padding: 0; border-radius: 27px; background: ${{ solid: CREAM, card: CARD, danger: RED }[kind]}; color: ${{ solid: BG, card: CREAM, danger: "#041A22" }[kind]}; font-family: inherit; font-size: 18px; font-weight: 700; text-decoration: none; cursor: pointer`;
const go = (to, label, kind = "solid") => `<a href="${to}.dc.html" style="${btn(kind)}">${label}</a>`;
const foot = (...items) => `<div style="position: absolute; left: 22px; right: 22px; bottom: 44px; display: flex; flex-direction: column; gap: 10px">${items.join("")}</div>`;
const head = (t, sub) => `<h1 style="margin: 0; position: absolute; left: 22px; right: 22px; top: 54px; font-size: 34px; font-weight: 700; line-height: 1.25">${t}</h1><p style="margin: 0; position: absolute; left: 22px; right: 22px; top: 106px; font-size: 17px; line-height: 1.5; color: ${MIST}">${sub}</p>`;

{ // Joining: scan or paste.
  const q = 331, e = 54, c = (x, y, dx, dy) => `<path d="M${x + dx * e} ${y} H${x + dx * 26} Q${x} ${y} ${x} ${y + dy * 26} V${y + dy * e}" fill="none" stroke="${CREAM}" stroke-width="7" stroke-linecap="round"></path>`;
  phone("F0a-scan", "掃描邀請", D, head("掃描邀請", "對準對方手機上的圖案。") + `<a href="F0-invited.dc.html" aria-label="示範：掃到邀請，前往下一步" style="position: absolute; left: 22px; top: 160px; width: ${q}px; height: ${q}px; border-radius: 34px; background: ${DEEP}; text-decoration: none"><svg aria-hidden="true" width="${q}" height="${q}" viewBox="0 0 ${q} ${q}">${c(40, 40, 1, 1)}${c(q - 40, 40, -1, 1)}${c(40, q - 40, 1, -1)}${c(q - 40, q - 40, -1, -1)}<text x="${q / 2}" y="${q / 2 + 6}" text-anchor="middle" font-size="16" fill="${MIST}">相機畫面</text></svg></a><p style="margin: 0; position: absolute; left: 22px; right: 22px; top: 516px; font-size: 17px; line-height: 1.55; color: ${MIST}">對方不在身邊？請對方把邀請文字傳給你，複製後按「貼上邀請」。</p>` + foot(go("F0-invited", "貼上邀請")));
  phone("F0b-name", "你的名字", D, head("對方怎麼叫你", "名字只有對方看得到，之後可以改。") + `<div style="position: absolute; left: 22px; right: 22px; top: 168px"><input type="text" aria-label="對方怎麼叫你" value="{{ me }}" onChange="{{ meSet }}" style="width: 100%; height: 56px; box-sizing: border-box; border: 2px solid ${LINE}; border-radius: 18px; padding: 0 18px; background: ${DEEP}; color: ${CREAM}; font-family: inherit; font-size: 20px; font-weight: 700"></div>` + foot(go("F4-check", "下一步")),
    { holes: { me: ["小滿", ""], meSet: ["", ""] }, logic: `constructor(props) {
super(props);
this.state = { me: '小滿' };
this.meSet = (e) => this.setState({ me: e.target.value });
}
renderVals() {
return { me: this.state.me, meSet: this.meSet };
}` });
}

const plain = (x, y, r, q) => face24(x, y, r, q);
{ // The first day: nothing shared yet. The dial still tells the partner's time and takes a touch.
  const r = 150, x = 187.5, y = 264, q = r / 158;
  phone("P13-empty-mini", "今天，還沒有資料", D, h1("小滿", D, s("23:09", 17)) + pic(0, 0, 375, y + r + 12, plain(x, y, r, q) + hand(x, y, r - 58 * q, r + 4 * q, H(23.15), RED, 6 * q) + mine(x, y, r, H(22.15), q), "小滿今天的 24 小時，還沒有資料")
    + `<div style="position: absolute; left: 0; right: 0; top: ${f(y - 66 * q)}px; display: flex; flex-direction: column; align-items: center">${s("951", 64 * q, { lh: 1, ls: -2 })}${s("天", 15, { fw: 400, c: MIST, lh: 1.5 })}<button type="button" style="margin-top: 5px; width: 104px; height: 44px; border: 0; padding: 0; border-radius: 22px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 18px; font-weight: 700; cursor: pointer">碰一下</button></div>`
    + `<div style="position: absolute; left: 22px; right: 22px; top: 452px; display: flex; flex-direction: column; gap: 10px; border-top: 1px solid ${LINE}; padding-top: 22px">${s("還沒有小滿的資料", 20)}<p style="margin: 0; font-size: 17px; line-height: 1.55; color: ${MIST}">小滿分享後，心率、睡眠、步數和距離會出現在這裡。</p></div><a href="P5-settings-mini.dc.html" style="position: absolute; left: 22px; right: 22px; top: 632px; ${btn("card")}">看看我分享了什麼</a>` + tabs("今天"));
}
{ // Ending it: one sheet over the settings, and what the other person sees.
  const src = readFileSync("out/project/P5-settings-mini.dc.html", "utf8"), body = src.slice(src.indexOf("</helmet>") + 9, src.lastIndexOf("</x-dc>")).trim();
  const inner = body.slice(body.indexOf(">") + 1, body.lastIndexOf("</div>")).replace(/ tabindex="0"/, "").replace(/<a href="[^"]*"/g, `<a tabindex="-1"`).replace(/<button type="button"/g, `<button type="button" tabindex="-1"`);
  phone("P11-unpair-mini", "解除配對", D, `<div aria-hidden="true" style="position: absolute; left: 0; top: 0; width: 375px; height: 812px; pointer-events: none">${inner}</div><div style="position: absolute; left: 0; top: 0; width: 375px; height: 812px; background: #02141BCC"></div><section aria-label="解除配對" style="position: absolute; left: 0; right: 0; bottom: 0; box-sizing: border-box; padding: 34px 22px 44px; border-radius: 34px 34px 0 0; background: ${BG}; display: flex; flex-direction: column; gap: 14px"><h1 style="margin: 0; font-size: 28px; font-weight: 700; line-height: 1.3">和小滿解除配對？</h1><p style="margin: 0 0 12px; font-size: 17px; line-height: 1.55; color: ${MIST}">你們的紀錄、健康數字和位置會立刻從伺服器和兩邊的裝置刪除，不能復原。</p>${go("F1-welcome", "解除並刪除", "danger")}${go("P5-settings-mini", "取消", "card")}</section>`);
  phone("P12-ended-mini", "對方解除了配對", D, pic(0, 40, 375, 400, face24(187.5, 200, 150, 0.95) + ray(187.5, 200, 92, 154, H(22.15), CREAM, 7)) + `<div style="position: absolute; left: 22px; right: 22px; top: 462px"><h1 style="margin: 0; font-size: 34px; font-weight: 700; line-height: 1.25">配對已經解除</h1><p style="margin: 14px 0 0; font-size: 17px; line-height: 1.55; color: ${MIST}">小滿解除了配對，這支手機和手錶上的紀錄也刪掉了。</p></div>` + foot(go("F1-welcome", "重新開始")));
}

// ---- watch
const board = (name, title, size, inner) => save(name, { title, w: W, h: BH, fonts, body: watch(size, { ...look, screen: BG }, `<div style="position: absolute; left: 0; top: 0; width: 416px; height: 496px${size === 42 ? "; transform: scale(0.899); transform-origin: 0 0" : ""}">${inner}</div>`) });
const clock = at("22:09", { r: 48, y: 28, fs: 32, c: "#FFFFFF" }), top = (t) => at(t, { x: 46, y: 29, fs: 30, lh: 1.28 });
state("W01-start-42", "還沒配對", 42, "info", (a) => { a.info = { t: "先完成配對", s: "打開 iPhone 上的 App" }; });
board("W19-empty-42", "對方還沒分享資料", 42, svg(416, 496, face24(cx, cy, R, k) + ray(cx, cy, R - 58 * k, R + 4 * k, H(23.15), RED, 6 * k) + mine(cx, cy, R, H(22.15), k)) + col(cy - 62 * k, [s("951", 78 * k, { lh: 1, ls: -2 }), s("天", 23 * k), s("碰一下小滿", 25.5, { fw: 400, c: MIST, lh: 1.3 })]) + at("小滿 23:09", { x: 44, y: 29, fs: 28, lh: 1.3 }) + clock);
{ // The rest of the numbers, one swipe further down.
  const rows = [["動眼期", 0.62, "1:50", "今早"], ["手腕溫度", 0.55, "+0.2°", "昨晚"], ["移動", 0.64, "320", "/500"], ["運動", 0.67, "20", "/30"], ["站立", 0.67, "8", "/12"], ["噪音", 0.4, "61 dB", "9 分"], ["日照", 0.3, "34 分", "1 時"]];
  board("W38-more-46", "今日數字，往下滑", 46, `<div style="position: absolute; left: 34px; right: 34px; top: 78px; display: flex; flex-direction: column">${rows.map(([l, v, val, age]) => `<div style="display: grid; grid-template-columns: 108px 64px minmax(0, 1fr) 56px; align-items: center; column-gap: 8px; height: 54px; box-sizing: border-box; border-top: 2px solid ${LINE}">${s(l, 26, { lh: 1 })}<svg aria-hidden="true" width="64" height="20" viewBox="0 0 64 20"><line x1="4" y1="10" x2="60" y2="10" stroke="${MIST}" stroke-width="4" stroke-linecap="round"></line><circle cx="${f(6 + v * 52)}" cy="10" r="8" fill="${RED}" stroke="${BG}" stroke-width="4"></circle></svg>${s(val, 31, { lh: 1, ex: "text-align: right" })}${s(age, 23, { fw: 400, c: MIST, lh: 1, ex: "text-align: right" })}</div>`).join("")}</div>` + top("小滿今天") + clock);
}
state("W46-got-voice-42", "收到語音", 42, "notif", (a) => { a.n = { kind: "voice", title: "語音 0:08", sub: "小滿・剛剛", a: "播放", b: "回碰" }; a.prog = 0.42; });
state("W48-got-mood-42", "收到心情", 42, "notif", (a) => { a.n = { kind: "mood", title: "想你", sub: "小滿的心情・剛剛", at: 2, a: "回碰", b: "知道了" }; });
{ // The partner's drawing as sampled points, the way it is sent.
  const cat = "M34 62 C28 42 28 26 32 16 C40 18 47 24 51 31 C61 28 75 28 85 31 C90 24 97 18 105 16 C109 27 109 42 103 62 C110 88 94 108 68 108 C42 108 27 88 34 62 M55 62 C55 59 58 57 61 58 M82 58 C85 57 88 59 88 62", nose = "M66 76 L74 76 L70 81 L66 76";
  const sample = (d) => { const out = []; let p = null, line = null; for (const [, cmd, args] of d.matchAll(/([MCL])([^MCL]*)/g)) { const n = args.trim().split(/[\s,]+/).map(Number); if (cmd === "M") { p = n; line = [p]; out.push(line); } else if (cmd === "L") { p = n; line.push(p); } else { const [a, b, c, e, x, y] = n, [px, py] = p; for (let i = 1; i <= 12; i++) { const t = i / 12, u = 1 - t; line.push([u ** 3 * px + 3 * u * u * t * a + 3 * u * t * t * c + t ** 3 * x, u ** 3 * py + 3 * u * u * t * b + 3 * u * t * t * e + t ** 3 * y]); } p = [x, y]; } } return out; };
  const to = (c) => (l) => ({ c, p: l.map(([x, y], i) => [f(30 + x * 2.6), f(62 + y * 2.6), i * 30]) });
  state("W47-got-doodle-46", "收到塗鴉", 46, "drawn", (a) => { a.drawn = [...sample(cat).map(to(0)), ...sample(nose).map(to(1))]; a.at = 1e9; a.n = { kind: "doodle", a: "回碰", b: "重播" }; });
}
