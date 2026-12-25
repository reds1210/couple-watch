// The prototype with fingers instead of a mouse, on a phone-sized window.
import { browser, sleep } from "../cdp.mjs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const b = await browser(); setTimeout(() => { console.log("TIME OUT"); b.close().then(() => process.exit(1)); }, 28000);
const p = await b.page(pathToFileURL(resolve("out/preview/X1-two-watches.html")).href, 1440, 880, { touch: true });
await p.S("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 1 }); await sleep(400);
const T = (type, pts) => p.S("Input.dispatchTouchEvent", { type, touchPoints: pts.map(([x, y]) => ({ x, y })) });
const tap = async (x, y) => { await T("touchStart", [[x, y]]); await sleep(40); await T("touchEnd", []); };
const L = [300, 440], R = [1140, 440];
await tap(...L); await sleep(2100); console.log("tap     L:", (await p.text("L")).slice(0, 70)); console.log("        R:", (await p.text("R")).slice(0, 70));
for (const y of [0]) { await T("touchStart", [[300, 560]]); for (let i = 1; i <= 8; i++) { await T("touchMove", [[300, 560 - i * 26]]); await sleep(16); } await T("touchEnd", []); } await sleep(500);
console.log("swipe   L:", (await p.text("L")).slice(0, 60));
await T("touchStart", [[300, 330]]); for (let i = 1; i <= 8; i++) { await T("touchMove", [[300, 330 + i * 26]]); await sleep(16); } await T("touchEnd", []); await sleep(500);
await T("touchStart", [L]); await sleep(1500); console.log("hold    L:", (await p.text("L")).slice(0, 60)); await T("touchEnd", []); await sleep(400); console.log("release L:", (await p.text("L")).slice(0, 60));
console.log("errors", await p.run("JSON.stringify([window.errors, [...window.missing]])")); await b.close(); process.exit(0);
