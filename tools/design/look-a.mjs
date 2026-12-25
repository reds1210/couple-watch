// Direction A: two circles. Each person is one disc of colour; where they meet, a third colour appears.
import { watch, clock, save, tapLogic, polar } from "./lib.mjs";

const P = "#2AA5E8", M = "#F9613D", O = "#FFD0DE", INK = "#04151F", DIM = "#A9BBC6";
const font = "ui-rounded, 'SF Pro Rounded', Nunito, 'PingFang TC', 'Noto Sans TC', sans-serif";
const fonts = ["Nunito:wght@700;800;900", "Noto+Sans+TC:wght@700;900"];
const look = { ground: "#FFD0DE", shadow: "#F2B4C6", strap: "#FFF6F2", metal: ["#4A4E55", "#1E2126"], screen: "#000000", font };
const W = 560, H = 812;

// A1 partner (42 mm): tap to touch.
{
  const vals = { shift: ["translate(0px, 0px)", "translate(0px, -138px)"], labelShift: ["translate(0px, 0px)", "translate(0px, -92px)"], label: ["碰一下", "送出了"] };
  const move = "transform: {{shift}}; transition: transform .55s cubic-bezier(.3,1.35,.5,1)";
  save("Main", {
    title: "A 對方", w: W, h: H, fonts, logic: tapLogic(vals), holes: vals,
    body: watch(42, look, `<button type="button" onClick="{{ send }}" aria-label="碰一下小滿" style="position: absolute; left: 0; top: 0; width: 374px; height: 446px; border: 0; padding: 0; background: #000000; color: ${INK}; font-family: inherit; cursor: pointer; overflow: hidden">
<svg aria-hidden="true" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0">
<defs><clipPath id="partner"><circle cx="187" cy="220" r="158"></circle></clipPath></defs>
<circle cx="187" cy="220" r="158" fill="${P}"></circle>
<g style="${move}"><circle cx="187" cy="544" r="158" fill="${M}"></circle></g>
<g clip-path="url(#partner)"><g style="${move}"><circle cx="187" cy="544" r="158" fill="${O}"></circle></g></g>
</svg>
<span style="position: absolute; left: 0; right: 0; top: 104px; display: flex; flex-direction: column; align-items: center; gap: 2px">
<span style="font-size: 66px; font-weight: 900; line-height: 1.15">小滿</span>
<span style="font-size: 30px; font-weight: 800; line-height: 1.25">平靜</span>
<span style="font-size: 26px; font-weight: 700; line-height: 1.3">72 BPM・3 分鐘前</span>
</span>
<span style="position: absolute; left: 0; right: 0; top: 396px; text-align: center; font-size: 28px; font-weight: 900; line-height: 1.2; ${move.replace("shift", "labelShift")}">{{label}}</span>
</button>
${clock(42)}`),
  });
}

// A2 live heartbeat (42 mm), shown while my finger is down.
{
  const beat = "animation: a2beat .833s ease-out infinite; transform-origin: 187px 192px";
  const ring = (r, prev, o, prevO, i) => ({
    el: `<circle cx="187" cy="192" r="${r}" fill="none" stroke="${P}" stroke-width="5" opacity="${o}" style="transform-origin: 187px 192px; animation: a2ring${i} .833s linear infinite"></circle>`,
    css: `@keyframes a2ring${i}{from{transform:scale(${(prev / r).toFixed(3)});opacity:${prevO}}to{transform:scale(1);opacity:${o}}}`,
  });
  const rings = [ring(153, 131, 0.55, 0.9, 1), ring(176, 153, 0.3, 0.55, 2), ring(200, 176, 0.12, 0.3, 3)];
  save("A2-heartbeat", {
    title: "A 心跳", w: W, h: H, fonts,
    css: `@keyframes a2beat{0%{transform:scale(1)}14%{transform:scale(1.05)}30%{transform:scale(.99)}42%{transform:scale(1.02)}60%{transform:scale(1)}}\n${rings.map((r) => r.css).join("\n")}`,
    body: watch(42, look, `<svg aria-hidden="true" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0">
<defs><clipPath id="heart"><circle cx="187" cy="192" r="131"></circle></clipPath><linearGradient id="fade" x1="0" y1="0" x2="0" y2="1"><stop offset="0.5" stop-color="#000000"></stop><stop offset="1" stop-color="#000000" stop-opacity="0"></stop></linearGradient></defs>
${rings.map((r) => r.el).join("\n")}
<rect x="0" y="0" width="374" height="132" fill="url(#fade)"></rect>
<circle cx="187" cy="192" r="131" fill="${P}" style="${beat}"></circle>
<circle cx="187" cy="440" r="166" fill="${M}"></circle>
<g clip-path="url(#heart)"><circle cx="187" cy="440" r="166" fill="${O}"></circle></g>
</svg>
<div style="position: absolute; left: 0; right: 0; top: 88px; display: flex; flex-direction: column; align-items: center; color: ${INK}">
<span style="font-size: 132px; font-weight: 900; line-height: 1; letter-spacing: -4px">72</span>
<span style="font-size: 26px; font-weight: 800; line-height: 1.2">BPM・2 秒前</span>
</div>
<button type="button" style="position: absolute; left: 47px; top: 332px; width: 280px; height: 88px; border: 0; padding: 0; background: transparent; color: ${INK}; font-family: inherit; font-size: 34px; font-weight: 900; line-height: 1.2">按住感受</button>
<span style="position: absolute; left: 42px; top: 24px; font-size: 30px; font-weight: 800; line-height: 1.25; color: #FFFFFF">小滿</span>
${clock(42)}`),
  });
}

