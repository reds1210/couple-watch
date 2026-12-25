// Phone screens in the dial look. Sizes: 18 Pro Max 440 x 956, 13 mini 375 x 812.
import { save, f } from "./lib.mjs";
import { BG, CARD, DEEP, CREAM, MIST, RED, REST, LINE, font, fonts, s, ticks, nums, ring, ray, hand, H, day, mine, mini, wave } from "./dial.mjs";

export const MAX = { w: 440, h: 956, top: 66, pad: 24 }, MINI = { w: 375, h: 812, top: 54, pad: 22 };
const tabIcon = {
  今天: `<circle cx="12" cy="12" r="8.5"></circle><path d="M12 7 V12 L15.5 14"></path>`, 傳送: `<path d="M12 20 V5"></path><path d="M5.5 11 L12 4.5 L18.5 11"></path>`,
  回憶: `<path d="M5 4 H19 V20 L12 16 L5 20 Z"></path>`, 設定: `<path d="M4 8 H20 M4 16 H20"></path><circle cx="9" cy="8" r="2.6" fill="${BG}"></circle><circle cx="15" cy="16" r="2.6" fill="${BG}"></circle>`,
};
const LINKS = { 今天: "P2-today-mini", 傳送: "P7-send-mini", 回憶: "P8-memory-mini", 設定: "P5-settings-mini" }, BIG = { 今天: "P1-today-max", 傳送: "P3-send-max", 回憶: "P4-memory-max" };
export const tabs = (now, d = MINI) => `<nav aria-label="分頁" style="position: absolute; left: 0; right: 0; bottom: 0; height: 83px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); background: ${BG}; border-top: 1px solid ${LINE}; box-sizing: border-box">
${Object.keys(tabIcon).map((k) => `<a href="${(d === MAX ? BIG : LINKS)[k] ?? "P5-settings-mini"}.dc.html"${k === now ? ` aria-current="page"` : ""} style="height: 52px; text-decoration: none; border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; background: transparent; color: ${k === now ? CREAM : MIST}; font-family: inherit; font-size: 12px; font-weight: 700"><svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${tabIcon[k]}</svg>${k}</a>`).join("\n")}
</nav>`;
export const phone = (name, title, d, inner, opt = {}) => save(name, { ...opt, title, w: d.w, h: d.h, fonts, body: `<div style="position: relative; width: ${d.w}px; height: ${d.h}px; box-sizing: border-box; overflow: hidden; background: ${BG}; color: ${CREAM}; font-family: ${font}">
${inner}
</div>` });
export const h1 = (text, d, right = "") => `<div style="position: absolute; left: ${d.pad}px; right: ${d.pad}px; top: ${d.top}px; display: flex; justify-content: space-between; align-items: baseline"><h1 style="margin: 0; font-size: 34px; font-weight: 700; line-height: 1.2">${text}</h1>${right}</div>`;
export const box = (x, y, w, h, inner, bg = CARD) => `<div style="position: absolute; left: ${x}px; top: ${y}px; width: ${w}px; height: ${h}px; box-sizing: border-box; border-radius: 26px; background: ${bg}">${inner}</div>`;
export const pic = (x, y, w, h, inner, label) => `<svg ${label ? `role="img" aria-label="${label}"` : `aria-hidden="true"`} width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="position: absolute; left: ${x}px; top: ${y}px; font-family: inherit">${inner}</svg>`;

