// Walks the phone set-up and tabs by clicking, as Play would.
import { readdirSync, readFileSync, existsSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { mount } from "../mount.mjs";
import { browser, sleep } from "../cdp.mjs";
const names = readdirSync("out/project").filter((n) => /^[FP]\d/.test(n)).map((n) => n.replace(".dc.html", ""));
for (const n of names) { mount(n); for (const [, to] of readFileSync(`out/project/${n}.dc.html`, "utf8").matchAll(/href="([\w-]+\.dc\.html)"/g)) if (!existsSync(`out/project/${to}`)) console.log("BROKEN LINK", n, to); }
const b = await browser(); setTimeout(() => { console.log("TIME OUT"); b.close().then(() => process.exit(1)); }, 45000);
const p = await b.page(pathToFileURL(resolve("out/preview/live-F1-welcome.html")).href, 375, 812);
const where = () => p.run("location.pathname.split('live-')[1]"), says = () => p.run("document.body.innerText.replace(/\\s+/g,' ').slice(0,400)");
const problems = () => p.run("JSON.stringify([window.errors ?? [], [...(window.missing ?? [])]])");
const press = async (t) => { await p.press(t); await sleep(450); for (let i = 0; i < 30; i++) { if (await p.run("!!document.querySelector('#app *')").catch(() => false)) break; await sleep(80); } const bad = await problems(); if (bad !== "[[],[]]") console.log("PROBLEM after", t, bad); };
const step = async (t) => { await press(t); console.log(t.padEnd(12), "→", await where()); };
await step("我收到邀請了"); await step("貼上邀請"); await step("不是我認識的人"); await step("邀請另一半");
await p.run("document.querySelector('#me').focus(), document.querySelector('#me').select()");
console.log("field:", await p.run("(() => { const e = document.querySelector('#me'); const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set; set.call(e, '測試'); e.dispatchEvent(new Event('input', { bubbles: true })); return new Promise((r) => setTimeout(() => r(e.value), 100)); })()"));
await step("下一步"); await step("示範"); await step("不一樣"); await step("示範"); await step("一樣"); await step("允許通知");
const count = () => p.run("[...document.querySelectorAll('[role=switch]')].map((n) => n.getAttribute('aria-checked')).join()");
console.log("switches:", await count()); await press("心率"); await press("位置"); console.log("switches:", await count(), (await says()).match(/分享 \d 項/)?.[0]); await p.shot("v-share"); await press("全部打開"); console.log("switches:", await count()); await press("全部關閉"); console.log("switches:", await count());
await step("完成"); await step("放好了"); await press("碰一下"); await sleep(1100); await p.shot("v-first"); console.log("first:", (await says()).slice(0, 60)); await step("開始使用");
await press("碰一下"); console.log("today:", (await says()).slice(0, 60)); await step("位置"); await press("分享我的位置"); await p.shot("v-map"); console.log("map:", (await says()).slice(-60)); await step("返回"); await step("心率"); await step("返回"); await step("傳送"); await step("回憶"); await step("設定"); await step("今天");
await b.close(); process.exit(0);
