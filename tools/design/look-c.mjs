// Direction C: a dual-time dial. The partner's day runs around a 24-hour dial; everything else is an exact reading.
import { watch, clock, save, tapLogic, polar, arc, f } from "./lib.mjs";

const BG = "#0A2F3C", CREAM = "#F4EBD3", DIM = "#9DBBC5", RED = "#F0442E", SLEEP = "#45ADDE", GRID = "#24505F";
const font = "B612, 'PingFang TC', 'Noto Sans TC', sans-serif";
const fonts = ["B612:wght@400;700", "Noto+Sans+TC:wght@500;700"];
const look = { ground: "#C6D3D6", shadow: "#A9BABF", strap: "#17323D", metal: ["#EDEFF1", "#9AA3A9"], screen: BG, font };
const W = 560, H = 812;

const deg = (h) => (h / 24) * 360 - 90;
const steps = [0, 0, 0, 0, 0, 0, 0, 0.35, 0.8, 0.3, 0.15, 0.25, 0.7, 0.35, 0.1, 0.2, 0.3, 0.45, 0.95, 0.6, 0.25, 0.3, 0.1, 0];
const touches = [8.1, 12.55, 18.8, 21.4];

// The partner's day: sleep, movement, touches and the current time on one 24-hour ring.
function dial(cx, cy, r, k, needle = "") {
  const out = [];
  for (let i = 0; i < 96; i++) {
    const h = i / 4;
    if (h % 6 <= 0.25 || h % 6 >= 5.75) continue;
    const major = i % 4 === 0;
    const [x1, y1] = polar(cx, cy, r, deg(h)), [x2, y2] = polar(cx, cy, r - (major ? 13 : 7) * k, deg(h));
    out.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${major ? CREAM : DIM}" stroke-width="${f((major ? 3 : 1.6) * k)}"></line>`);
  }
  for (const h of [0, 6, 12, 18]) {
    const [x, y] = polar(cx, cy, r - 9 * k, deg(h));
    out.push(`<text x="${x}" y="${f(y + 7.5 * k)}" text-anchor="middle" font-size="${f(21 * k)}" font-weight="700" fill="${CREAM}">${h}</text>`);
  }
  out.push(`<path d="${arc(cx, cy, f(r - 32 * k), deg(0.2), deg(7.36))}" fill="none" stroke="${SLEEP}" stroke-width="${f(13 * k)}" stroke-linecap="round"></path>`);
  steps.forEach((v, h) => {
    if (!v) return;
    const [x1, y1] = polar(cx, cy, r - 42 * k, deg(h + 0.5)), [x2, y2] = polar(cx, cy, r - (42 - 21 * v) * k, deg(h + 0.5));
    out.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${CREAM}" stroke-width="${f(8 * k)}" stroke-linecap="round"></line>`);
  });
  for (const h of touches) {
    const [x, y] = polar(cx, cy, r - 57 * k, deg(h));
    out.push(`<circle cx="${x}" cy="${y}" r="${f(5.5 * k)}" fill="${RED}"></circle>`);
  }
  const [a1, b1] = polar(cx, cy, r - 58 * k, deg(23.15)), [a2, b2] = polar(cx, cy, r + 4 * k, deg(23.15));
  out.push(`<g style="transform-origin: ${cx}px ${cy}px; ${needle}"><line x1="${a1}" y1="${b1}" x2="${a2}" y2="${b2}" stroke="${BG}" stroke-width="${f(12 * k)}"></line><line x1="${a1}" y1="${b1}" x2="${a2}" y2="${b2}" stroke="${RED}" stroke-width="${f(6 * k)}" stroke-linecap="round"></line></g>`);
  return out.join("\n");
}