// ---- today
const week = { 心率: [74, 71, 76, 73, 70, 75, 72], 睡眠: [6.4, 7.6, 5.9, 7.1, 8, 6.8, 7.2], 步數: [8, 5.2, 9.1, 7, 3.8, 10, 6.1], 變異: [39, 44, 36, 41, 52, 43, 48], 血氧: [96, 97, 97, 95, 98, 96, 97] };
export const spark = (a) => { const lo = Math.min(...a), hi = Math.max(...a), p = a.map((v, i) => [f(4 + i * 11), f(23 - ((v - lo) / (hi - lo)) * 18)]); return `<path d="${p.map(([x, y], i) => `${i ? "L" : "M"}${x} ${y}`).join(" ")}" fill="none" stroke="${MIST}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"></path><circle cx="${p[6][0]}" cy="${p[6][1]}" r="4.5" fill="${RED}" stroke="${BG}" stroke-width="2"></circle>`; };
const rows = [["心率", "72", "BPM", "3 分鐘前"], ["睡眠", "7:12", "小時", "今早"], ["步數", "6,120", "步", "12 分鐘前"], ["變異", "48", "毫秒", "2 小時前"], ["血氧", "97", "%", "昨晚"]];
for (const [name, d, R, cy, tableY] of [["P1-today-max", MAX, 188, 322, 578], ["P2-today-mini", MINI, 150, 264, 440]]) {
  const cx = d.w / 2, k = R / 158;
  phone(name, "今天", d, h1("小滿", d, s("23:09・晴 8°", 17))
    + pic(0, 0, d.w, cy + R + 12, day(cx, cy, R, k) + hand(cx, cy, R - 58 * k, R + 4 * k, H(23.15), RED, 6 * k) + mine(cx, cy, R, H(22.15), k), "小滿今天的 24 小時：睡眠、活動與互動")
    + `<div style="position: absolute; left: 0; right: 0; top: ${f(cy - 66 * k)}px; display: flex; flex-direction: column; align-items: center">${s("72", 64 * k, { lh: 1, ls: -2 })}${s("BPM・3 分鐘前", 15, { fw: 400, c: MIST, lh: 1.5 })}<button type="button" style="margin-top: ${f(5 * k)}px; width: ${f(108 * k)}px; height: ${Math.max(44, f(42 * k))}px; border: 0; padding: 0; border-radius: 30px; background: ${CREAM}; color: ${BG}; font-family: inherit; font-size: 18px; font-weight: 700">碰一下</button></div>`
    + (d === MAX ? `<div style="position: absolute; left: 24px; right: 24px; top: 532px; display: flex; justify-content: space-between">${s("平靜", 18)}${s("相隔 2,104 公里", 18)}</div>` : "")
    + `<div style="position: absolute; left: ${d.pad}px; right: ${d.pad}px; top: ${tableY}px; display: flex; flex-direction: column">${rows.map(([l, v, u, a]) => `<div style="display: grid; grid-template-columns: 40px 76px minmax(0, 1fr) 70px; align-items: center; column-gap: 12px; height: ${d === MAX ? 56 : 54}px; box-sizing: border-box; border-top: 1px solid ${LINE}">${s(l, 17)}<svg aria-hidden="true" width="76" height="28" viewBox="0 0 76 28">${spark(week[l])}</svg><span style="display: flex; align-items: baseline; justify-content: flex-end; gap: 4px; white-space: nowrap">${s(v, 24, { ex: "font-variant-numeric: tabular-nums" })}${s(u, 14, { c: MIST })}</span>${s(a, 14, { fw: 400, c: MIST, ex: "text-align: right" })}</div>`).join("\n")}</div>`
    + tabs("今天", d));
}