// A3 today's numbers (46 mm): the larger the dot, the fresher the value.
{
  const rows = [
    ["72", "BPM", "心率・3 分鐘前", 58], ["6,120", "步", "步數・12 分鐘前", 48],
    ["48", "毫秒", "心率變異・2 小時前", 34], ["7:12", "小時", "睡眠・今早 7 點", 24], ["97", "%", "血氧・昨晚", 16],
  ];
  save("A3-numbers", {
    title: "A 今日數字", w: W, h: H, fonts,
    body: watch(46, look, `<div style="position: absolute; left: 34px; right: 30px; top: 84px; display: flex; flex-direction: column; gap: 4px">
${rows.map(([v, u, l, d]) => `<div style="display: flex; align-items: center; gap: 18px; height: 92px">
<span aria-hidden="true" style="flex: none; width: 60px; display: flex; justify-content: center"><span style="width: ${d}px; height: ${d}px; border-radius: 50%; background: ${P}"></span></span>
<span style="display: flex; flex-direction: column">
<span style="display: flex; align-items: baseline; gap: 8px"><span style="font-size: 52px; font-weight: 900; line-height: 1.05">${v}</span><span style="font-size: 26px; font-weight: 800; color: ${DIM}">${u}</span></span>
<span style="font-size: 25px; font-weight: 700; line-height: 1.25; color: ${DIM}">${l}</span>
</span>
</div>`).join("\n")}
</div>
<span style="position: absolute; left: 48px; top: 28px; font-size: 32px; font-weight: 900; line-height: 1.2">小滿今天</span>
${clock(46)}`),
  });
}

// A4 where (46 mm): my disc in the middle, the partner sits in the true direction.
{
  const cx = 208, cy = 214, r = 134, [px, py] = polar(cx, cy, r, -138);
  save("A4-place", {
    title: "A 位置", w: W, h: H, fonts,
    body: watch(46, look, `<svg aria-hidden="true" width="416" height="496" viewBox="0 0 416 496" style="position: absolute; left: 0; top: 0">
<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="#2B3A44" stroke-width="4"></circle>
<circle cx="${cx}" cy="${cy}" r="56" fill="${M}"></circle>
<circle cx="${px}" cy="${py}" r="62" fill="#000000"></circle>
<circle cx="${px}" cy="${py}" r="52" fill="${P}"></circle>
</svg>
<span style="position: absolute; left: ${cx - 56}px; top: ${cy - 22}px; width: 112px; text-align: center; font-size: 34px; font-weight: 900; line-height: 44px; color: ${INK}">我</span>
<span style="position: absolute; left: ${px - 52}px; top: ${py - 20}px; width: 104px; text-align: center; font-size: 32px; font-weight: 900; line-height: 40px; color: ${INK}">小滿</span>
<div style="position: absolute; left: 0; right: 0; top: 364px; display: flex; flex-direction: column; align-items: center; gap: 2px">
<span style="display: flex; align-items: baseline; gap: 8px"><span style="font-size: 62px; font-weight: 900; line-height: 1">2,104</span><span style="font-size: 30px; font-weight: 800">公里</span></span>
<span style="font-size: 27px; font-weight: 700; line-height: 1.3; color: ${DIM}">那邊 23:09・晴 8°</span>
</div>
${clock(46)}`),
  });
}

