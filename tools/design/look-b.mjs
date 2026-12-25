// Direction B: cut paper. Hands, hearts and slips cut from coloured paper; every page has its own paper colour.
import { watch, clock, save, tapLogic } from "./lib.mjs";

const P = "#FF7FA8", M = "#FFD23F", RED = "#E2452E", WHITE = "#FFF8E7", BLUE = "#2540C4", GREEN = "#0F6B4F", NIGHT = "#152257", INK = "#1C1420";
const font = "Huninn, 'PingFang TC', 'Noto Sans TC', sans-serif";
const fonts = ["Huninn"];
const base = { ground: "#FFD23F", shadow: "#E3B322", strap: "#FFF8E7", metal: ["#D9DCE1", "#8D939C"], font };
const W = 560, H = 812;

// One hand pointing up, wrist at the origin.
const fingers = `<path d="M-46 -122 C-54 -156 -63 -180 -69 -203" stroke-width="29"></path><path d="M-17 -136 C-20 -178 -24 -210 -27 -239" stroke-width="32"></path><path d="M15 -138 C16 -184 17 -222 18 -255" stroke-width="33"></path><path d="M44 -130 C51 -168 57 -202 62 -232" stroke-width="32"></path><path d="M42 -58 C72 -82 94 -106 110 -136" stroke-width="36"></path>`;
const palm = "M-61 -126 C-66 -92 -60 -48 -45 -20 L-43 190 L45 190 L47 -20 C62 -46 64 -92 60 -130 C30 -152 -34 -150 -61 -126 Z";
const hand = (color, x, y, rot, scale, shade = "#0B1550") => {
  const one = (c, dx, dy, o) => `<g transform="translate(${x + dx} ${y + dy}) rotate(${rot}) scale(${scale})" opacity="${o}"><g fill="none" stroke="${c}" stroke-linecap="round">${fingers}</g><path d="${palm}" fill="${c}"></path></g>`;
  // The shadow is one flat group so overlapping strokes do not darken each other.
  return one(shade, 6, 8, 1) + one(color, 0, 0, 1);
};
const star = (cx, cy, r, color, n = 7, turn = 0) => {
  const jitter = [1, 0.86, 1.08, 0.92, 1.05, 0.84, 1.1, 0.95, 1.02];
  const pts = Array.from({ length: n * 2 }, (_, i) => {
    const a = (i / (n * 2)) * Math.PI * 2 + turn, k = (i % 2 ? 0.46 : 1) * jitter[i % jitter.length];
    return `${(cx + Math.cos(a) * r * k).toFixed(1)},${(cy + Math.sin(a) * r * k).toFixed(1)}`;
  });
  return `<polygon points="${pts.join(" ")}" fill="${color}"></polygon>`;
};
const slipClips = ["polygon(1% 5%, 99% 0, 100% 94%, 0 100%)", "polygon(0 0, 100% 6%, 98.5% 100%, 1% 95%)", "polygon(0.5% 3%, 98.5% 0, 100% 100%, 0 96%)", "polygon(0 6%, 99.5% 0, 99% 97%, 1% 100%)"];

// B1 partner (42 mm): two paper hands meet when tapped.
{
  const vals = { yours: ["translate(0px, 0px)", "translate(2px, 36px)"], mine: ["translate(0px, 0px)", "translate(-12px, -38px)"], burst: ["0", "1"], label: ["碰一下", "碰到了"] };
  const ease = "transition: transform .45s cubic-bezier(.3,1.5,.5,1)";
  save("B1-partner", {
    title: "B 對方", w: W, h: H, fonts, logic: tapLogic(vals), holes: vals,
    body: watch(42, { ...base, screen: BLUE }, `<button type="button" onClick="{{ send }}" aria-label="碰一下小滿" style="position: absolute; left: 0; top: 0; width: 374px; height: 446px; border: 0; padding: 0; background: ${BLUE}; color: ${WHITE}; font-family: inherit; cursor: pointer; overflow: hidden">
<svg aria-hidden="true" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0">
${star(300, 268, 30, RED, 7, 0.3)}${star(56, 262, 20, WHITE, 6, 0.1)}
<g style="opacity: {{burst}}; transition: opacity .2s">${star(246, 236, 24, WHITE, 7, 0.5)}${star(120, 238, 30, RED, 7, 0)}${star(336, 236, 15, M, 6, 0.2)}${star(92, 206, 16, M, 6, 0.4)}</g>
<g style="transform: {{yours}}; ${ease}">${hand(P, 112, -14, 163, 0.84)}</g>
<g style="transform: {{mine}}; ${ease}">${hand(M, 262, 462, -17, 0.84)}</g>
</svg>
<span style="position: absolute; left: 246px; top: 82px; display: flex; flex-direction: column; align-items: flex-start; text-align: left">
<span style="font-size: 50px; line-height: 1.15">小滿</span>
<span style="font-size: 28px; line-height: 1.3">平靜</span>
<span style="font-size: 24px; line-height: 1.3">3 分鐘前</span>
</span>
<span style="position: absolute; left: 34px; top: 332px; font-size: 36px; line-height: 1.2">{{label}}</span>
</button>
${clock(42, "22:09", "#FFFFFF")}`),
  });
}