// ---- send
{
  const d = MAX, x = 44;
  const cat = `<path d="M34 62 C28 42 28 26 32 16 C40 18 47 24 51 31 C61 28 75 28 85 31 C90 24 97 18 105 16 C109 27 109 42 103 62 C110 88 94 108 68 108 C42 108 27 88 34 62 Z M55 62 C55 59 58 57 61 58 M82 58 C85 57 88 59 88 62" fill="none" stroke="${CREAM}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"></path><path d="M66 76 L74 76 L70 81 Z" fill="${RED}" stroke="${RED}" stroke-width="4" stroke-linejoin="round"></path>`;
  const item = (y, time, who, text, extra = "") => `<div style="position: absolute; left: 72px; right: 24px; top: ${y}px; display: flex; flex-direction: column; gap: 6px"><span style="display: flex; justify-content: space-between; align-items: baseline">${s(text, 18)}${s(time, 14, { fw: 400, c: MIST })}</span>${extra}</div>` + `<span aria-hidden="true" style="position: absolute; left: ${x - 8}px; top: ${y + 4}px; width: 16px; height: 16px; box-sizing: border-box; border-radius: 8px; ${who ? `background: ${BG}; border: 3px solid ${CREAM}` : `background: ${RED}`}"></span>`;
  const tapLine = `<svg aria-hidden="true" width="260" height="24" viewBox="0 0 260 24"><line x1="8" y1="12" x2="252" y2="12" stroke="${LINE}" stroke-width="3" stroke-linecap="round"></line>${[0, 18, 36, 96, 114].map((v) => `<circle cx="${8 + v}" cy="12" r="7" fill="${RED}"></circle>`).join("")}</svg>`;
  const voice = `<span style="display: flex; align-items: center; gap: 12px"><button type="button" aria-label="播放語音" style="flex: none; width: 48px; height: 48px; border: 0; padding: 0; border-radius: 24px; background: ${CREAM}"><svg aria-hidden="true" width="48" height="48" viewBox="0 0 48 48"><path d="M19 15 L34 24 L19 33 Z" fill="${BG}" stroke="${BG}" stroke-width="3" stroke-linejoin="round"></path></svg></button><svg aria-hidden="true" width="196" height="40" viewBox="0 0 196 40">${Array.from({ length: 28 }, (_, i) => `<line x1="${4 + i * 7}" y1="${f(20 - 16 * wave(i))}" x2="${4 + i * 7}" y2="${f(20 + 16 * wave(i))}" stroke="${i < 11 ? CREAM : MIST}" stroke-width="4" stroke-linecap="round"></line>`).join("")}</svg>${s("0:08", 16)}</span>`;
  const beat = [70, 71, 74, 78, 82, 80, 77, 75, 76, 74, 73, 74, 72, 71, 72];
  const line = `<span style="display: flex; align-items: center; gap: 16px"><svg role="img" aria-label="15 秒心跳，最高 82" width="200" height="44" viewBox="0 0 200 44"><path d="${beat.map((b, i) => `${i ? "L" : "M"}${f(6 + i * 13)} ${f(40 - (b - 68) * 2.5)}`).join(" ")}" fill="none" stroke="${RED}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"></path></svg><button type="button" style="width: 88px; height: 44px; border: 0; padding: 0; border-radius: 22px; background: ${CARD}; color: ${CREAM}; font-family: inherit; font-size: 17px; font-weight: 700">感受</button></span>`;
  const quick = [["碰一下", `<circle cx="0" cy="0" r="9" fill="${CREAM}"></circle><circle cx="0" cy="0" r="19" fill="none" stroke="${CREAM}" stroke-width="3.5"></circle>`], ["心情", `<circle r="17" fill="none" stroke="${CREAM}" stroke-width="3.5"></circle><path d="M-7 5 C-4 10 4 10 7 5" fill="none" stroke="${CREAM}" stroke-width="3.5" stroke-linecap="round"></path><circle cx="-6" cy="-4" r="2.6" fill="${CREAM}"></circle><circle cx="6" cy="-4" r="2.6" fill="${CREAM}"></circle>`],
    ["語音", `<rect x="-7" y="-19" width="14" height="25" rx="7" fill="none" stroke="${CREAM}" stroke-width="3.5"></rect><path d="M-14 0 C-14 17 14 17 14 0 M0 13 V20" fill="none" stroke="${CREAM}" stroke-width="3.5" stroke-linecap="round"></path>`], ["塗鴉", `<path d="M-16 14 C-10 -18 0 21 4 -3 C7 -17 14 -7 17 -15" fill="none" stroke="${CREAM}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"></path>`]];
  phone("P3-send-max", "傳送", d, h1("傳送", d) + `<div aria-hidden="true" style="position: absolute; left: ${x - 1}px; top: 140px; width: 2px; height: 612px; background: ${LINE}"></div>`
    + item(132, "22:01", 0, "小滿碰了你", tapLine) + item(218, "21:40", 1, "你的心情：專心") + item(278, "20:24", 0, "小滿的語音", voice)
    + item(390, "17:48", 1, "你的塗鴉", `<svg role="img" aria-label="一隻貓的塗鴉" width="136" height="124" viewBox="0 0 136 124" style="border-radius: 20px; background: ${DEEP}">${cat}</svg>`) + item(576, "11:33", 0, "小滿的 15 秒心跳", line) + item(686, "08:52", 1, "你碰了小滿")
    + `<div style="position: absolute; left: 20px; right: 20px; top: 762px; height: 104px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); align-items: center">${quick.map(([l, g]) => `<button type="button" style="border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; gap: 4px; background: transparent; color: ${CREAM}; font-family: inherit; font-size: 14px; font-weight: 700"><svg aria-hidden="true" width="68" height="68" viewBox="-34 -34 68 68"><circle r="34" fill="${DEEP}"></circle>${ticks(0, 0, 32, 12, 3, { k: 0.45 })}${g}</svg>${l}</button>`).join("")}</div>`
    + tabs("傳送", d));
}

