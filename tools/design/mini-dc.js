// Test stand-in for the canvas runtime: holes are plain lookups, sc-if, sc-for, JSX-style events, refs.
class DCLogic extends React.Component {}
const HOLE = /\{\{\s*([^}]+?)\s*\}\}/g, missing = new Set();
const look = (path, scope) => {
  if (path === "true") return true;
  if (path === "false") return false;
  const v = path.split(".").reduce((o, k) => (o == null ? undefined : o[k]), scope);
  if (v === undefined) missing.add(path);
  return v;
};
const EVENTS = { onclick: "onClick", onchange: "onChange" };
const styleOf = (text) => Object.fromEntries(text.split(";").map((d) => d.trim()).filter(Boolean).map((d) => { const n = d.indexOf(":"), k = d.slice(0, n).trim(); return [k.startsWith("--") ? k : k.replace(/-([a-z])/g, (_, c) => c.toUpperCase()), d.slice(n + 1).trim()]; }));
const fill = (text, scope) => { const m = text.match(/^\{\{\s*([^}]+?)\s*\}\}$/); return m ? look(m[1], scope) : text.replace(HOLE, (_, p) => look(p, scope)); };
function nodes(list, scope) {
  return [...list].map((n, i) => {
    if (n.nodeType === 3) { if (!n.data.trim()) return null; const m = n.data.match(/^\s*\{\{\s*([^}]+?)\s*\}\}\s*$/); return m ? look(m[1], scope) : n.data.replace(HOLE, (_, p) => look(p, scope)); }
    if (n.nodeType !== 1) return null;
    const tag = n.localName;
    if (tag === "sc-if") return look(n.getAttribute("value").match(/\{\{\s*(.+?)\s*\}\}/)[1], scope) ? React.createElement(React.Fragment, { key: i }, ...nodes(n.childNodes, scope)) : null;
    if (tag === "sc-for") return React.createElement(React.Fragment, { key: i }, ...look(n.getAttribute("list").match(/\{\{\s*(.+?)\s*\}\}/)[1], scope).map((item, $index) => React.createElement(React.Fragment, { key: $index }, ...nodes(n.childNodes, { ...scope, [n.getAttribute("as")]: item, $index }))));
    const props = { key: i };
    for (const a of n.attributes) {
      const v = fill(a.value, scope);
      props[a.name === "class" ? "className" : EVENTS[a.name] ?? a.name] = a.name === "style" ? styleOf(String(v)) : v;
    }
    return React.createElement(tag, props, ...nodes(n.childNodes, scope));
  });
}
function mountDC(Cls) {
  const tpl = document.getElementById("tpl");
  class App extends Cls { render() { return nodes(tpl.content.childNodes, this.renderVals()); } }
  window.errors = [];
  addEventListener("error", (e) => window.errors.push(e.message));
  window.missing = missing;
  ReactDOM.createRoot(document.getElementById("app")).render(React.createElement(App, { ref: (x) => { window.app = x; } }));
}
