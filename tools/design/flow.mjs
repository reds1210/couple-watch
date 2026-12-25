// First-time set-up and the phone screens that were still missing. All at 13 mini size (375 x 812), linked so they can be played.
import { f } from "./lib.mjs";
import { BG, CARD, DEEP, CREAM, MIST, RED, REST, LINE, s, ring, ray, hand, H, day, mine, mini, wave, pt } from "./dial.mjs";
import { MINI as D, tabs, phone, h1, pic, spark } from "./full-phone.mjs";

const tick = (x, y, r, n, len, w, c) => { const q = f(r - len / 2), step = (2 * Math.PI * q) / n; return `<circle cx="${x}" cy="${y}" r="${q}" fill="none" stroke="${c}" stroke-width="${len}" stroke-dasharray="${w} ${(step - w).toFixed(3)}" stroke-dashoffset="${w / 2}" transform="rotate(-90 ${x} ${y})"></circle>`; };
const look = (kind) => `display: flex; align-items: center; justify-content: center; box-sizing: border-box; height: 54px; border: 0; padding: 0; border-radius: 27px; background: ${kind === "solid" ? CREAM : kind === "card" ? CARD : "transparent"}; color: ${kind === "solid" ? BG : CREAM}; font-family: inherit; font-size: 18px; font-weight: 700; text-decoration: none; cursor: pointer`;
const go = (to, label, kind = "solid") => `<a href="${to}.dc.html" style="${look(kind)}">${label}</a>`;
const foot = (...items) => `<div style="position: absolute; left: 22px; right: 22px; bottom: 44px; display: flex; flex-direction: column; gap: 10px">${items.join("")}</div>`;
// Progress is a small dial that fills up.
const step = (n) => `<svg role="img" aria-label="第 ${n} 步，共 7 步" width="44" height="44" viewBox="0 0 44 44" style="position: absolute; right: 22px; top: 52px"><circle cx="22" cy="22" r="17" fill="none" stroke="${LINE}" stroke-width="6"></circle>${n === 7 ? `<circle cx="22" cy="22" r="17" fill="none" stroke="${CREAM}" stroke-width="6"></circle>` : ring(22, 22, 17, 0, (n / 7) * 360, CREAM, 6, "butt")}</svg>`;
const head = (t, sub, n) => `<div style="position: absolute; left: 22px; right: 74px; top: 54px"><h1 style="margin: 0; font-size: 34px; font-weight: 700; line-height: 1.25">${t}</h1></div>${n ? step(n) : ""}${sub ? `<p style="margin: 0; position: absolute; left: 22px; right: 22px; top: ${t.includes("<br>") ? 148 : 106}px; font-size: 17px; line-height: 1.5; color: ${MIST}">${sub}</p>` : ""}`;

// Two hands on one dial: the picture of the whole idea.
const duo = (x, y, r) => tick(x, y, r, 96, 7, 1.6, MIST) + tick(x, y, r, 24, 13, 3, CREAM) + ring(x, y, r - 34, 62, 300, LINE, 3) + `<circle cx="${pt(x, y, r - 34, 62)[0]}" cy="${pt(x, y, r - 34, 62)[1]}" r="8" fill="${RED}"></circle><circle cx="${pt(x, y, r - 34, 300)[0]}" cy="${pt(x, y, r - 34, 300)[1]}" r="6.5" fill="${BG}" stroke="${CREAM}" stroke-width="3"></circle>` + [[-9.5, RED], [9.5, CREAM]].map(([o, c]) => { const a = (27 * Math.PI) / 180, u = [Math.sin(a), -Math.cos(a)], p = (q) => `${f(x + u[0] * q - u[1] * o)}" y#="${f(y + u[1] * q + u[0] * o)}"`; return `<line x1="${p(-8).replace("y#", "y1")} x2="${p(r - 52).replace("y#", "y2")} stroke="${c}" stroke-width="13" stroke-linecap="round"></line>`; }).join("");

phone("F1-welcome", "歡迎", D, pic(0, 40, 375, 400, duo(187.5, 200, 150)) + `<div style="position: absolute; left: 22px; right: 22px; top: 462px"><h1 style="margin: 0; font-size: 36px; font-weight: 700; line-height: 1.25">碰一下手錶，<br>對方就會感覺到</h1><p style="margin: 14px 0 0; font-size: 17px; line-height: 1.55; color: ${MIST}">紅針是對方，米白針是你。心跳、睡眠、位置，想讓對方看到什麼由你決定。</p></div>` + foot(go("F2-name", "邀請另一半"), go("F0a-scan", "我收到邀請了", "card")));