// ---- memories
{
  const d = MAX, a = (h) => (h - 18) * 60, bars = [];
  for (let h = 19.55; h <= 22.15; h += 1 / 9) { const hot = Math.abs(h - 21.23) < 0.06; bars.push(ray(84, 84, 42, 42 + (hot ? 24 : 6 + 12 * wave(h * 9)), a(h), hot ? RED : CREAM, 4.5)); }
  const pairLine = (v, c) => `<path d="${v.map((b, i) => `${i ? "L" : "M"}${f(8 + i * 10.6)} ${f(72 - (b - 90) * 1.15)}`).join(" ")}" fill="none" stroke="${c}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"></path>`;
  const A = [96, 104, 112, 118, 121, 124, 122, 126, 130, 134, 138, 136, 132], B = [92, 98, 103, 109, 112, 116, 115, 117, 121, 124, 126, 125, 121];
  phone("P4-memory-max", "回憶", d, h1("回憶", d)
    + `<div style="position: absolute; left: 24px; right: 24px; top: 122px; display: flex; align-items: baseline; gap: 10px">${s("951", 92, { lh: 1.05, ls: -4 })}${s("天", 30)}</div>` + `<div style="position: absolute; left: 24px; right: 24px; top: 226px; display: flex; flex-direction: column; gap: 10px">${s("從 2024 年 5 月 20 日開始", 17, { fw: 400, c: MIST })}<svg aria-hidden="true" width="392" height="10" viewBox="0 0 392 10"><line x1="5" y1="5" x2="387" y2="5" stroke="${LINE}" stroke-width="8" stroke-linecap="round"></line><line x1="5" y1="5" x2="235" y2="5" stroke="${CREAM}" stroke-width="8" stroke-linecap="round"></line></svg><span style="display: flex; justify-content: space-between">${s("二週年", 15, { fw: 400, c: MIST })}${s("三週年還有 145 天", 15)}</span></div>`
    + box(24, 332, 392, 210, pic(16, 20, 168, 168, ticks(84, 84, 82, 72, 12, { k: 0.55, gaps: [0, 60, 120, 180, 240, 300], gap: 7 }) + nums(84, 84, 76, [18, 19, 20, 21, 22, 23].map((h) => [h, a(h)]), 13) + bars.join(""), "約會的三小時，心率最高在 21:14") + `<div style="position: absolute; left: 204px; right: 18px; top: 34px; display: flex; flex-direction: column; gap: 5px">${s("12/24 週四", 15, { fw: 400, c: MIST })}${s("約會", 26)}${s("2 小時 36 分", 17)}${s("3,208 步・2 個地點", 15, { fw: 400, c: MIST })}<span style="display: flex; align-items: center; gap: 8px"><span style="width: 11px; height: 11px; border-radius: 6px; background: ${RED}"></span>${s("心動 21:14，118", 15)}</span></div>`)
    + box(24, 556, 392, 128, pic(18, 24, 150, 80, pairLine(A, RED) + pairLine(B, CREAM), "兩人走路時的心率") + `<div style="position: absolute; left: 204px; right: 18px; top: 20px; display: flex; flex-direction: column; gap: 3px">${s("12/20 週日", 15, { fw: 400, c: MIST })}${s("一起走路", 24)}${s("4.2 公里・52 分", 17)}</div>`)
    + `<div style="position: absolute; left: 24px; right: 24px; top: 708px; display: flex; flex-direction: column">${[["小滿生日", "3/8", "72 天"], ["三週年", "5/20", "145 天"]].map(([n, day_, left]) => `<div style="display: grid; grid-template-columns: minmax(0, 1fr) 70px 80px; align-items: center; height: 56px; border-top: 1px solid ${LINE}">${s(n, 18)}${s(day_, 17, { fw: 400, c: MIST })}${s(left, 18, { ex: "text-align: right" })}</div>`).join("")}</div>` + tabs("回憶", d));
}