// A5 phone, 13 mini size.
{
  const icon = {
    today: `<circle cx="9.5" cy="12" r="6.5"></circle><circle cx="15.5" cy="12" r="6.5"></circle>`,
    send: `<path d="M12 20 V5"></path><path d="M5.5 11 L12 4.5 L18.5 11"></path>`,
    memory: `<rect x="4" y="5" width="16" height="14" rx="3"></rect><path d="M4 15 L9 11 L13 14 L16 12 L20 15"></path>`,
    settings: `<path d="M4 8 H20 M4 16 H20"></path><circle cx="9" cy="8" r="2.6" fill="#000000"></circle><circle cx="15" cy="16" r="2.6" fill="#000000"></circle>`,
  };
  const tabs = [["today", "今天", true], ["send", "傳送"], ["memory", "回憶"], ["settings", "設定"]];
  const stats = [["72", "BPM", "心率・3 分鐘前"], ["7:12", "小時", "睡眠・今早"], ["6,120", "步", "步數・12 分鐘前"], ["97", "%", "血氧・昨晚"]];
  save("A5-phone", {
    title: "A 手機的今天", w: 375, h: 812, fonts,
    body: `<div style="position: relative; width: 375px; height: 812px; box-sizing: border-box; overflow: hidden; background: #000000; color: #FFFFFF; font-family: ${font}">
<svg aria-hidden="true" width="375" height="452" viewBox="0 0 375 452" style="position: absolute; left: 0; top: 0">
<defs><clipPath id="lens"><circle cx="134" cy="196" r="150"></circle></clipPath></defs>
<circle cx="134" cy="196" r="150" fill="${P}"></circle>
<circle cx="268" cy="296" r="150" fill="${M}"></circle>
<g clip-path="url(#lens)"><circle cx="268" cy="296" r="150" fill="${O}"></circle></g>
</svg>
<div style="position: absolute; left: 42px; top: 112px; display: flex; flex-direction: column; color: ${INK}">
<h1 style="margin: 0; font-size: 44px; font-weight: 900; line-height: 1.15">小滿</h1>
<span style="font-size: 17px; font-weight: 800; line-height: 1.4">平靜・3 分鐘前</span>
</div>
<button type="button" style="position: absolute; left: 146px; top: 220px; width: 112px; height: 56px; border: 0; padding: 0; background: transparent; color: ${INK}; font-family: inherit; font-size: 22px; font-weight: 900">碰一下</button>
<div style="position: absolute; right: 38px; top: 332px; display: flex; flex-direction: column; align-items: flex-end; color: ${INK}">
<span style="font-size: 32px; font-weight: 900; line-height: 1.15">我</span>
<span style="font-size: 17px; font-weight: 800; line-height: 1.4">有精神</span>
</div>
<div style="position: absolute; left: 24px; right: 24px; top: 472px; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 18px 16px">
${stats.map(([v, u, l]) => `<div style="display: flex; flex-direction: column">
<span style="display: flex; align-items: baseline; gap: 5px"><span style="font-size: 34px; font-weight: 900; line-height: 1.1">${v}</span><span style="font-size: 16px; font-weight: 800; color: ${DIM}">${u}</span></span>
<span style="font-size: 14px; font-weight: 700; line-height: 1.4; color: ${DIM}">${l}</span>
</div>`).join("\n")}
</div>
<div style="position: absolute; left: 24px; right: 24px; top: 640px; display: flex; justify-content: space-between; align-items: center; height: 60px; padding: 0 18px; box-sizing: border-box; border-radius: 30px; background: #15222B">
<span style="font-size: 18px; font-weight: 900">相隔 2,104 公里</span><span style="font-size: 15px; font-weight: 700; color: ${DIM}">那邊 23:09・8°</span>
</div>
<nav aria-label="分頁" style="position: absolute; left: 0; right: 0; bottom: 0; height: 83px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); background: #000000">
${tabs.map(([k, l, on]) => `<button type="button" style="height: 52px; border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; background: transparent; color: ${on ? "#FFFFFF" : DIM}; font-family: inherit; font-size: 12px; font-weight: 800"><svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">${icon[k]}</svg>${l}</button>`).join("\n")}
</nav>
</div>`,
  });
}