const field = (id, label, value, type) => `<div style="display: flex; flex-direction: column; gap: 8px"><label for="${id}" style="font-size: 16px; font-weight: 700">${label}</label><input id="${id}" type="${type}" value="{{ ${id} }}" onChange="{{ ${id}Set }}" style="height: 56px; box-sizing: border-box; border: 2px solid ${LINE}; border-radius: 18px; padding: 0 18px; background: ${DEEP}; color: ${CREAM}; font-family: inherit; font-size: 20px; font-weight: 700; color-scheme: dark"></div>`;
phone("F2-name", "名字與日期", D, head("先說說你們", "", 1) + `<div style="position: absolute; left: 22px; right: 22px; top: 134px; display: flex; flex-direction: column; gap: 26px">${field("me", "對方怎麼叫你", "阿樹", "text")}${field("since", "在一起的那天", "2024-05-20", "date")}<p style="margin: 0; font-size: 16px; line-height: 1.5; color: ${MIST}">名字只有對方看得到。日期可以之後再填。</p></div>` + foot(go("F3-pair", "下一步")), { holes: { me: ["阿樹", "阿樹"], since: ["2024-05-20", "2024-05-20"], meSet: ["", ""], sinceSet: ["", ""] }, logic: `constructor(props) {
super(props);
this.state = { me: '阿樹', since: '2024-05-20' };
this.meSet = (e) => this.setState({ me: e.target.value });
this.sinceSet = (e) => this.setState({ since: e.target.value });
}
renderVals() {
return { ...this.state, meSet: this.meSet, sinceSet: this.sinceSet };
}` });

{ // The invitation. The code is a pattern for the mock-up, not a working code.
  const n = 29, c = 8, seed = { v: 7 }, rnd = () => (seed.v = (seed.v * 16807) % 2147483647) / 2147483647;
  const finder = (x, y) => `<rect x="${x * c}" y="${y * c}" width="${7 * c}" height="${7 * c}" rx="10" fill="${BG}"></rect><rect x="${(x + 1) * c}" y="${(y + 1) * c}" width="${5 * c}" height="${5 * c}" rx="6" fill="${CREAM}"></rect><rect x="${(x + 2) * c}" y="${(y + 2) * c}" width="${3 * c}" height="${3 * c}" rx="4" fill="${BG}"></rect>`;
  let m = "";
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { const corner = (x < 8 && y < 8) || (x > n - 9 && y < 8) || (x < 8 && y > n - 9), mid = Math.hypot(x - 14, y - 14) < 5.4; if (!corner && !mid && rnd() < 0.48) m += `<rect x="${x * c}" y="${y * c}" width="${c}" height="${c}" rx="2" fill="${BG}"></rect>`; }
  phone("F3-pair", "配對", D, head("請對方掃描", "打開對方 iPhone 的相機，對準這裡。", 2) + `<a href="F4-check.dc.html" aria-label="示範：對方掃描完成，前往下一步" style="position: absolute; left: 47px; top: 164px; width: 281px; height: 281px; border-radius: 32px; background: ${CREAM}">${pic(24.5, 24.5, 232, 232, m + finder(0, 0) + finder(n - 7, 0) + finder(0, n - 7) + mini(116, 116, 34, BG))}</a><p style="margin: 0; position: absolute; left: 47px; right: 47px; top: 466px; font-size: 16px; line-height: 1.5; text-align: center; color: ${MIST}">15 分鐘內有效，只能用一次</p>` + foot(`<button type="button" style="${look("card")}">不在身邊？傳連結給對方</button>`));
}
phone("F4-check", "核對數字", D, head("兩支手機的<br>數字一樣嗎？", "唸給對方聽，或把手機靠在一起看。", 3) + `<div style="position: absolute; left: 22px; right: 22px; top: 250px; height: 168px; display: flex; align-items: center; justify-content: center; gap: 22px; border-radius: 34px; background: ${DEEP}">${["482", "913"].map((t) => s(t, 60, { lh: 1, ls: 2 })).join("")}</div><p style="margin: 0; position: absolute; left: 22px; right: 22px; top: 440px; font-size: 17px; line-height: 1.55; color: ${MIST}">一樣，代表你們直接連上彼此，中間沒有別人。內容只有你們的裝置打得開。</p>` + foot(go("F5-notify", "一樣"), go("F3-pair", "不一樣，重新配對", "card")));

phone("F0-invited", "收到邀請", D, pic(0, 60, 375, 330, duo(187.5, 170, 130)) + `<div style="position: absolute; left: 22px; right: 22px; top: 422px"><h1 style="margin: 0; font-size: 36px; font-weight: 700; line-height: 1.25">阿樹邀請你</h1><p style="margin: 12px 0 0; font-size: 17px; line-height: 1.55; color: ${MIST}">接受後就能碰對方的手腕。要不要分享心跳、睡眠、位置，之後再由你決定。任何一方都能隨時解除。</p></div>` + foot(go("F0b-name", "接受邀請"), go("F1-welcome", "不是我認識的人", "card")));