// C1 partner (42 mm).
{
  const vals = { spin: ["rotate(0deg)", "rotate(360deg)"], sub: ["3 分鐘前", "已送出"] };
  save("C1-partner", {
    title: "C 對方", w: W, h: H, fonts, logic: tapLogic(vals), holes: vals,
    body: watch(42, look, `<button type="button" onClick="{{ send }}" aria-label="碰一下小滿" style="position: absolute; left: 0; top: 0; width: 374px; height: 446px; border: 0; padding: 0; background: ${BG}; color: ${CREAM}; font-family: inherit; cursor: pointer; overflow: hidden">
<svg aria-hidden="true" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0; font-family: inherit">
${dial(187, 234, 158, 1, "transform: {{spin}}; transition: transform .9s cubic-bezier(.4,0,.2,1)")}
</svg>
<span style="position: absolute; left: 0; right: 0; top: 172px; display: flex; flex-direction: column; align-items: center">
<span style="font-size: 78px; font-weight: 700; line-height: 1; letter-spacing: -2px">72</span>
<span style="font-size: 23px; font-weight: 700; line-height: 1.35">BPM</span>
<span style="font-size: 23px; line-height: 1.3; color: ${DIM}">{{sub}}</span>
</span>
<span style="position: absolute; left: 40px; top: 25px; font-size: 27px; font-weight: 700; line-height: 1.3">小滿 23:09</span>
<span style="position: absolute; left: 38px; bottom: 18px; font-size: 24px; font-weight: 700; line-height: 1.2">睡 7:12</span>
<span style="position: absolute; right: 38px; bottom: 18px; font-size: 24px; font-weight: 700; line-height: 1.2">8° 晴</span>
</button>
${clock(42, "22:09")}`),
  });
}

// C2 live heartbeat (42 mm): one reading every five seconds, plotted as it arrives.
{
  const v = [70, 71, 71, 73, 75, 76, 74, 73, 71, 72, 74, 73, 72];
  const x = (i) => f(74 + i * 21.5), y = (b) => f(326 - (b - 65) * 7);
  save("C2-heartbeat", {
    title: "C 心跳", w: W, h: H, fonts,
    css: "@keyframes c2dot{0%{transform:scale(1)}16%{transform:scale(1.5)}60%{transform:scale(1)}}\n.c2{animation:c2dot .833s ease-out infinite;transform-origin:332px 277px}",
    body: watch(42, look, `<svg role="img" aria-label="最近 60 秒心率，70 到 76 之間，目前 72" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0; font-family: inherit">
${[70, 80].map((b) => `<line x1="74" y1="${y(b)}" x2="346" y2="${y(b)}" stroke="${GRID}" stroke-width="2"></line><text x="62" y="${y(b) + 8}" text-anchor="end" font-size="22" fill="${DIM}">${b}</text>`).join("\n")}
<path d="${v.map((b, i) => `${i ? "L" : "M"}${x(i)} ${y(b)}`).join(" ")}" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path>
<circle class="c2" cx="${x(12)}" cy="${y(72)}" r="10" fill="${RED}" stroke="${BG}" stroke-width="4"></circle>
<text x="74" y="342" font-size="22" fill="${DIM}">60 秒前</text><text x="346" y="342" text-anchor="end" font-size="22" fill="${DIM}">現在</text>
</svg>
<div style="position: absolute; left: 40px; right: 34px; top: 74px; display: flex; align-items: flex-end; gap: 14px; color: ${CREAM}">
<span style="font-size: 124px; font-weight: 700; line-height: 1; letter-spacing: -5px">72</span>
<span style="display: flex; flex-direction: column; padding-bottom: 14px"><span style="font-size: 27px; font-weight: 700; line-height: 1.3">BPM</span><span style="font-size: 24px; line-height: 1.3; color: ${DIM}">2 秒前</span></span>
</div>
<button type="button" style="position: absolute; left: 58px; top: 358px; width: 258px; height: 66px; border: 0; padding: 0; border-radius: 33px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 30px; font-weight: 700">按住感受</button>
<span style="position: absolute; left: 42px; top: 25px; font-size: 28px; font-weight: 700; line-height: 1.3; color: ${CREAM}">小滿</span>
${clock(42, "22:09")}`),
  });
}

