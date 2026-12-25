// Static boards taken from the same screens as the prototype, in one chosen state each.
import { readFileSync } from "node:fs";
import { save, watch, W, H } from "./lib.mjs";
import { look, fonts, BG } from "./dial.mjs";
import { people, data, screens, flags } from "./screens.mjs";
globalThis.requestAnimationFrame = () => 1; globalThis.cancelAnimationFrame = () => {};
const logic = readFileSync("proto.logic.js", "utf8").replace("__DATA__", () => JSON.stringify(data));
const Component = new Function("DCLogic", `return class Component extends DCLogic {${logic}}`)(class { constructor(p) { this.props = p ?? {}; } setState() {} });
const get = (path, scope) => (path === "true" ? true : path === "false" ? false : path.split(".").reduce((o, k) => o?.[k], scope));
const still = (html, scope) => {
  html = html.replace(/<sc-for list="\{\{ ([\w.]+) \}\}" as="(\w+)"[^>]*>([\s\S]*?)<\/sc-for>/g, (_, list, as, inner) => get(list, scope).map((item) => inner.replace(new RegExp(`\\{\\{ ${as}\\.(\\w+) \\}\\}`, "g"), (_, k) => item[k])).join(""));
  html = html.replace(/<sc-if value="\{\{ ([\w.]+) \}\}"[^>]*>((?:(?!<sc-if)[\s\S])*?)<\/sc-if>/g, (_, v, inner) => (get(v, scope) ? inner : ""));
  if (html.includes("<sc-if")) return still(html, scope);
  return html.replace(/ on[A-Z]\w+="\{\{ [\w.]+ \}\}"/g, "").replace(/ data-(hold|pad)="\w+"/g, "").replace(/ class="enter"/g, "").replace(/\{\{ ([\w.]+) \}\}/g, (_, k) => { const v = get(k, scope); if (v === undefined) throw new Error(`no value for ${k}`); return v; });
};
// `size` picks the case; the wearer is always the L person, so the partner is always 小滿.
export const state = (name, title, size, key, change = () => {}) => {
  const c = new Component({}), a = c.m.L;
  a.view = /^p\d$/.test(key) ? "app" : key; if (/^p\d$/.test(key)) a.page = Number(key[1]);
  change(a, c.m);
  const inner = still(screens[key](people.L), c.renderVals());
  save(name, { title, w: W, h: H, fonts, css: /class="(seek|lung|sweep)/.test(inner) ? "@keyframes seek{from{transform:rotate(230deg)}to{transform:rotate(340deg)}}\n.seek{animation:seek 2.4s ease-in-out infinite alternate}" : "", body: watch(size, { ...look, screen: BG }, `<div style="position: absolute; left: 0; top: 0; width: 416px; height: 496px${size === 42 ? "; transform: scale(0.899); transform-origin: 0 0" : ""}">${inner}</div>`) });
};
state("W14-rhythm-46", "連點就是節奏", 46, "p0", (a) => { a.taps = [0, 0.32, 0.64, 1.3]; });
state("W17-quiet-42", "安靜時段", 42, "p0", (a) => { a.sent = 1; a.status = "早上才送到"; });
state("W18-morning-46", "早安", 46, "notif", (a, m) => { m.dawn = true; a.n = { kind: "morning", title: "早安", sub: "昨晚小滿傳了 3 次", taps: [0.05, 0.16, 0.42], a: "回碰", b: "感受" }; });
state("W25-invite-42", "收到邀請", 42, "notif", (a) => { a.n = { kind: "invite", title: "感受心跳", sub: "小滿邀你一起", a: "一起", b: "晚點" }; });
state("W26-wait-46", "等對方", 46, "wait", (a) => { a.act = "heart"; });
state("W27-later-42", "對方現在不方便", 42, "info", (a) => { a.info = { t: "小滿晚點找你", s: "不急" }; });
state("W37-trend-42", "七天趨勢", 42, "trend", (a) => { a.metric = 0; });
state("W41-send-42", "傳送", 42, "p1");
state("W42-mood-46", "心情", 46, "mood", (a) => { a.mood = 1; });
state("W45-clip-42", "十五秒心跳", 42, "clip", (a) => { a.rec = 9.4; });
state("W51-together-42", "一起", 42, "p2");
state("W55-start-46", "約會開始", 46, "date", (a, m) => { m.sec = 14; });