{ // Notifications: show what they do instead of explaining.
  const x = 187.5, y = 176, sw = 150, sh = 179;
  phone("F5-notify", "通知", D, head("讓手腕會震動", "允許通知，對方碰你時手錶才會震。", 4) + pic(0, 170, 375, 360, `${[0, 1, 2].map((n) => `<rect x="${x - sw / 2 - 24 - n * 18}" y="${y - sh / 2 - 24 - n * 18}" width="${sw + 48 + n * 36}" height="${sh + 48 + n * 36}" rx="${66 + n * 18}" fill="none" stroke="${RED}" stroke-width="5" opacity="${[0.9, 0.5, 0.22][n]}"></rect>`).join("")}<rect x="${x - sw / 2 - 11}" y="${y - sh / 2 - 11}" width="${sw + 22}" height="${sh + 22}" rx="54" fill="#050505"></rect><rect x="${x - sw / 2}" y="${y - sh / 2}" width="${sw}" height="${sh}" rx="42" fill="${BG}"></rect>${mini(x - 46, y - 58, 13)}<text x="${x - 58}" y="${y - 20}" font-size="21" font-weight="700" fill="${CREAM}">小滿碰了你</text><circle cx="${x - 50}" cy="${y + 4}" r="5.5" fill="${RED}"></circle><circle cx="${x - 32}" cy="${y + 4}" r="5.5" fill="${RED}"></circle><circle cx="${x - 8}" cy="${y + 4}" r="5.5" fill="${RED}"></circle><rect x="${x - 60}" y="${y + 26}" width="120" height="38" rx="19" fill="${CREAM}"></rect><text x="${x}" y="${y + 51}" text-anchor="middle" font-size="17" font-weight="700" fill="${BG}">回碰</text>`, "手錶收到小滿碰你時的樣子") + `<p style="margin: 0; position: absolute; left: 22px; right: 22px; top: 548px; font-size: 17px; line-height: 1.55; color: ${MIST}">晚上 11 點到早上 7 點半是安靜時段，收到的會留到早上再一起給你。時間可以改。</p>` + foot(go("F6-share", "允許通知"), go("F6-share", "之後再說", "none")));
}

{ // Sharing: everything starts switched off.
  const rows = [["心率", "平時與運動時"], ["睡眠", "每天早上一次"], ["活動與步數", "約每小時一次"], ["血氧、呼吸、手腕溫度", "睡覺時量的"], ["環境噪音與日照", "約每小時一次"], ["異常提醒", "心率異常、跌倒"], ["位置", "距離、到家通知、地圖"], ["經期", "日期與推算"]];
  const toggle = (n, name) => `<button type="button" role="switch" onClick="{{ t${n} }}" aria-checked="{{ v${n} }}" aria-label="${name}" style="flex: none; width: 52px; height: 48px; border: 0; padding: 0; background: transparent; cursor: pointer"><svg aria-hidden="true" width="52" height="48" viewBox="0 0 52 48"><rect x="1" y="9" width="50" height="30" rx="15" fill="{{ b${n} }}" style="transition: fill .15s"></rect><circle cx="{{ x${n} }}" cy="24" r="12" fill="{{ k${n} }}"></circle></svg></button>`;
  const off = { all: ["全部打開"], sum: ["現在什麼都不會分享"] };
  rows.forEach((_, n) => Object.assign(off, { [`v${n}`]: ["false"], [`b${n}`]: [LINE], [`x${n}`]: [16], [`k${n}`]: [MIST], [`t${n}`]: [""] })); off.every = [""];
  phone("F6-share", "選擇要分享的項目", D, head("小滿可以<br>看到什麼？", "", 5) + `<div style="position: absolute; left: 22px; right: 22px; top: 148px; display: flex; justify-content: space-between; align-items: center"><span style="font-size: 16px; color: ${MIST}">{{ sum }}</span><button type="button" onClick="{{ every }}" style="height: 44px; border: 0; padding: 0 18px; border-radius: 22px; background: ${CARD}; color: ${CREAM}; font-family: inherit; font-size: 16px; font-weight: 700; cursor: pointer">{{ all }}</button></div>`
    + `<div style="position: absolute; left: 22px; right: 22px; top: 200px; display: flex; flex-direction: column">${rows.map(([l, sub], n) => `<div style="display: flex; align-items: center; justify-content: space-between; height: 56px; box-sizing: border-box; border-top: 1px solid ${LINE}"><span style="display: flex; flex-direction: column">${s(l, 17)}${s(sub, 13, { fw: 400, c: MIST })}</span>${toggle(n, l)}</div>`).join("")}</div>`
    + `<p style="margin: 0; position: absolute; left: 22px; right: 22px; top: 662px; font-size: 15px; line-height: 1.5; color: ${MIST}">隨時能改。關掉後，對方那邊會立刻清掉。</p>` + foot(go("F7-face", "完成")),
    { holes: Object.fromEntries(Object.entries(off).map(([key, v]) => [key, [v[0], v[0]]])), logic: `constructor(props) {
super(props);
this.state = { on: Array(8).fill(false) };
}
renderVals() {
const on = this.state.on, count = on.filter(Boolean).length, out = {
all: count === 8 ? '全部關閉' : '全部打開', sum: count ? '分享 ' + count + ' 項' : '現在什麼都不會分享',
every: () => this.setState({ on: on.map(() => count < 8) })
};
on.forEach((v, n) => {
out['v' + n] = v; out['b' + n] = v ? '${CREAM}' : '${LINE}'; out['x' + n] = v ? 36 : 16; out['k' + n] = v ? '${BG}' : '${MIST}';
out['t' + n] = () => this.setState({ on: on.map((q, k) => (k === n ? !q : q)) });
});
return out;
}` });
}

