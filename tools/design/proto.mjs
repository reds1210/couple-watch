// The working prototype: two watches side by side in one artboard.
import { readFileSync, writeFileSync } from "node:fs";
import { save, f, SZ } from "./lib.mjs";
import { BG, CREAM, MIST, RED, fonts, font, look } from "./dial.mjs";
import { people, data, watchFace, motion, show } from "./screens.mjs";

const BW = 1440, BH = 880, GROUND = "#C6D3D6", DARK = "#17323D", CY = 440;
const body = (p, left) => {
  const z = SZ[p.size], x0 = 280, x = x0 - z.cw / 2, y = CY - z.ch / 2, r = z.r + 42, near = f(z.cw * 0.4), far = f(z.cw * 0.345), yb = y + z.ch, i = p.id;
  const strap = (d) => `<path d="M${x0 - far + d} -4 L${x0 + far + d} -4 C${x0 + far + d} ${f(y * 0.55)} ${x0 + near + d} ${f(y * 0.6)} ${x0 + near + d} ${f(y + 60)} L${x0 - near + d} ${f(y + 60)} C${x0 - near + d} ${f(y * 0.6)} ${x0 - far + d} ${f(y * 0.55)} ${x0 - far + d} -4 Z"></path><path d="M${x0 - far + d} ${BH + 4} L${x0 + far + d} ${BH + 4} C${x0 + far + d} ${f(BH - y * 0.55)} ${x0 + near + d} ${f(BH - y * 0.6)} ${x0 + near + d} ${f(yb - 60)} L${x0 - near + d} ${f(yb - 60)} C${x0 - near + d} ${f(BH - y * 0.6)} ${x0 - far + d} ${f(BH - y * 0.55)} ${x0 - far + d} ${BH + 4} Z"></path>`;
  const k = z.w / 416;
  return `<div style="position: absolute; left: ${left}px; top: 0; width: 560px; height: ${BH}px; animation: {{ ${i}.shake }}">
<svg aria-hidden="true" width="560" height="${BH}" viewBox="0 0 560 ${BH}" style="position: absolute; left: 0; top: 0"><defs><linearGradient id="metal${i}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${look.metal[0]}"></stop><stop offset="1" stop-color="${look.metal[1]}"></stop></linearGradient></defs>
<g fill="${look.shadow}">${strap(16)}<rect x="${x + 16}" y="${y + 18}" width="${z.cw}" height="${z.ch}" rx="${r}"></rect></g><g fill="${look.strap}">${strap(0)}</g>
<rect x="${x0 + z.cw / 2 - 2}" y="${f(CY + z.ch * 0.04)}" width="7" height="104" rx="3.5" fill="${look.metal[1]}"></rect></svg>
<button type="button" onClick="{{ ${i}.crown }}" aria-label="按錶冠，回到錶面" title="按錶冠" style="position: absolute; left: ${x0 + z.cw / 2 - 14}px; top: ${f(CY - z.ch * 0.25 - 8)}px; width: 48px; height: 94px; border: 0; padding: 0; background: transparent; cursor: pointer"><span style="display: block; width: 30px; height: 78px; margin-left: 8px; border-radius: 9px; background: ${look.metal[1]}"></span></button>
<svg aria-hidden="true" width="560" height="${BH}" viewBox="0 0 560 ${BH}" style="position: absolute; left: 0; top: 0; pointer-events: none"><rect x="${x}" y="${y}" width="${z.cw}" height="${z.ch}" rx="${r}" fill="url(#metal${i})"></rect><rect x="${x + 11}" y="${y + 11}" width="${z.cw - 22}" height="${z.ch - 22}" rx="${r - 11}" fill="#050505"></rect></svg>
<div aria-hidden="true" style="position: absolute; left: ${x - 10}px; top: ${y - 10}px; width: ${z.cw + 20}px; height: ${z.ch + 20}px; box-sizing: border-box; border: 6px solid ${RED}; border-radius: ${r + 10}px; opacity: 0; pointer-events: none; animation: {{ ${i}.rip }}"></div>
<div data-w="${i}" role="group" aria-label="${i === "L" ? "你的手錶" : "小滿的手錶"}" style="position: absolute; left: ${x0 - z.w / 2}px; top: ${CY - z.h / 2}px; width: ${z.w}px; height: ${z.h}px; border-radius: ${z.r}px; overflow: hidden; background: ${BG}; color: ${CREAM}; user-select: none; touch-action: none"><div style="position: absolute; left: 0; top: 0; width: 416px; height: 496px; transform: scale(${k.toFixed(4)}); transform-origin: 0 0">
${watchFace(p, i === "L" ? "p0" : "face")}</div></div>
</div>`;
};
const modeBtn = (on, hole, label) => `<button type="button" onClick="{{ ${on} }}" aria-pressed="{{ ${hole}.on }}" style="height: 52px; border: 2px solid ${DARK}; padding: 0; border-radius: 16px; background: {{ ${hole}.bg }}; color: {{ ${hole}.fg }}; font-family: inherit; font-size: 18px; font-weight: 700; cursor: pointer">${label}</button>`;
const hint = (key, text) => `<div style="display: grid; grid-template-columns: 84px minmax(0, 1fr); column-gap: 10px; align-items: baseline"><dt style="font-size: 17px; font-weight: 700; line-height: 1.45">${key}</dt><dd style="margin: 0; font-size: 17px; line-height: 1.45">${text}</dd></div>`;
const panel = `<div style="position: absolute; left: 579px; top: 40px; width: 282px; height: 800px; display: flex; flex-direction: column; gap: 14px; color: ${DARK}">
<div style="display: flex; justify-content: space-between; font-size: 20px; font-weight: 700; line-height: 1.3"><span>你的手錶</span><span>小滿的手錶</span></div>
<div aria-hidden="true" style="position: relative; flex: none; height: 44px; border-radius: 22px; background: ${DARK}"><span style="position: absolute; left: 22px; right: 22px; top: 21px; height: 2px; background: #3E6470"></span><span style="position: absolute; left: 134px; top: 15px; width: 14px; height: 14px; border-radius: 4px; background: #3E6470"></span><span style="position: absolute; left: 11px; top: 11px; width: 22px; height: 22px; border-radius: 11px; background: ${CREAM}; opacity: {{ flyO }}; animation: {{ flyA }}"></span></div>
<p aria-live="polite" style="margin: 0; min-height: 50px; font-size: 18px; font-weight: 700; line-height: 1.4; text-align: center">{{ cap }}</p>
<div style="display: flex; flex-direction: column; gap: 10px"><span style="font-size: 17px; line-height: 1.3">小滿現在</span><div style="display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px">${modeBtn("worn", "mWorn", "沒開 App")}${modeBtn("app", "mApp", "正在看 App")}${modeBtn("quiet", "mQuiet", "安靜時段")}${modeBtn("offline", "mOffline", "沒有網路")}</div></div>
<button type="button" onClick="{{ nudge }}" style="flex: none; height: 56px; border: 0; padding: 0; border-radius: 28px; background: ${RED}; color: #041A22; font-family: inherit; font-size: 20px; font-weight: 700; cursor: pointer">讓小滿碰你</button>
${show("isHeld", `<button type="button" onClick="{{ morning }}" style="flex: none; width: 282px; height: 56px; border: 0; padding: 0; border-radius: 28px; background: ${DARK}; color: ${CREAM}; font-family: inherit; font-size: 20px; font-weight: 700; cursor: pointer">快轉到早上</button>`)}
<dl style="margin: 10px 0 0; display: flex; flex-direction: column; gap: 10px">${hint("點", "碰對方；連點就是節奏")}${hint("按住", "牽手")}${hint("上下滑", "換頁，滾輪也可以")}${hint("按錶冠", "回到錶面")}</dl>
<div style="margin-top: auto; display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px"><button type="button" onClick="{{ sound }}" aria-pressed="{{ soundOn }}" aria-label="用聲音代替震動" style="height: 48px; border: 0; padding: 0; border-radius: 16px; background: #AEC0C5; color: ${DARK}; font-family: inherit; font-size: 17px; font-weight: 700; cursor: pointer">{{ soundT }}</button><button type="button" onClick="{{ reset }}" style="height: 48px; border: 0; padding: 0; border-radius: 16px; background: #AEC0C5; color: ${DARK}; font-family: inherit; font-size: 17px; font-weight: 700; cursor: pointer">重新開始</button></div>
</div>`;
const flights = [["R", 0, 238], ["L", 238, 0], ["Rh", 0, 119], ["Lh", 238, 119], ["Rr", 119, 238], ["Lr", 119, 0]].flatMap(([n, a, b]) => [0, 1].map((q) => `@keyframes fly${n}${q}{from{transform:translateX(${a}px);background-color:${n.endsWith("r") ? "#F29A7F" : CREAM}}to{transform:translateX(${b}px);background-color:${n.endsWith("h") ? "#F29A7F" : RED}}}`)).join("\n");
const css = `${motion}
${flights}
${[0, 1].map((n) => `@keyframes shake${n}{0%,100%{transform:none}20%{transform:translateX(-3px)}50%{transform:translateX(3px)}80%{transform:translateX(-2px)}}\n@keyframes rip${n}{0%{opacity:.95;transform:scale(1)}100%{opacity:0;transform:scale(1.05)}}`).join("\n")}
button:focus-visible{outline:3px solid ${MIST};outline-offset:3px}`;
const markup = `<div ref="{{ rootRef }}" style="position: relative; width: ${BW}px; height: ${BH}px; box-sizing: border-box; overflow: hidden; background: ${GROUND}; color: ${DARK}; font-family: ${font}">
${body(people.L, 20)}
${body(people.R, 860)}
${panel}
</div>`;
const logic = readFileSync("proto.logic.js", "utf8").replace("__DATA__", () => JSON.stringify(data));
save("X1-two-watches", { title: "兩支手錶", w: BW, h: BH, fonts, css, body: markup, logic });

// Local test page: a tiny stand-in for the canvas runtime, built only from its documented rules.
writeFileSync("out/preview/X1-two-watches.html", `<!doctype html><html lang="zh-Hant-TW"><head><meta charset="utf-8"><link rel="stylesheet" href="https://fonts.googleapis.com/css2?${fonts.map((x) => `family=${x}`).join("&")}&display=swap"><style>body{margin:0}\n${css}</style>
<script src="https://cdn.jsdelivr.net/npm/react@18.3.1/umd/react.development.js"></script><script src="https://cdn.jsdelivr.net/npm/react-dom@18.3.1/umd/react-dom.development.js"></script></head><body><div id="app"></div>
<template id="tpl">${markup}</template>
<script src="../../mini-dc.js"></script>
<script>class Component extends DCLogic {\n${logic}\n}\nmountDC(Component);</script></body></html>`);
console.log("markup", Math.round(markup.length / 1024), "KB");
