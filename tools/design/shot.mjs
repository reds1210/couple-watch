// node shot.mjs <out> <name> <name> ... : one screenshot with the given previews side by side.
import { writeFileSync, existsSync, rmSync, mkdtempSync } from "node:fs";
import { spawn } from "node:child_process";
import { join, dirname } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { tmpdir } from "node:os";
import { EDGE } from "./cdp.mjs";
const here = dirname(fileURLToPath(import.meta.url));
const [out, ...names] = process.argv.slice(2);
const width = (n) => (/^[PF]\d/.test(n) || n.endsWith("phone") ? (n.includes("max") ? 440 : 375) : 560);
const crop = process.env.CROP ? 600 : 812, tall = names.some((n) => n.includes("max")) ? 956 : crop;
const page = join(here, "out/preview", `${out}.html`), png = join(here, "out/preview", `${out}.png`);
writeFileSync(page, `<!doctype html><body style="margin:0;display:flex;gap:10px;background:#fff">${names.map((n) => `<div style="flex:none;width:${width(n)}px;height:${tall}px;overflow:hidden"><iframe src="${n}.html" style="border:0;width:${width(n)}px;height:${n.includes("max") ? 956 : 812}px;margin-top:${process.env.CROP && !/^[PF]\d/.test(n) ? -106 : 0}px"></iframe></div>`).join("")}</body>`);
rmSync(png, { force: true });
const total = names.reduce((a, n) => a + width(n) + 10, -10), profile = mkdtempSync(join(tmpdir(), "edge-shot-"));
const p = spawn(EDGE, ["--headless=new", "--disable-gpu", "--no-first-run", "--hide-scrollbars", "--allow-file-access-from-files", `--user-data-dir=${profile}`, "--timeout=9000", "--force-prefers-reduced-motion", `--window-size=${total},${tall}`, `--screenshot=${png}`, pathToFileURL(page).href], { stdio: "ignore" });
const start = Date.now();
const wait = setInterval(() => { if (existsSync(png) || Date.now() - start > 25000) { clearInterval(wait); setTimeout(() => { p.kill(); console.log(out, existsSync(png) ? "ok" : "FAILED", Date.now() - start, "ms"); process.exit(0); }, 400); } }, 200);