// B2 live heartbeat (42 mm).
{
  const heart = "M188 380 C146 334 50 274 41 184 C35 112 90 72 137 80 C166 86 181 106 188 131 C199 102 224 80 255 81 C306 84 338 126 331 188 C321 272 228 336 188 380 Z";
  save("B2-heartbeat", {
    title: "B 心跳", w: W, h: H, fonts,
    css: "@keyframes b2beat{0%{transform:scale(1)}14%{transform:scale(1.045)}30%{transform:scale(.99)}42%{transform:scale(1.02)}60%{transform:scale(1)}}\n.b2{animation:b2beat .833s ease-out infinite;transform-origin:188px 226px}",
    body: watch(42, { ...base, screen: RED }, `<svg aria-hidden="true" width="374" height="446" viewBox="0 0 374 446" style="position: absolute; left: 0; top: 0">
<g class="b2"><path d="${heart}" fill="#A62A18" transform="translate(7 9)"></path><path d="${heart}" fill="${P}"></path></g>
${star(52, 344, 17, M, 6, 0.2)}
${hand(M, 304, 520, -24, 0.84, "#A62A18")}
</svg>
<div style="position: absolute; left: 0; right: 0; top: 122px; display: flex; flex-direction: column; align-items: center; color: ${INK}">
<span style="font-size: 124px; line-height: 1">72</span>
<span style="font-size: 26px; line-height: 1.2">BPM・2 秒前</span>
</div>
<button type="button" style="position: absolute; left: 42px; top: 366px; width: 140px; height: 56px; border: 0; padding: 0; text-align: left; background: transparent; color: ${WHITE}; font-family: inherit; font-size: 31px; line-height: 1.2">按住感受</button>
<span style="position: absolute; left: 42px; top: 24px; font-size: 30px; line-height: 1.25; color: ${WHITE}">小滿</span>
${clock(42)}`),
  });
}

const icons = {
  heart: (c) => `<path d="M28 50 C20 41 5 32 5 18 C5 8 14 4 20 7 C25 9 27 13 28 17 C30 12 33 7 39 7 C47 7 52 13 51 21 C49 33 36 41 28 50 Z" fill="${c}"></path>`,
  moon: (c) => `<path d="M38 5 C22 6 9 18 9 32 C9 45 21 53 34 51 C42 50 48 46 51 40 C38 43 28 35 28 24 C28 16 32 9 38 5 Z" fill="${c}"></path>`,
  foot: (c) => `<path d="M17 24 C10 24 7 32 10 40 C13 48 16 52 22 51 C29 50 28 43 27 38 C26 32 25 24 17 24 Z" fill="${c}"></path><path d="M38 6 C31 5 28 13 30 21 C32 29 35 33 41 32 C48 31 47 24 46 19 C45 13 44 7 38 6 Z" fill="${c}"></path><circle cx="9" cy="18" r="4" fill="${c}"></circle><circle cx="17" cy="15" r="4" fill="${c}"></circle><circle cx="25" cy="18" r="3.5" fill="${c}"></circle>`,
  leaf: (c, v) => `<path d="M8 48 C4 26 18 8 50 6 C50 34 34 50 14 46 Z" fill="${c}"></path><path d="M10 48 C20 34 28 26 40 17" fill="none" stroke="${v}" stroke-width="3.5" stroke-linecap="round"></path>`,
  drop: (c) => `<path d="M29 4 C38 17 48 26 47 37 C46 47 38 53 28 52 C17 51 9 45 10 35 C11 25 22 17 29 4 Z" fill="${c}"></path>`,
};