{ // Putting the widget on the watch face is what keeps the numbers fresh.
  const k = 0.52, x = 187.5 - 208 * k, y = 0, X = (h) => 52 + (h / 24) * 312;
  phone("F7-face", "放上錶面", D, head("放上錶面", "這樣資料才會常更新，抬手就看得到。", 6) + pic(0, 168, 375, 290, `<rect x="${x - 12}" y="4" width="${416 * k + 24}" height="${496 * k + 24}" rx="72" fill="#050505"></rect><g transform="translate(${x} 16) scale(${k})"><rect width="416" height="496" rx="112" fill="#000"></rect><text x="208" y="168" text-anchor="middle" font-size="124" fill="#5B6C73" letter-spacing="-4">22:09</text><rect x="30" y="208" width="356" height="130" rx="34" fill="${BG}" stroke="${CREAM}" stroke-width="7"></rect><text x="52" y="252" font-size="31" font-weight="700" fill="${CREAM}">小滿</text><text x="364" y="252" text-anchor="end" font-size="31" font-weight="700" fill="${CREAM}">72 BPM</text><line x1="52" y1="304" x2="364" y2="304" stroke="${LINE}" stroke-width="12" stroke-linecap="round"></line><line x1="${X(0.4)}" y1="304" x2="${X(7.2)}" y2="304" stroke="${REST}" stroke-width="12" stroke-linecap="round"></line><line x1="${X(23.15)}" y1="288" x2="${X(23.15)}" y2="320" stroke="${RED}" stroke-width="7" stroke-linecap="round"></line>${[96, 208, 320].map((c) => `<circle cx="${c}" cy="408" r="48" fill="#14232A"></circle>`).join("")}</g>`, "手錶錶面，中間是小滿的長方形小工具")
    + `<ol style="margin: 0; padding: 0; list-style: none; position: absolute; left: 22px; right: 22px; top: 482px; display: flex; flex-direction: column">${["按住手錶的錶面，點「編輯」", "滑到「複雜功能」", "選這個 App 的長方形小工具"].map((t, n) => `<li style="display: grid; grid-template-columns: 34px minmax(0, 1fr); align-items: center; height: 46px; border-top: 1px solid ${LINE}">${s(n + 1, 20)}${s(t, 17, { fw: 400 })}</li>`).join("")}</ol>` + foot(go("F8-first", "放好了"), go("F8-first", "之後再說", "none")));
}

{ // The first touch.
  const cx = 187.5, cy = 200, r = 150, vals = { spin: ["0deg", "360deg"], word: ["碰一下", "送到了"], line: ["按下去，小滿的手腕會震動。", "小滿的手腕震動了一下。"], dotO: ["0", "1"], press: ["", ""] };
  phone("F8-first", "第一次碰一下", D, head("碰小滿一下", "{{ line }}", 7) + `<div style="position: absolute; left: 0; top: 156px; width: 375px; height: 400px">${pic(0, 0, 375, 400, tick(cx, cy, r, 96, 7, 1.6, MIST) + tick(cx, cy, r, 24, 13, 3, CREAM) + ray(cx, cy, r - 58, r + 4, 347, RED, 7) + `<g style="transform-origin: ${cx}px ${cy}px; transform: rotate({{ spin }}); transition: transform .9s cubic-bezier(.4,0,.2,1)">${ray(cx, cy, r - 40, r + 4, 332, CREAM, 7)}</g><circle cx="${pt(cx, cy, r - 74, 347)[0]}" cy="${pt(cx, cy, r - 74, 347)[1]}" r="8" fill="${CREAM}" style="opacity: {{ dotO }}; transition: opacity .2s .8s"></circle>`)}<button type="button" onClick="{{ press }}" style="position: absolute; left: 122.5px; top: 146px; width: 130px; height: 130px; border: 0; padding: 0; border-radius: 65px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 25px; font-weight: 700; cursor: pointer">{{ word }}</button></div>`
    + `<dl style="margin: 0; position: absolute; left: 22px; right: 22px; top: 566px; display: flex; flex-direction: column">${[["點", "碰對方；連點就是節奏"], ["按住", "牽手，兩人都按住時一起震動"]].map(([a, b]) => `<div style="display: grid; grid-template-columns: 58px minmax(0, 1fr); align-items: center; height: 48px; border-top: 1px solid ${LINE}"><dt style="font-size: 17px; font-weight: 700">${a}</dt><dd style="margin: 0; font-size: 16px; color: ${MIST}">${b}</dd></div>`).join("")}</dl>` + foot(go("P2-today-mini", "開始使用")),
    { holes: vals, logic: `constructor(props) {
super(props);
this.state = { sent: false };
this.press = () => this.setState({ sent: !this.state.sent });
}
renderVals() {
const on = this.state.sent;
return { press: this.press, ${Object.entries(vals).filter(([key]) => key !== "press").map(([key, [a, b]]) => `${key}: on ? ${JSON.stringify(b)} : ${JSON.stringify(a)}`).join(", ")} };
}` });
}

