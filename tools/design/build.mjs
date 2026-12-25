// node tools/design/build.mjs : builds every board, the working prototype and the canvas index into out/.
import { readdirSync, rmSync } from "node:fs";
import { rootDir, previewDir } from "./lib.mjs";
for (const dir of [rootDir, previewDir]) for (const n of readdirSync(dir)) rmSync(`${dir}/${n}`);
// The order matters: later files take a board from earlier ones.
for (const n of ["look-a", "look-b", "look-c", "full-watch", "full-phone", "proto", "states", "flow", "gaps"]) await import(`./${n}.mjs`);
rmSync(`${rootDir}/P6-pair-mini.dc.html`); // F3-pair took its place.
await import("./index.mjs");
