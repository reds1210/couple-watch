// node tools/design/test/all.mjs : clicks through the prototype and the phone boards. Build first.
// Every flow gets a browser of its own, three at a time: pages that share one freeze each other.
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
const file = (n) => fileURLToPath(new URL(n, import.meta.url));
const flows = ["touch", "hold", "mood", "doodle", "voice", "heart", "rest", "quiet", "offline", "live", "pages"].map((n) => ["prototype.mjs", n]);
const jobs = [["phone.mjs"], ["joining.mjs"], ["touch.mjs"], ...flows];
let bad = 0;
const run = ([script, ...args]) => new Promise((done) => {
  const p = spawn(process.execPath, [file(script), ...args]); let out = "";
  p.stdout.on("data", (d) => (out += d)); p.stderr.on("data", (d) => (out += d));
  p.on("close", (code) => { const ok = code === 0 && !/PROBLEM|FAILED|TIME OUT|BROKEN/.test(out); if (!ok) bad++; console.log(`${ok ? "ok    " : "FAILED"} ${[script, ...args].join(" ")}\n${out.trimEnd()}\n`); done(); });
});
await Promise.all([0, 1, 2].map(async () => { while (jobs.length) await run(jobs.shift()); }));
console.log(bad ? `${bad} failed` : "all passed"); process.exit(bad ? 1 : 0);
