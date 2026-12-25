// Builds a local page for a canvas board, run by the stand-in runtime, with links between boards kept working.
import { readFileSync, writeFileSync } from "node:fs";
import "./lib.mjs";
export const mount = (name) => {
  const src = readFileSync(`out/project/${name}.dc.html`, "utf8");
  const inner = src.slice(src.indexOf("<x-dc>") + 6, src.lastIndexOf("</x-dc>")), script = src.match(/data-dc-script[^>]*>([\s\S]*?)<\/script>/)[1];
  const helmet = inner.match(/<helmet>([\s\S]*?)<\/helmet>/)[1], body = inner.replace(/<helmet>[\s\S]*?<\/helmet>/, "").replace(/href="([\w-]+)\.dc\.html"/g, 'href="live-$1.html"');
  writeFileSync(`out/preview/live-${name}.html`, `<!doctype html><html lang="zh-Hant-TW"><head><meta charset="utf-8">${helmet}<script src="https://cdn.jsdelivr.net/npm/react@18.3.1/umd/react.development.js"></script><script src="https://cdn.jsdelivr.net/npm/react-dom@18.3.1/umd/react-dom.development.js"></script></head><body><div id="app"></div><template id="tpl">${body}</template><script src="../../mini-dc.js"></script><script>${script}\nmountDC(Component);</script></body></html>`);
};