// B3 today's numbers (46 mm): one slip of paper per value.
{
  const rows = [
    [icons.heart(RED), "72", "BPM", "心率・3 分鐘前", P, -1.3], [icons.foot(BLUE), "6,120", "步", "步數・12 分鐘前", M, 0.9],
    [icons.leaf(GREEN, WHITE), "48", "毫秒", "心率變異・2 小時前", WHITE, -0.7], [icons.moon(NIGHT), "7:12", "小時", "睡眠・今早 7 點", "#9AD4F2", 1.2], [icons.drop(RED), "97", "%", "血氧・昨晚", P, -0.8],
  ];
  save("B3-numbers", {
    title: "B 今日數字", w: W, h: H, fonts,
    body: watch(46, { ...base, screen: GREEN }, `<div style="position: absolute; left: 24px; right: 24px; top: 82px; display: flex; flex-direction: column; gap: 8px">
${rows.map(([ic, v, u, l, bg, rot], i) => `<div style="display: flex; align-items: center; gap: 14px; height: 92px; box-sizing: border-box; padding: 0 18px; background: ${bg}; color: ${INK}; transform: rotate(${rot}deg); clip-path: ${slipClips[i % 4]}">
<svg aria-hidden="true" width="56" height="56" viewBox="0 0 56 56" style="flex: none">${ic}</svg>
<span style="display: flex; flex-direction: column">
<span style="display: flex; align-items: baseline; gap: 8px"><span style="font-size: 44px; line-height: 1.05">${v}</span><span style="font-size: 25px">${u}</span></span>
<span style="font-size: 24px; line-height: 1.25">${l}</span>
</span>
</div>`).join("\n")}
</div>
<span style="position: absolute; left: 48px; top: 28px; font-size: 32px; line-height: 1.2; color: ${WHITE}">小滿今天</span>
${clock(46)}`),
  });
}

const plane = (cx, cy, rot, k) => `<g transform="translate(${cx} ${cy}) rotate(${rot}) scale(${k})"><path d="M7 -88 L-58 72 L7 42 L72 72 Z" fill="#0A1338"></path><path d="M0 -96 L-66 64 L0 34 Z" fill="${WHITE}"></path><path d="M0 -96 L66 64 L0 34 Z" fill="#D9CDB4"></path></g>`;

// B4 where (46 mm): the paper plane points to the partner, the sky is theirs.
{
  save("B4-place", {
    title: "B 位置", w: W, h: H, fonts,
    body: watch(46, { ...base, screen: NIGHT }, `<svg aria-hidden="true" width="416" height="496" viewBox="0 0 416 496" style="position: absolute; left: 0; top: 0">
<path d="M126 62 C88 66 58 96 60 134 C62 172 96 196 134 190 C156 186 172 174 180 158 C146 166 116 148 112 116 C110 94 116 74 126 62 Z" fill="${M}"></path>
${star(338, 122, 17, WHITE, 6, 0.2)}${star(292, 78, 10, M, 5, 0.4)}${star(352, 226, 12, M, 6, 0.1)}${star(66, 262, 13, WHITE, 6, 0.3)}
<path d="M-6 372 C54 316 110 330 162 356 C206 326 262 306 316 334 C360 356 396 344 424 328 L424 500 L-6 500 Z" fill="${BLUE}"></path>
<path d="M-6 424 C70 384 150 400 208 420 C280 392 350 396 424 416 L424 500 L-6 500 Z" fill="${GREEN}"></path>
<path d="M306 312 C290 300 276 292 262 284" fill="none" stroke="${WHITE}" stroke-width="5" stroke-linecap="round" stroke-dasharray="1 14"></path>
${plane(218, 236, -48, 0.86)}
</svg>
<div style="position: absolute; left: 62px; top: 352px; width: 292px; height: 80px; display: flex; align-items: center; justify-content: center; gap: 8px; background: ${WHITE}; color: ${INK}; transform: rotate(-1.4deg); clip-path: ${slipClips[1]}">
<span style="font-size: 52px; line-height: 1">2,104</span><span style="font-size: 30px; line-height: 1">公里</span>
</div>
<span style="position: absolute; left: 0; right: 0; top: 440px; text-align: center; font-size: 27px; line-height: 1.25; color: ${WHITE}">那邊 23:09・晴 8°</span>
${clock(46)}`),
  });
}

