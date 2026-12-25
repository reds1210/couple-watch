// Drives a local page in headless Edge with real mouse events and takes screenshots.
import { spawn } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import "./lib.mjs";
export const EDGE = process.env.EDGE ?? "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe";
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export async function browser() {
  const dir = mkdtempSync(join(tmpdir(), "edge-cdp-"));
  const p = spawn(EDGE, ["--headless=new", "--disable-gpu", "--no-first-run", "--hide-scrollbars", "--allow-file-access-from-files", "--disable-background-timer-throttling", "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows", "--remote-debugging-port=0", `--user-data-dir=${dir}`, "about:blank"], { stdio: "ignore" });
  const file = join(dir, "DevToolsActivePort");
  for (let i = 0; i < 100 && !existsSync(file); i++) await sleep(100);
  await sleep(150);
  const [port, path] = readFileSync(file, "utf8").trim().split("\n");
  const ws = new WebSocket(`ws://127.0.0.1:${port}${path}`);
  await new Promise((r, j) => { ws.onopen = r; ws.onerror = j; });
  let id = 0; const wait = new Map();
  ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && wait.has(m.id)) { const [r, j] = wait.get(m.id); wait.delete(m.id); m.error ? j(new Error(m.error.message)) : r(m.result); } };
  const send = (method, params = {}, sessionId) => new Promise((r, j) => { const n = ++id; wait.set(n, [r, j]); ws.send(JSON.stringify({ id: n, method, params, sessionId })); });
  return {
    async page(url, width, height, { scale = 1, touch = false } = {}) {
      const { targetId } = await send("Target.createTarget", { url: "about:blank" });
      const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
      const S = (m, a) => send(m, a, sessionId);
      await S("Page.enable"); await S("Runtime.enable");
      await S("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: scale, mobile: touch });
      await S("Page.navigate", { url });
      const run = async (expr) => { const r = await S("Runtime.evaluate", { expression: expr, awaitPromise: true, returnByValue: true }); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value; };
      for (let i = 0; i < 80; i++) { if (await run("document.readyState === 'complete' && !!(document.querySelector('#app *') || !document.getElementById('app'))").catch(() => false)) break; await sleep(100); }
      await run("document.fonts.ready.then(() => 1)");
      const mouse = (type, x, y, extra = {}) => S("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1, pointerType: "mouse", ...extra });
      const api = {
        run, sleep, S,
        async at(text, side) {
          const r = await run(`(() => { const root = ${side ? `document.querySelector('[data-w="${side}"]')` : "document"}; const b = [...root.querySelectorAll("button, a")].find((n) => (n.getAttribute("aria-label") || "").startsWith(${JSON.stringify(text)}) || n.textContent.trim().startsWith(${JSON.stringify(text)})); if (!b) return null; const q = b.getBoundingClientRect(); return [q.x + q.width / 2, q.y + q.height / 2]; })()`);
          if (!r) throw new Error(`no button "${text}" on ${side ?? "page"}`);
          return r;
        },
        async down(x, y) { await mouse("mouseMoved", x, y, { buttons: 0 }); await mouse("mousePressed", x, y); },
        async up(x, y) { await mouse("mouseReleased", x, y); },
        async click(x, y) { await api.down(x, y); await sleep(30); await api.up(x, y); },
        async press(text, side) { const [x, y] = await api.at(text, side); await api.click(x, y); },
        async drag(points, gap = 16) { await api.down(...points[0]); for (const p of points.slice(1)) { await mouse("mouseMoved", ...p); await sleep(gap); } await api.up(...points.at(-1)); },
        async wheel(x, y, dy) { await S("Input.dispatchMouseEvent", { type: "mouseWheel", x, y, deltaX: 0, deltaY: dy }); },
        async shot(name) { const { data } = await S("Page.captureScreenshot", { format: "png" }); writeFileSync(`out/preview/${name}.png`, Buffer.from(data, "base64")); },
        text: (side) => run(`document.querySelector('[data-w="${side}"]').innerText.replace(/\\s+/g, " ").trim()`),
      };
      return api;
    },
    async close() { await Promise.race([send("Browser.close").catch(() => {}), sleep(1500)]); p.kill(); },
  };
}