// ---- settings
{
  const d = MINI;
  const toggle = (name, on) => `<button type="button" role="switch" aria-checked="${on}" aria-label="${name}" style="flex: none; width: 52px; height: 44px; border: 0; padding: 0; background: transparent"><svg aria-hidden="true" width="52" height="44" viewBox="0 0 52 44"><rect x="1" y="7" width="50" height="30" rx="15" fill="${on ? CREAM : LINE}"></rect><circle cx="${on ? 36 : 16}" cy="22" r="12" fill="${on ? BG : MIST}"></circle></svg></button>`;
  const row = (l, sub, right) => `<div style="display: flex; align-items: center; justify-content: space-between; height: 56px; box-sizing: border-box; border-top: 1px solid ${LINE}"><span style="display: flex; flex-direction: column">${s(l, 17)}${sub ? s(sub, 13, { fw: 400, c: MIST }) : ""}</span>${right}</div>`;
  phone("P5-settings-mini", "設定", d, h1("設定", d) + `<div tabindex="0" aria-label="設定內容" style="position: absolute; left: 0; right: 0; top: 108px; bottom: 83px; box-sizing: border-box; padding: 4px 22px 28px; overflow-y: auto; scrollbar-width: none; display: flex; flex-direction: column; gap: 22px"><div style="flex: none; display: flex; flex-direction: column">${s("小滿看得到", 15, { c: MIST, ex: "margin-bottom: 8px" })}${[["心率", "上次傳送 4 分鐘前", 1], ["睡眠", "上次傳送今早 7:40", 1], ["活動與步數", "上次傳送 12 分鐘前", 1], ["血氧、呼吸、手腕溫度", "已關閉", 0], ["環境噪音與日照", "還沒有資料，請檢查健康權限", 1], ["異常提醒", "心率異常、跌倒", 1], ["位置", "打開地圖時更新", 1], ["經期", "已關閉", 0]].map(([l, sub, on]) => row(l, sub, toggle(l, !!on))).join("")}</div>`
    + `<div style="flex: none; display: flex; flex-direction: column">${s("通知", 15, { c: MIST, ex: "margin-bottom: 8px" })}${row("安靜時段", "早上再一起顯示", s("23:00–07:30", 17))}${row("小滿的裝置", "iPhone 與手錶", s("剛剛在線", 15, { fw: 400, c: MIST }))}</div>`
    + `<a href="P11-unpair-mini.dc.html" style="flex: none; height: 50px; display: flex; align-items: center; justify-content: center; border-radius: 25px; background: ${CARD}; color: #FF9C88; font-size: 17px; font-weight: 700; text-decoration: none">解除配對並刪除資料</a></div>` + tabs("設定"));
}

// ---- pairing
{
  const d = MINI, n = 29, c = 8, seed = { v: 7 };
  const rnd = () => (seed.v = (seed.v * 16807) % 2147483647) / 2147483647;
  const finder = (x, y) => `<rect x="${x * c}" y="${y * c}" width="${7 * c}" height="${7 * c}" rx="10" fill="${BG}"></rect><rect x="${(x + 1) * c}" y="${(y + 1) * c}" width="${5 * c}" height="${5 * c}" rx="6" fill="${CREAM}"></rect><rect x="${(x + 2) * c}" y="${(y + 2) * c}" width="${3 * c}" height="${3 * c}" rx="4" fill="${BG}"></rect>`;
  let m = "";
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
    const corner = (x < 8 && y < 8) || (x > n - 9 && y < 8) || (x < 8 && y > n - 9), mid = Math.hypot(x - 14, y - 14) < 5.4;
    if (!corner && !mid && rnd() < 0.48) m += `<rect x="${x * c}" y="${y * c}" width="${c}" height="${c}" rx="2" fill="${BG}"></rect>`;
  }
  phone("P6-pair-mini", "配對", d, `<div style="position: absolute; left: 22px; right: 22px; top: 66px; display: flex; flex-direction: column; gap: 8px"><h1 style="margin: 0; font-size: 34px; font-weight: 700; line-height: 1.2">跟另一半配對</h1>${s("請對方用 iPhone 相機掃描", 17, { fw: 400, c: MIST })}</div>`
    + `<div style="position: absolute; left: 47px; top: 170px; width: 281px; height: 281px; border-radius: 32px; background: ${CREAM}"></div>` + pic(71.5, 194.5, 232, 232, m + finder(0, 0) + finder(n - 7, 0) + finder(0, n - 7) + mini(116, 116, 34, BG), "邀請用的 QR code（示範）")
    + `<button type="button" style="position: absolute; left: 47px; top: 481px; width: 281px; height: 54px; border: 0; padding: 0; border-radius: 27px; background: ${CARD}; color: ${CREAM}; font-family: inherit; font-size: 18px; font-weight: 700">改用連結邀請</button>`
    + `<div style="position: absolute; left: 47px; right: 47px; top: 570px; display: flex; flex-direction: column; gap: 14px">${["15 分鐘內有效，只能用一次。", "掃描後，兩支手機會出現相同的六位數，核對一樣再按完成。", "內容只有你們兩人的裝置打得開。"].map((t) => s(t, 16, { fw: 400, c: MIST, lh: 1.5 })).join("")}</div>`);
}