// B5 phone, 13 mini size.
{
  const nav = {
    today: `<path d="M12 20 C8 16 3.5 13 3.5 8.5 C3.5 5.5 6 4 8 4.5 C10 5 11.4 6.4 12 8 C12.8 6.2 14.4 4.6 16.6 4.6 C19 4.6 20.8 6.6 20.4 9.2 C19.8 13.4 15.6 16.4 12 20 Z"></path>`,
    send: `<path d="M3.5 11.5 L20.5 4 L15 20.5 L11.5 13.5 Z"></path>`,
    memory: `<path d="M5 4.5 L18.5 4 L19.5 19.5 L4.5 20 Z"></path>`,
    settings: `<path d="M4 7 L20 6.4 L20 9.6 L4 10 Z"></path><path d="M4 14.4 L20 14 L20 17.4 L4 17.8 Z"></path>`,
  };
  const tabs = [["today", "今天", true], ["send", "傳送"], ["memory", "回憶"], ["settings", "設定"]];
  const slips = [[icons.heart(RED), "72", "BPM", "心率・3 分鐘前", P, -1.2], [icons.moon(NIGHT), "7:12", "小時", "睡眠・今早", "#9AD4F2", 1], [icons.foot(BLUE), "6,120", "步", "步數・12 分鐘前", M, 0.8], [icons.drop(RED), "97", "%", "血氧・昨晚", "#BFE3C6", -0.9]];
  save("B5-phone", {
    title: "B 手機的今天", w: 375, h: 812, fonts,
    body: `<div style="position: relative; width: 375px; height: 812px; box-sizing: border-box; overflow: hidden; background: ${WHITE}; color: ${INK}; font-family: ${font}">
<svg aria-hidden="true" width="375" height="480" viewBox="0 0 375 480" style="position: absolute; left: 0; top: 0">
<path d="M0 0 H375 V428 C330 420 300 434 262 429 C214 423 176 439 128 431 C82 424 40 438 0 430 Z" fill="${BLUE}"></path>
<g><clipPath id="sky"><path d="M0 0 H375 V428 C330 420 300 434 262 429 C214 423 176 439 128 431 C82 424 40 438 0 430 Z"></path></clipPath><g clip-path="url(#sky)">
${star(66, 206, 22, WHITE, 6, 0.2)}${star(318, 264, 26, RED, 7, 0.1)}${star(52, 300, 13, M, 6, 0.5)}
${hand(P, 292, -20, 197, 0.98)}
${hand(M, 122, 482, 17, 0.98)}
</g></g>
</svg>
<div style="position: absolute; left: 26px; top: 62px; display: flex; flex-direction: column; color: ${WHITE}">
<h1 style="margin: 0; font-size: 44px; font-weight: 400; line-height: 1.15">小滿</h1>
<span style="font-size: 17px; line-height: 1.4">平靜・3 分鐘前</span>
</div>
<button type="button" style="position: absolute; left: 236px; top: 346px; width: 114px; height: 50px; border: 0; padding: 0; background: ${WHITE}; color: ${INK}; font-family: inherit; font-size: 21px; transform: rotate(-2deg); clip-path: polygon(2% 6%, 98% 0, 100% 92%, 0 100%)">碰一下</button>
<div style="position: absolute; left: 20px; right: 20px; top: 456px; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px">
${slips.map(([ic, v, u, l, bg, rot], i) => `<div style="display: flex; align-items: center; gap: 7px; height: 80px; box-sizing: border-box; padding: 0 8px 0 12px; background: ${bg}; transform: rotate(${rot}deg); clip-path: ${slipClips[i % 4]}">
<svg aria-hidden="true" width="32" height="32" viewBox="0 0 56 56" style="flex: none">${ic}</svg>
<span style="display: flex; flex-direction: column">
<span style="display: flex; align-items: baseline; gap: 4px"><span style="font-size: 27px; line-height: 1.1">${v}</span><span style="font-size: 14px">${u}</span></span>
<span style="font-size: 13px; line-height: 1.4; white-space: nowrap">${l}</span>
</span>
</div>`).join("\n")}
</div>
<div style="position: absolute; left: 20px; right: 20px; top: 646px; height: 58px; box-sizing: border-box; padding: 0 16px; display: flex; align-items: center; justify-content: space-between; background: ${NIGHT}; color: ${WHITE}; clip-path: ${slipClips[2]}">
<span style="font-size: 18px">相隔 2,104 公里</span><span style="font-size: 15px">那邊 23:09・8°</span>
</div>
<nav aria-label="分頁" style="position: absolute; left: 0; right: 0; bottom: 0; height: 83px; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr))">
${tabs.map(([k, l, on]) => `<button type="button" style="height: 52px; border: 0; padding: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; background: transparent; color: ${on ? BLUE : "#6B5F6E"}; font-family: inherit; font-size: 13px"><svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="currentColor">${nav[k]}</svg>${l}</button>`).join("\n")}
</nav>
</div>`,
  });
}
