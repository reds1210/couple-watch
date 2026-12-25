// The new joining and ending flows, clicked through as Play would.
import { readdirSync, readFileSync, existsSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { mount } from "../mount.mjs";
import { browser, sleep } from "../cdp.mjs";
const names = readdirSync("out/project").filter((n) => /^[FP]\d/.test(n)).map((n) => n.replace(".dc.html", ""));
for (const n of names) { mount(n); for (const [, to] of readFileSync(`out/project/${n}.dc.html`, "utf8").matchAll(/href="([\w-]+\.dc\.html)"/g)) if (!existsSync(`out/project/${to}`)) console.log("BROKEN LINK", n, to); }
const b = await browser(); setTimeout(() => { console.log("TIME OUT"); b.close().then(() => process.exit(1)); }, 28000);
const p = await b.page(pathToFileURL(resolve("out/preview/live-F1-welcome.html")).href, 375, 812);
const where = () => p.run("location.pathname.split('live-')[1]");
const press = async (t) => { await p.press(t); await sleep(350); for (let i = 0; i < 30; i++) { if (await p.run("!!document.querySelector('#app *')").catch(() => false)) break; await sleep(60); } const bad = await p.run("JSON.stringify([window.errors ?? [], [...(window.missing ?? [])]])"); if (bad !== "[[],[]]") console.log("PROBLEM after", t, bad); };
const path = [];
for (const t of ["我收到邀請了", "貼上邀請", "接受邀請", "下一步", "一樣", "允許通知"]) { await press(t); path.push(`${t} → ${(await where()).replace(".html", "")}`); }
await press("全部打開"); path.push("switches on: " + await p.run("document.querySelectorAll('[role=switch][aria-checked=true]').length"));
for (const t of ["完成", "放好了", "開始使用", "設定"]) { await press(t); path.push(`${t} → ${(await where()).replace(".html", "")}`); }
await p.run("document.querySelector('[aria-label=\"設定內容\"]').scrollTo(0, 9999)"); await sleep(150); await p.shot("v-settings");
for (const t of ["解除配對並刪除資料", "取消"]) { await press(t); path.push(`${t} → ${(await where()).replace(".html", "")}`); }
await p.run("document.querySelector('[aria-label=\"設定內容\"]').scrollTo(0, 9999)"); await press("解除配對並刪除資料"); await press("解除並刪除"); path.push("解除並刪除 → " + await where());
console.log(path.join("\n")); await b.close(); process.exit(0);
