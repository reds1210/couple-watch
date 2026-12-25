// Renders every chosen screen at the device's own pixel size (watch) or point size (phone) for docs/design.
import { writeFileSync, existsSync, rmSync, mkdtempSync, readdirSync } from "node:fs";
import { spawn } from "node:child_process";
import { join, dirname } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { tmpdir } from "node:os";
import { EDGE } from "./cdp.mjs";
const here = dirname(fileURLToPath(import.meta.url));
const all = readdirSync(join(here, "out/project")).filter((f) => /^[WPF]\d/.test(f)).map((f) => f.replace(".dc.html", "")).sort();
const S = { 42: [374, 446, 93, 183], 46: [416, 496, 72, 158] };
const shot = (out, names, cw, ch, cols) => new Promise((done) => {
  const cells = names.map((n) => {
    const w = S[n.slice(-2)], [vw, vh, dx, dy] = w ?? [n.endsWith("max") ? 440 : 375, n.endsWith("max") ? 956 : 812, 0, 0];
    return `<div style="width:${cw}px;height:${ch}px"><div style="width:${vw}px;height:${vh}px;overflow:hidden"><iframe src="${n}.html" style="border:0;width:${w ? 560 : vw}px;height:${w ? 812 : vh}px;margin:-${dy}px 0 0 -${dx}px"></iframe></div></div>`;
  });
  const page = join(here, "out/preview", `${out}.html`), png = join(here, "out/preview", `${out}.png`), rows = Math.ceil(names.length / cols);
  writeFileSync(page, `<!doctype html><body style="margin:0;display:grid;grid-template-columns:repeat(${cols},${cw}px);background:#050505">${cells.join("")}</body>`);
  rmSync(png, { force: true });
  const p = spawn(EDGE, ["--headless=new", "--disable-gpu", "--no-first-run", "--hide-scrollbars", "--allow-file-access-from-files", `--user-data-dir=${mkdtempSync(join(tmpdir(), "edge-shot-"))}`, "--virtual-time-budget=9000", "--force-prefers-reduced-motion", `--window-size=${cols * cw},${rows * ch}`, `--screenshot=${png}`, pathToFileURL(page).href], { stdio: "ignore" });
  const t = Date.now(), w = setInterval(() => { if (existsSync(png) || Date.now() - t > 30000) { clearInterval(w); setTimeout(() => { p.kill(); console.log(out, existsSync(png), Date.now() - t, "ms"); done(); }, 500); } }, 200);
});
const watch = all.filter((n) => n[0] === "W"), phone = all.filter((n) => n[0] !== "W");
writeFileSync(join(here, "out/refs.json"), JSON.stringify({ watch, phone }));
await Promise.all([shot("refs-watch", watch, 416, 496, 6), shot("refs-phone", phone, 440, 956, 6)]);
process.exit(0);