// ---- the four tabs at 13 mini size, plus map and trend
{
  const R = 150, cx = 187.5, cy = 264, k = R / 158, vals = { spin: ["0deg", "360deg"], word: ["碰一下", "已送出"], sub: ["BPM・3 分鐘前", "小滿收到了"], press: ["", ""] };
  const row = (to, l, graph, v, u, a) => `<a href="${to}.dc.html" style="display: grid; grid-template-columns: 40px 76px minmax(0, 1fr) 70px; align-items: center; column-gap: 12px; height: 54px; box-sizing: border-box; border-top: 1px solid ${LINE}; color: ${CREAM}; text-decoration: none">${s(l, 17)}<svg aria-hidden="true" width="76" height="28" viewBox="0 0 76 28">${graph}</svg><span style="display: flex; align-items: baseline; justify-content: flex-end; gap: 4px; white-space: nowrap">${s(v, 24)}${s(u, 14, { c: MIST })}</span>${s(a, 14, { fw: 400, c: MIST, ex: "text-align: right" })}</a>`;
  const [ax, ay] = pt(38, 14, 12, 48), arrow = `<circle cx="38" cy="14" r="13" fill="none" stroke="${LINE}" stroke-width="2"></circle><line x1="38" y1="14" x2="${ax}" y2="${ay}" stroke="${RED}" stroke-width="4" stroke-linecap="round"></line>`;
  phone("P2-today-mini", "今天", D, h1("小滿", D, s("23:09・晴 8°", 17)) + pic(0, 0, 375, cy + R + 12, day(cx, cy, R, k) + hand(cx, cy, R - 58 * k, R + 4 * k, H(23.15), RED, 6 * k) + mine(cx, cy, R, H(22.15), k, "transform: rotate({{ spin }}); transition: transform .9s cubic-bezier(.4,0,.2,1)"), "小滿今天的 24 小時：睡眠、活動與互動")
    + `<div style="position: absolute; left: 0; right: 0; top: ${f(cy - 66 * k)}px; display: flex; flex-direction: column; align-items: center">${s("72", 64 * k, { lh: 1, ls: -2 })}<span style="font-size: 15px; line-height: 1.5; color: ${MIST}">{{ sub }}</span><button type="button" onClick="{{ press }}" style="margin-top: 5px; width: 104px; height: 44px; border: 0; padding: 0; border-radius: 22px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 18px; font-weight: 700; cursor: pointer">{{ word }}</button></div>`
    + `<div style="position: absolute; left: 22px; right: 22px; top: 440px; display: flex; flex-direction: column">${row("P9-map-mini", "位置", arrow, "2,104", "公里", "1 分鐘前")}${row("P10-trend-mini", "心率", spark([74, 71, 76, 73, 70, 75, 72]), "72", "BPM", "3 分鐘前")}${row("P10-trend-mini", "睡眠", spark([6.4, 7.6, 5.9, 7.1, 8, 6.8, 7.2]), "7:12", "小時", "今早")}${row("P10-trend-mini", "步數", spark([8, 5.2, 9.1, 7, 3.8, 10, 6.1]), "6,120", "步", "12 分鐘前")}${row("P10-trend-mini", "變異", spark([39, 44, 36, 41, 52, 43, 48]), "48", "毫秒", "2 小時前")}</div>` + tabs("今天"),
    { holes: vals, logic: `constructor(props) {
super(props);
this.state = { sent: false };
this.press = () => {
clearTimeout(this.timer);
this.setState({ sent: true });
this.timer = setTimeout(() => this.setState({ sent: false }), 2400);
};
}
componentWillUnmount() { clearTimeout(this.timer); }
renderVals() {
const on = this.state.sent;
return { press: this.press, ${Object.entries(vals).filter(([key]) => key !== "press").map(([key, [a, b]]) => `${key}: on ? ${JSON.stringify(b)} : ${JSON.stringify(a)}`).join(", ")} };
}` });
}
{
  const x = 38, cat = `<path d="M34 62 C28 42 28 26 32 16 C40 18 47 24 51 31 C61 28 75 28 85 31 C90 24 97 18 105 16 C109 27 109 42 103 62 C110 88 94 108 68 108 C42 108 27 88 34 62 Z M55 62 C55 59 58 57 61 58 M82 58 C85 57 88 59 88 62" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><path d="M66 76 L74 76 L70 81 Z" fill="${RED}" stroke="${RED}" stroke-width="4" stroke-linejoin="round"></path>`;
  const item = (y, time, who, text, extra = "") => `<div style="position: absolute; left: 64px; right: 22px; top: ${y}px; display: flex; flex-direction: column; gap: 6px"><span style="display: flex; justify-content: space-between; align-items: baseline">${s(text, 18)}${s(time, 14, { fw: 400, c: MIST })}</span>${extra}</div><span aria-hidden="true" style="position: absolute; left: ${x - 8}px; top: ${y + 4}px; width: 16px; height: 16px; box-sizing: border-box; border-radius: 8px; ${who ? `background: ${BG}; border: 3px solid ${CREAM}` : `background: ${RED}`}"></span>`;
  const taps = `<svg aria-hidden="true" width="230" height="24" viewBox="0 0 230 24"><line x1="8" y1="12" x2="222" y2="12" stroke="${LINE}" stroke-width="3" stroke-linecap="round"></line>${[0, 18, 36, 96, 114].map((v) => `<circle cx="${8 + v}" cy="12" r="7" fill="${RED}"></circle>`).join("")}</svg>`;
  const voice = `<span style="display: flex; align-items: center; gap: 12px"><button type="button" aria-label="播放語音" style="flex: none; width: 48px; height: 48px; border: 0; padding: 0; border-radius: 24px; background: ${CREAM}"><svg aria-hidden="true" width="48" height="48" viewBox="0 0 48 48"><path d="M19 15 L34 24 L19 33 Z" fill="${BG}" stroke="${BG}" stroke-width="3" stroke-linejoin="round"></path></svg></button><svg aria-hidden="true" width="162" height="40" viewBox="0 0 162 40">${Array.from({ length: 23 }, (_, i) => `<line x1="${4 + i * 7}" y1="${f(20 - 16 * wave(i))}" x2="${4 + i * 7}" y2="${f(20 + 16 * wave(i))}" stroke="${i < 9 ? CREAM : MIST}" stroke-width="4" stroke-linecap="round"></line>`).join("")}</svg>${s("0:08", 16)}</span>`;
  const quick = [["心情", `<circle r="17" fill="none" stroke="${CREAM}" stroke-width="3.5"></circle><path d="M-7 5 C-4 10 4 10 7 5" fill="none" stroke="${CREAM}" stroke-width="3.5" stroke-linecap="round"></path><circle cx="-6" cy="-4" r="2.6" fill="${CREAM}"></circle><circle cx="6" cy="-4" r="2.6" fill="${CREAM}"></circle>`], ["語音", `<rect x="-7" y="-19" width="14" height="25" rx="7" fill="none" stroke="${CREAM}" stroke-width="3.5"></rect><path d="M-14 0 C-14 17 14 17 14 0 M0 13 V20" fill="none" stroke="${CREAM}" stroke-width="3.5" stroke-linecap="round"></path>`], ["塗鴉", `<path d="M-16 14 C-10 -18 0 21 4 -3 C7 -17 14 -7 17 -15" fill="none" stroke="${CREAM}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"></path>`], ["心跳", `<path d="M-20 1 H-10 L-5 -13 L4 14 L9 1 H20" fill="none" stroke="${CREAM}" stroke-width="3.8" stroke-linecap="round" stroke-linejoin="round"></path>`]];
  phone("P7-send-mini", "傳送", D, h1("傳送", D) + `<div aria-hidden="true" style="position: absolute; left: ${x - 1}px; top: 120px; width: 2px; height: 492px; background: ${LINE}"></div>` + item(112, "22:01", 0, "小滿碰了你", taps) + item(194, "21:40", 1, "你的心情：專心") + item(252, "20:24", 0, "小滿的語音", voice) + item(360, "17:48", 1, "你的塗鴉", `<svg role="img" aria-label="一隻貓的塗鴉" width="136" height="124" viewBox="0 0 136 124" style="border-radius: 20px; background: ${DEEP}">${cat}</svg>`) + item(546, "08:52", 1, "你碰了小滿")
    + `<div style="position: absolute; left: 14px; right: 14px; top: 620px; height: 104px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); align-items: center">${quick.map(([l, g]) => `<button type="button" style="border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; gap: 4px; background: transparent; color: ${CREAM}; font-family: inherit; font-size: 14px; font-weight: 700; cursor: pointer"><svg aria-hidden="true" width="64" height="64" viewBox="-34 -34 68 68"><circle r="34" fill="${DEEP}"></circle>${tick(0, 0, 32, 12, 4, 1, MIST)}${tick(0, 0, 32, 4, 7, 1.6, CREAM)}${g}</svg>${l}</button>`).join("")}</div>` + tabs("傳送"));
}
{
  const a = (h) => (h - 18) * 60, bars = [];
  for (let h = 19.55; h <= 22.15; h += 1 / 9) { const hot = Math.abs(h - 21.23) < 0.06; bars.push(ray(76, 76, 38, 38 + (hot ? 22 : 5 + 11 * wave(h * 9)), a(h), hot ? RED : CREAM, 4)); }
  const nums = [18, 19, 20, 21, 22, 23].map((h) => { const [x, y] = pt(76, 76, 67, a(h)); return `<text x="${x}" y="${f(y + 4.5)}" text-anchor="middle" font-size="12.5" font-weight="700" fill="${CREAM}">${h}</text>`; }).join("");
  phone("P8-memory-mini", "回憶", D, h1("回憶", D) + `<div style="position: absolute; left: 22px; right: 22px; top: 104px; display: flex; align-items: baseline; gap: 10px">${s("951", 84, { lh: 1.05, ls: -4 })}${s("天", 28)}</div><div style="position: absolute; left: 22px; right: 22px; top: 200px; display: flex; flex-direction: column; gap: 10px">${s("從 2024 年 5 月 20 日開始", 16, { fw: 400, c: MIST })}<svg aria-hidden="true" width="331" height="10" viewBox="0 0 331 10"><line x1="5" y1="5" x2="326" y2="5" stroke="${LINE}" stroke-width="8" stroke-linecap="round"></line><line x1="5" y1="5" x2="198" y2="5" stroke="${CREAM}" stroke-width="8" stroke-linecap="round"></line></svg><span style="display: flex; justify-content: space-between">${s("二週年", 15, { fw: 400, c: MIST })}${s("三週年還有 145 天", 15)}</span></div>`
    + `<div style="position: absolute; left: 22px; top: 302px; width: 331px; height: 190px; border-radius: 26px; background: ${CARD}">${pic(12, 19, 152, 152, `${tick(76, 76, 74, 72, 3.5, 1, MIST) + [18, 19, 20, 21, 22, 23].map((h) => { const [px, py] = pt(76, 76, 70, a(h)); return `<circle cx="${px}" cy="${py}" r="12" fill="${CARD}"></circle>`; }).join("") + nums + bars.join("")}`, "約會的三小時，心率最高在 21:14")}<div style="position: absolute; left: 176px; right: 12px; top: 26px; display: flex; flex-direction: column; gap: 5px">${s("12/24 週四", 15, { fw: 400, c: MIST })}${s("約會", 25)}${s("2 小時 36 分", 16)}${s("3,208 步・2 個地點", 14, { fw: 400, c: MIST })}<span style="display: flex; align-items: center; gap: 7px"><span style="width: 11px; height: 11px; border-radius: 6px; background: ${RED}"></span>${s("心動 21:14", 15)}</span></div></div>`
    + `<div style="position: absolute; left: 22px; right: 22px; top: 512px; display: flex; flex-direction: column">${[["一起走路", "12/20", "4.2 公里"], ["小滿生日", "3/8", "72 天後"], ["三週年", "5/20", "145 天後"]].map(([n, d, v]) => `<div style="display: grid; grid-template-columns: minmax(0, 1fr) 64px 92px; align-items: center; height: 58px; border-top: 1px solid ${LINE}">${s(n, 18)}${s(d, 16, { fw: 400, c: MIST })}${s(v, 17, { ex: "text-align: right" })}</div>`).join("")}</div>` + tabs("回憶"));
}
const backTo = (to, label) => `<a href="${to}.dc.html" aria-label="返回" style="position: absolute; left: 12px; top: 50px; height: 48px; display: flex; align-items: center; gap: 6px; padding: 0 12px 0 6px; color: ${CREAM}; text-decoration: none; font-size: 20px; font-weight: 700"><svg aria-hidden="true" width="20" height="26" viewBox="0 0 20 26"><path d="M14 4 L5 13 L14 22" fill="none" stroke="${MIST}" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"></path></svg>${label}</a>`;
{ // The map itself will be Apple's: only its place is reserved here.
  const pin = (x, y, c, label, hollow, dy = -26) => `<circle cx="${x}" cy="${y}" r="15" fill="${hollow ? "#123F4E" : c}" stroke="${hollow ? c : "#123F4E"}" stroke-width="${hollow ? 6 : 5}"></circle><text x="${x}" y="${y + dy}" text-anchor="middle" font-size="18" font-weight="700" fill="${CREAM}">${label}</text>`;
  phone("P9-map-mini", "位置", D, pic(0, 0, 375, 560, `<rect width="375" height="560" fill="#123F4E"></rect><path d="M92 420 Q150 210 286 196" fill="none" stroke="${CREAM}" stroke-width="3" stroke-dasharray="2 11" stroke-linecap="round"></path>${pin(286, 196, RED, "小滿")}${pin(92, 420, CREAM, "你", true, 42)}<text x="187" y="506" text-anchor="middle" font-size="15" fill="${MIST}">這一塊會是 Apple 地圖</text>`, "小滿在東北方，相隔 2,104 公里") + backTo("P2-today-mini", "位置")
    + `<div style="position: absolute; left: 0; right: 0; bottom: 0; height: 296px; border-radius: 34px 34px 0 0; background: ${BG}"><div style="position: absolute; left: 22px; right: 22px; top: 26px; display: flex; justify-content: space-between; align-items: flex-end"><span style="display: flex; align-items: baseline; gap: 8px">${s("2,104", 50, { lh: 1, ls: -1 })}${s("公里", 19)}</span><span style="display: flex; flex-direction: column; align-items: flex-end">${s("東北 48°", 17)}${s("1 分鐘前", 15, { fw: 400, c: MIST })}</span></div><div style="position: absolute; left: 22px; right: 22px; top: 100px; display: flex; justify-content: space-between; border-top: 1px solid ${LINE}; padding-top: 14px">${s("小滿那邊 23:09", 17)}${s("晴 8°", 17)}</div><div style="position: absolute; left: 22px; right: 22px; top: 164px; display: flex; flex-direction: column; gap: 10px"><button type="button" onClick="{{ press }}" aria-pressed="{{ on }}" style="${look("solid").replace(`background: ${CREAM}; color: ${BG}`, "background: {{ bg }}; color: {{ fg }}")}">{{ word }}</button><p aria-live="polite" style="margin: 0; font-size: 14px; line-height: 1.5; text-align: center; color: ${MIST}">{{ sub }}</p></div></div>`,
    { holes: { word: ["分享我的位置 1 小時", ""], sub: ["打開地圖時才會更新對方的位置", ""], bg: [CREAM, ""], fg: [BG, ""], on: ["false", ""], press: ["", ""] }, logic: `constructor(props) {
super(props);
this.state = { on: false };
this.press = () => this.setState({ on: !this.state.on });
}
renderVals() {
const on = this.state.on;
return { on, press: this.press, bg: on ? '${CARD}' : '${CREAM}', fg: on ? '${CREAM}' : '${BG}', word: on ? '停止分享' : '分享我的位置 1 小時', sub: on ? '小滿看得到你移動，60 分鐘後停止' : '打開地圖時才會更新對方的位置' };
}` });
}
{
  const v = [74, 71, 76, 73, 70, 75, 72], x = (i) => 62 + i * 42, y = (b) => f(196 - (b - 68) * 17), days = ["日", "一", "二", "三", "四", "五", "六"];
  phone("P10-trend-mini", "心率趨勢", D, backTo("P2-today-mini", "心率") + `<div style="position: absolute; left: 22px; right: 22px; top: 112px; display: flex; justify-content: space-between; align-items: flex-end"><span style="display: flex; align-items: baseline; gap: 8px">${s("72", 76, { lh: 1, ls: -3 })}${s("BPM", 20, { c: MIST })}</span>${s("3 分鐘前", 16, { fw: 400, c: MIST })}</div>`
    + pic(0, 214, 375, 250, [70, 75].map((b) => `<line x1="54" y1="${y(b)}" x2="${x(6) + 8}" y2="${y(b)}" stroke="${LINE}" stroke-width="1.5"></line><text x="42" y="${y(b) + 5}" text-anchor="end" font-size="14" fill="${MIST}">${b}</text>`).join("") + `<path d="${v.map((b, i) => `${i ? "L" : "M"}${x(i)} ${y(b)}`).join(" ")}" fill="none" stroke="${CREAM}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"></path>` + v.map((b, i) => (i < 6 ? `<circle cx="${x(i)}" cy="${y(b)}" r="4.5" fill="${CREAM}" stroke="${BG}" stroke-width="2"></circle>` : `<circle cx="${x(i)}" cy="${y(b)}" r="8" fill="${RED}" stroke="${BG}" stroke-width="3"></circle>`) + `<text x="${x(i)}" y="236" text-anchor="middle" font-size="15" font-weight="700" fill="${i === 6 ? CREAM : MIST}">${days[i]}</text>`).join(""), "近七天每日平均心率：74、71、76、73、70、75、72")
    + `<div style="position: absolute; left: 22px; right: 22px; top: 486px; display: flex; flex-direction: column">${[["七天平均", "73 BPM"], ["最低與最高", "70–76"], ["靜止心率", "58 BPM"], ["量測時間", "23:06"]].map(([l, t]) => `<div style="display: flex; justify-content: space-between; align-items: center; height: 52px; border-top: 1px solid ${LINE}">${s(l, 17, { fw: 400, c: MIST })}${s(t, 18)}</div>`).join("")}</div>` + tabs("今天"));
}
