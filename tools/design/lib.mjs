// Helpers shared by all boards. Every path is relative to this folder, wherever the command is started.
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
process.chdir(here);
export const rootDir = join(here, "out", "project");
export const previewDir = join(here, "out", "preview");
mkdirSync(rootDir, { recursive: true });
mkdirSync(previewDir, { recursive: true });

export const f = (n) => Math.round(n * 10) / 10;
export const polar = (cx, cy, r, deg) => [f(cx + r * Math.cos((deg * Math.PI) / 180)), f(cy + r * Math.sin((deg * Math.PI) / 180))];
export const arc = (cx, cy, r, from, to) => {
  const [x1, y1] = polar(cx, cy, r, from), [x2, y2] = polar(cx, cy, r, to);
  const sweep = ((to - from) % 360 + 360) % 360;
  return `M${x1} ${y1} A${r} ${r} 0 ${sweep > 180 ? 1 : 0} 1 ${x2} ${y2}`;
};

export const W = 560, H = 812;
// Display and case sizes in the watch's own pixels (326 ppi, 2 px per point).
export const SZ = {
  42: { w: 374, h: 446, r: 100, cw: 462, ch: 539 },
  46: { w: 416, h: 496, r: 112, cw: 500, ch: 590 },
};

export function watch(size, look, screen) {
  const s = SZ[size], cx = W / 2, cy = H / 2;
  const x = cx - s.cw / 2, y = cy - s.ch / 2, R = s.r + 42;
  const near = f(s.cw * 0.4), far = f(s.cw * 0.345), yb = y + s.ch;
  const straps = (dx, dy) => `
<path d="M${cx - far + dx} ${-4 + dy} L${cx + far + dx} ${-4 + dy} C${cx + far + dx} ${f(y * 0.55) + dy} ${cx + near + dx} ${f(y * 0.6) + dy} ${cx + near + dx} ${f(y + 60) + dy} L${cx - near + dx} ${f(y + 60) + dy} C${cx - near + dx} ${f(y * 0.6) + dy} ${cx - far + dx} ${f(y * 0.55) + dy} ${cx - far + dx} ${-4 + dy} Z"></path>
<path d="M${cx - far + dx} ${H + 4} L${cx + far + dx} ${H + 4} C${cx + far + dx} ${f(H - y * 0.55) + dy} ${cx + near + dx} ${f(H - y * 0.6) + dy} ${cx + near + dx} ${f(yb - 60) + dy} L${cx - near + dx} ${f(yb - 60) + dy} C${cx - near + dx} ${f(H - y * 0.6) + dy} ${cx - far + dx} ${f(H - y * 0.55) + dy} ${cx - far + dx} ${H + 4} Z"></path>`;
  return `<div style="position: relative; width: ${W}px; height: ${H}px; box-sizing: border-box; overflow: hidden; background: ${look.ground}; color: #fff; font-family: ${look.font}">
<svg aria-hidden="true" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}" style="position: absolute; left: 0; top: 0">
<defs><linearGradient id="metal" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${look.metal[0]}"></stop><stop offset="1" stop-color="${look.metal[1]}"></stop></linearGradient></defs>
<g fill="${look.shadow}">${straps(18, 0)}<rect x="${x + 18}" y="${y + 20}" width="${s.cw}" height="${s.ch}" rx="${R}"></rect></g>
<g fill="${look.strap}">${straps(0, 0)}</g>
<rect x="${cx + s.cw / 2 - 6}" y="${f(cy - s.ch * 0.25)}" width="22" height="78" rx="9" fill="${look.metal[1]}"></rect>
<rect x="${cx + s.cw / 2 - 2}" y="${f(cy + s.ch * 0.04)}" width="7" height="104" rx="3.5" fill="${look.metal[1]}"></rect>
<rect x="${x}" y="${y}" width="${s.cw}" height="${s.ch}" rx="${R}" fill="url(#metal)"></rect>
<rect x="${x + 11}" y="${y + 11}" width="${s.cw - 22}" height="${s.ch - 22}" rx="${R - 11}" fill="#050505"></rect>
</svg>
<div style="position: absolute; left: ${cx - s.w / 2}px; top: ${cy - s.h / 2}px; width: ${s.w}px; height: ${s.h}px; border-radius: ${s.r}px; overflow: hidden; background: ${look.screen}">
${screen}
</div>
</div>`;
}

export const clock = (size, text = "22:09", color = "#FFFFFF") =>
  `<span style="position: absolute; right: ${size === 42 ? 42 : 48}px; top: ${size === 42 ? 24 : 28}px; font-size: 32px; font-weight: 700; line-height: 1.2; color: ${color}">${text}</span>`;

const still = "@media (prefers-reduced-motion: reduce){*{animation:none!important;transition:none!important}}";

// Writes the canvas file and a plain preview with the {{holes}} filled in.
export function save(name, { title, w, h, fonts, css = "", body, logic, holes = {} }) {
  const link = `<link rel="stylesheet" href="https://fonts.googleapis.com/css2?${fonts.map((x) => `family=${x}`).join("&amp;")}&amp;display=swap">`;
  const style = `<style>\nbody{margin:0}\na{color:inherit}a:hover{color:inherit}\n${css}${css.includes("animation") || body.includes("transition") ? `\n${still}` : ""}\n</style>`;
  const script = logic ?? "renderVals() {\nreturn {};\n}";
  writeFileSync(join(rootDir, `${name}.dc.html`), `<!doctype html>
<html lang="zh-Hant-TW">
<head>
<meta charset="utf-8">
<title>${title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
${link}
${style}
</helmet>
${body}
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{"$preview":{"width":${w},"height":${h}}}'>
class Component extends DCLogic {
${script}
}
</script>
</body>
</html>
`);
  const states = [["", 0], ...(Object.keys(holes).length ? [["-on", 1]] : [])];
  for (const [suffix, i] of states) {
    const filled = body.replace(/\{\{\s*([\w.]+)\s*\}\}/g, (_, k) => {
      if (!(k in holes)) return k.startsWith("send") ? "" : `MISSING(${k})`;
      return holes[k][i];
    });
    writeFileSync(join(previewDir, `${name}${suffix}.html`), `<!doctype html><html lang="zh-Hant-TW"><head><meta charset="utf-8">${link}${style}</head><body>${filled}</body></html>`);
  }
}

// Tap-to-send behaviour shared by the three "partner" screens.
export const tapLogic = (vals) => `constructor(props) {
super(props);
this.state = { sent: false };
this.send = () => {
clearTimeout(this.timer);
this.setState({ sent: true });
this.timer = setTimeout(() => this.setState({ sent: false }), 2200);
};
}
componentWillUnmount() { clearTimeout(this.timer); }
renderVals() {
const on = this.state.sent;
return {
send: this.send,
${Object.entries(vals).map(([k, [off, on]]) => `${k}: on ? ${JSON.stringify(on)} : ${JSON.stringify(off)},`).join("\n")}
};
}`;