// C3 today's numbers (46 mm): the short bar is the last seven days, the mark is now.
const readings = [
  ["心率", "72", "3 分", 0.42], ["步數", "6,120", "12 分", 0.55], ["變異", "48", "2 時", 0.7], ["睡眠", "7:12", "今早", 0.8],
  ["靜止", "58", "今早", 0.3], ["血氧", "97%", "昨晚", 0.6], ["呼吸", "14.5", "昨晚", 0.5],
];
{
  save("C3-numbers", {
    title: "C 今日數字", w: W, h: H, fonts,
    body: watch(46, look, `<div style="position: absolute; left: 36px; right: 34px; top: 78px; display: flex; flex-direction: column">
${readings.map(([l, v, a, p]) => `<div style="display: grid; grid-template-columns: 60px 84px minmax(0, 1fr) 66px; align-items: center; column-gap: 12px; height: 54px; box-sizing: border-box; border-top: 2px solid ${GRID}">
<span style="font-size: 26px; font-weight: 700; line-height: 1">${l}</span>
<svg aria-hidden="true" width="84" height="20" viewBox="0 0 84 20"><line x1="4" y1="10" x2="80" y2="10" stroke="${DIM}" stroke-width="4" stroke-linecap="round"></line><circle cx="${f(6 + p * 72)}" cy="10" r="8" fill="${RED}" stroke="${BG}" stroke-width="4"></circle></svg>
<span style="font-size: 33px; font-weight: 700; line-height: 1; text-align: right; font-variant-numeric: tabular-nums">${v}</span>
<span style="font-size: 23px; line-height: 1; text-align: right; color: ${DIM}">${a}</span>
</div>`).join("\n")}
</div>
<span style="position: absolute; left: 46px; top: 29px; font-size: 30px; font-weight: 700; line-height: 1.25; color: ${CREAM}">小滿今天</span>
${clock(46, "22:09")}`.replace(/<div style="position: absolute; left: 36px/, `<div style="color: ${CREAM}; position: absolute; left: 36px`)),
  });
}

// C4 where (46 mm): a compass bezel with an exact reading in the middle.
{
  const cx = 208, cy = 236, r = 170, parts = [];
  for (let d = 0; d < 360; d += 5) {
    if (d % 90 === 0) continue;
    const major = d % 30 === 0;
    const [x1, y1] = polar(cx, cy, r, d - 90), [x2, y2] = polar(cx, cy, r - (major ? 20 : 11), d - 90);
    parts.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${major ? CREAM : DIM}" stroke-width="${major ? 4 : 2}"></line>`);
  }
  [["北", 0], ["東", 90], ["南", 180], ["西", 270]].forEach(([t, d]) => {
    const [x, y] = polar(cx, cy, r - 14, d - 90);
    parts.push(`<text x="${x}" y="${f(y + 10)}" text-anchor="middle" font-size="29" font-weight="700" fill="${CREAM}">${t}</text>`);
  });
  const b = 312 - 90, tip = polar(cx, cy, r - 28, b), l = polar(cx, cy, r - 72, b - 11), rr = polar(cx, cy, r - 72, b + 11), mid = polar(cx, cy, r - 62, b);
  save("C4-place", {
    title: "C 位置", w: W, h: H, fonts,
    body: watch(46, look, `<svg role="img" aria-label="小滿在西北方 312 度" width="416" height="496" viewBox="0 0 416 496" style="position: absolute; left: 0; top: 0; font-family: inherit">
${parts.join("\n")}
<path d="M${tip} L${rr} L${mid} L${l} Z" fill="${RED}" stroke="${RED}" stroke-width="6" stroke-linejoin="round"></path>
</svg>
<div style="position: absolute; left: 0; right: 0; top: 196px; display: flex; flex-direction: column; align-items: center; color: ${CREAM}">
<span style="font-size: 66px; font-weight: 700; line-height: 1; letter-spacing: -2px">2,104</span>
<span style="font-size: 27px; font-weight: 700; line-height: 1.35">公里</span>
<span style="font-size: 24px; line-height: 1.3; color: ${DIM}">1 分鐘前</span>
</div>
<span style="position: absolute; left: 46px; top: 29px; font-size: 30px; font-weight: 700; line-height: 1.25; color: ${CREAM}">312°</span>
<span style="position: absolute; left: 42px; bottom: 24px; font-size: 27px; font-weight: 700; line-height: 1.2; color: ${CREAM}">23:09</span>
<span style="position: absolute; right: 42px; bottom: 24px; font-size: 27px; font-weight: 700; line-height: 1.2; color: ${CREAM}">8° 晴</span>
${clock(46, "22:09")}`),
  });
}

// C5 phone, 13 mini size.
{
  const nav = {
    today: `<circle cx="12" cy="12" r="8.5"></circle><path d="M12 7 V12 L15.5 14"></path>`,
    send: `<path d="M12 20 V5"></path><path d="M5.5 11 L12 4.5 L18.5 11"></path>`,
    memory: `<path d="M5 4 H19 V20 L12 16 L5 20 Z"></path>`,
    settings: `<path d="M4 8 H20 M4 16 H20"></path><circle cx="9" cy="8" r="2.6" fill="${BG}"></circle><circle cx="15" cy="16" r="2.6" fill="${BG}"></circle>`,
  };
  const tabs = [["today", "今天", true], ["send", "傳送"], ["memory", "回憶"], ["settings", "設定"]];
  const week = { 心率: [74, 71, 76, 73, 70, 75, 72], 睡眠: [6.4, 7.6, 5.9, 7.1, 8, 6.8, 7.2], 步數: [8, 5.2, 9.1, 7, 3.8, 10, 6.1], 變異: [39, 44, 36, 41, 52, 43, 48], 血氧: [96, 97, 97, 95, 98, 96, 97] };
  const spark = (a) => {
    const lo = Math.min(...a), hi = Math.max(...a), p = a.map((v, i) => [f(4 + i * 11), f(23 - ((v - lo) / (hi - lo)) * 18)]);
    return `<path d="${p.map(([x, y], i) => `${i ? "L" : "M"}${x} ${y}`).join(" ")}" fill="none" stroke="${DIM}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="${p[6][0]}" cy="${p[6][1]}" r="4.5" fill="${RED}" stroke="${BG}" stroke-width="2"></circle>`;
  };
  const rows = [["心率", "72", "BPM", "3 分鐘前"], ["睡眠", "7:12", "小時", "今早"], ["步數", "6,120", "步", "12 分鐘前"], ["變異", "48", "毫秒", "2 小時前"], ["血氧", "97", "%", "昨晚"]];
  save("C5-phone", {
    title: "C 手機的今天", w: 375, h: 812, fonts,
    body: `<div style="position: relative; width: 375px; height: 812px; box-sizing: border-box; overflow: hidden; background: ${BG}; color: ${CREAM}; font-family: ${font}">
<div style="position: absolute; left: 22px; right: 22px; top: 56px; display: flex; justify-content: space-between; align-items: baseline">
<h1 style="margin: 0; font-size: 32px; font-weight: 700; line-height: 1.2">小滿</h1><span style="font-size: 17px; font-weight: 700">23:09・晴 8°・2,104 公里</span>
</div>
<svg role="img" aria-label="小滿今天的 24 小時：睡眠、活動與四次觸碰" width="375" height="330" viewBox="0 0 375 330" style="position: absolute; left: 0; top: 102px; font-family: inherit">
${dial(187.5, 162, 152, 0.96)}
</svg>
<div style="position: absolute; left: 0; right: 0; top: 214px; display: flex; flex-direction: column; align-items: center">
<span style="font-size: 62px; font-weight: 700; line-height: 1; letter-spacing: -2px">72</span>
<span style="font-size: 15px; line-height: 1.4; color: ${DIM}">BPM・3 分鐘前</span>
<button type="button" style="margin-top: 4px; width: 104px; height: 44px; border: 0; padding: 0; border-radius: 22px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 18px; font-weight: 700">碰一下</button>
</div>
<div style="position: absolute; left: 22px; right: 22px; top: 440px; display: flex; flex-direction: column">
${rows.map(([l, v, u, a]) => `<div style="display: grid; grid-template-columns: 40px 76px minmax(0, 1fr) 66px; align-items: center; column-gap: 12px; height: 54px; box-sizing: border-box; border-top: 1px solid ${GRID}">
<span style="font-size: 17px; font-weight: 700">${l}</span>
<svg aria-hidden="true" width="76" height="28" viewBox="0 0 76 28">${spark(week[l])}</svg>
<span style="display: flex; align-items: baseline; justify-content: flex-end; gap: 4px; white-space: nowrap"><span style="font-size: 24px; font-weight: 700; font-variant-numeric: tabular-nums">${v}</span><span style="font-size: 14px; color: ${DIM}">${u}</span></span>
<span style="font-size: 14px; text-align: right; color: ${DIM}">${a}</span>
</div>`).join("\n")}
</div>
<nav aria-label="分頁" style="position: absolute; left: 0; right: 0; bottom: 0; height: 83px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); background: ${BG}">
${tabs.map(([k, l, on]) => `<button type="button" style="height: 52px; border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; background: transparent; color: ${on ? CREAM : DIM}; font-family: inherit; font-size: 12px; font-weight: 700"><svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${nav[k]}</svg>${l}</button>`).join("\n")}
</nav>
</div>`,
  });
}
