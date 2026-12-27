(() => { "use strict";
const root = document.getElementById("page"), calm = matchMedia("(prefers-reduced-motion: reduce)"), SVG = "http://www.w3.org/2000/svg";
let fr = false, still = calm.matches;
calm.addEventListener("change", () => { still = calm.matches; if (still) showAll(); });
const T = (a, b) => fr ? b : a;
const el = (n, c, t) => { const e = document.createElement(n); if (c) e.className = c; if (t != null) e.textContent = String(t); return e; };
const sv = (n, a, t) => { const e = document.createElementNS(SVG, n); for (const k in a) e.setAttribute(k, a[k]); if (t != null) e.textContent = String(t); return e; };
const arr = v => Array.isArray(v) ? v : [], num = v => { const n = typeof v === "string" ? parseFloat(v) : v; return Number.isFinite(n) ? n : null; };
const str = v => v == null ? "" : String(v);
const css = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
const hue = i => `var(--c${(i % 5) + 1})`;
// Only **bold** and `code`. Everything is set as text, never as markup.
function rich(e, s) { str(s).split(/(\*\*[^*]+\*\*|`[^`]+`)/).forEach(p => { if (/^\*\*.+\*\*$/.test(p)) e.append(el("strong", "", p.slice(2, -2))); else if (/^`.+`$/.test(p)) e.append(el("code", "", p.slice(1, -1))); else e.append(p); }); return e; }
// How a careful printer sets a line: powers stand high, and in French a sign never starts a line alone. Code and formulas stay as they were written.
const HIGH = { "-": "⁻", 0: "⁰", 1: "¹", 2: "²", 3: "³", 4: "⁴", 5: "⁵", 6: "⁶", 7: "⁷", 8: "⁸", 9: "⁹" }, KEEP = new Set(["t", "id", "url", "expr", "tex", "html", "code", "links", "shape", "kind"]), RAW = new Set(["code", "grid", "row", "design", "working", "todo"]);
const nice = s => s.split(/(`[^`]*`|\$\$?[^$]*\\[^$]*\$)/).map((p, i) => { if (i % 2) return p; p = p.replace(/([\dA-Za-z)])\^\{?(-?\d{1,4})\}?(?![\d.])/g, (_, a, n) => a + [...n].map(c => HIGH[c]).join(""));
  return fr ? p.replace(/(\S)[ \u00a0\u202f]+([;?!])(?=\s|$|[»)*])/g, "$1\u202f$2").replace(/(\S)[ \u202f]+:(?=\s|$|\*)/g, "$1\u00a0:").replace(/« */g, "«\u00a0").replace(/ *»/g, "\u00a0»").replace(/(\d) +(?=[%€])/g, "$1\u202f").replace(/(\d) (?=\d{3}(?!\d))/g, "$1\u202f") : p; }).join("");
function tidy(v, key) { if (typeof v === "string") return KEEP.has(key) ? v : nice(v); if (Array.isArray(v)) return key === "links" ? v.map(l => Array.isArray(l) && l.length > 2 ? [l[0], l[1], tidy(l[2])] : l) : v.map(x => tidy(x, key === "links" ? "" : key)); if (v && typeof v === "object") return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, tidy(x, k)])); return v; }
const fmt = (v, u) => { if (v == null) return "–"; const a = Math.abs(v), loc = fr ? "fr-FR" : "en-US";
  let s = a >= 1e5 ? new Intl.NumberFormat(loc, { notation: "compact", maximumFractionDigits: 1 }).format(v) : new Intl.NumberFormat(loc, { maximumFractionDigits: a >= 100 ? 0 : a >= 1 ? 2 : 3 }).format(v);
  u = str(u); return !u ? s : /^[$£]$/.test(u) || (u === "€" && !fr) ? (v < 0 ? "-" + u + s.replace(/^[-−]/, "") : u + s) : u === "%" ? s + (fr ? "\u202f%" : "%") : /^[°×x]/.test(u) ? s + u : s + "\u202f" + u; };
function figure(b) { const f = el("figure"); if (b.title) f.append(el("h3", "", b.title)); if (b.sub) f.append(el("p", "sub", b.sub)); return f; }
function caption(f, b) { if (b.note) f.append(rich(el("figcaption"), b.note)); return f; }
function ticks(lo, hi, n) { if (lo === hi) { hi = lo + 1; } const raw = (hi - lo) / n, m = 10 ** Math.floor(Math.log10(raw)), s = [1, 2, 2.5, 5, 10].find(k => k * m >= raw) * m, out = []; for (let v = Math.floor(lo / s) * s; v < hi + s * .999 && out.length < 60; v += s) /* far from zero a step can be too small to count */ out.push(+v.toPrecision(12)); return out; }
const tip = el("div", "tip"); tip.setAttribute("role", "status"); document.body.append(tip);
function showTip(x, y, head, rows) { tip.replaceChildren(el("b", "", head)); rows.forEach(([c, n, v]) => { const r = el("div"); if (c) { const k = el("i"); k.style.background = c; r.append(k); } r.append(el("span", "", n), el("em", "", v)); tip.append(r); });
  tip.classList.add("on"); const w = tip.offsetWidth, h = tip.offsetHeight; tip.style.left = Math.max(8, Math.min(innerWidth - w - 8, x + 14)) + "px"; tip.style.top = Math.max(8, y - h - 12) + "px"; }
const hideTip = () => tip.classList.remove("on");
function legend(series) { const l = el("div", "legend"); series.forEach((s, i) => { const k = el("span"), d = el("i"); d.style.background = hue(i); k.append(d, s.name); l.append(k); }); return l; }
function dataTable(heads, rows) { const w = el("div", "scroll"), t = el("table"), h = el("tr"); heads.forEach(x => h.append(el("th", "", x))); const th = el("thead"), tb = el("tbody"); th.append(h); rows.forEach(r => { const tr = el("tr"); r.forEach((c, i) => { const td = rich(el(i ? "td" : "th"), c); if (i && /^[\s$€£+\-–−]*[\d.,\u202f\s]+/.test(str(c)) && str(c).length < 14) td.className = "n"; tr.append(td); }); tb.append(tr); }); if (heads.length > 2 && rows.some(r => str(r[0]).length > 22)) t.className = "asks"; t.append(th, tb); w.append(t); return w; }

// Drawings are made for the width they really get, so their words keep their size in a narrow window.
const sized = new ResizeObserver(es => es.forEach(e => e.target.fit()));
function fluid(make) { const p = el("div", "plot"); let W = 640; p.append(make(W));
  p.fit = () => { const w = Math.round(p.clientWidth); if (w < 80 || Math.abs(w - W) < 2) return; W = w; p.replaceChildren(make(w)); }; sized.observe(p); return p; }
const clip = (s, n) => s.length > n ? s.slice(0, n - 1) + "…" : s;
// A bar with its far end rounded. `grow` tells the reveal where the zero line is.
function bar(x, y, w, h, side, fill, zero) { const r = side ? Math.min(3, side === "x" || side === "-x" ? w : h, (side === "x" || side === "-x" ? h : w) / 2) : 0;
  const d = { x: `M${x} ${y}h${w - r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${r - w}z`, "-x": `M${x + w} ${y}h${r - w}a${r} ${r} 0 0 0 ${-r} ${r}v${h - 2 * r}a${r} ${r} 0 0 0 ${r} ${r}h${w - r}z`,
    y: `M${x} ${y + h}v${r - h}a${r} ${r} 0 0 1 ${r} ${-r}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - r}z`, "-y": `M${x} ${y}h${w}v${h - r}a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}z` }[side] || `M${x} ${y}h${w}v${h}h${-w}z`;
  const p = sv("path", { d, class: "mark", style: `fill:${fill}` }), flat = side === "x" || side === "-x"; p.style.transformOrigin = flat ? `${zero}px 0px` : `0px ${zero}px`; p.dataset.grow = flat ? "X" : "Y"; return p; }

// A unit that is a whole phrase belongs in the words above, not beside every number.
const phrase = u => str(u).trim().length > 8;
function chart(b) {
  if (phrase(b.unit)) b = { ...b, sub: b.sub || b.unit, unit: "" };
  const f = figure(b), kind = str(b.kind), series = arr(b.series).slice(0, 5).map(s => ({ name: str(s.name), y: arr(s.y).map(num) })), X = arr(b.x).map(str);
  if (!series.length || !X.length) return null;
  const all = series.flatMap(s => s.y).filter(v => v != null); if (!all.length) return null;
  const one = series.length === 1, stacked = kind === "stacked", bars = kind === "bar" || stacked, wide = kind === "hbar" || (kind === "bar" && one && (X.length > 7 || X.some(x => x.length > 14)));
  const mark = b.mark && num(b.mark.value) != null ? { v: num(b.mark.value), l: str(b.mark.label) } : null, nums = X.map(num), rising = nums.every((v, i) => v != null && (!i || v > nums[i - 1]));
  const scatter = kind === "scatter" && nums.every(v => v != null), even = (kind === "line" || kind === "area") && rising, ends = (kind === "line" || kind === "area") && !one && series.every(q => q.name.length < 23);
  if (!one && !ends) f.append(legend(series));
  // The bar the title talks about first is the story: it keeps the clay, the others step back. Of two that start alike the longer name wins, and a span of years has no single story.
  const said = ` ${str(b.title).toLowerCase()} `, named = X.map((x, i) => ({ i, n: x.trim().length, at: x.trim().length > 2 ? said.search(new RegExp(`(?<![\\p{L}\\d])${x.trim().toLowerCase().replace(/[\\^$.*+?()[\]{}|/]/g, "\\$&")}(?![\\p{L}\\d])`, "u")) : -1 })).filter(h => h.at >= 0).sort((a, z) => a.at - z.at || z.n - a.n), story = one && named.length && !(rising && named.length > 1) ? named[0].i : -1;
  const tone = (i, j) => story >= 0 && i !== story ? "var(--rest)" : hue(j), sums = X.map((_, i) => series.reduce((a, s) => a + Math.max(0, s.y[i] || 0), 0)), name = str(b.title);
  let lo = Math.min(...all, ...(mark ? [mark.v] : [])), hi = Math.max(...(stacked ? sums : all), ...(mark ? [mark.v] : [])); if ((kind !== "line" && kind !== "scatter") || (lo > 0 && lo < hi * .45)) lo = Math.min(0, lo); if (kind !== "line" && kind !== "scatter") hi = Math.max(0, hi);
  function across(W) {
    // Names stand beside their bar, or above it when there is little room.
    const over = W < 520, lw = over ? 0 : Math.min(W * .34, 14 + 6.9 * Math.max(...X.map(x => x.length))), bh = one ? 22 : 13, head = over ? 20 : 0, row = head + (bh + 2) * series.length + (one ? 14 : 16), H = row * X.length, top = Math.max(hi, 0), low = Math.min(0, lo), px = v => lw + (v - low) / ((top - low) || 1) * (W - lw - 78);
    const s = sv("svg", { viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": name });
    X.forEach((x, i) => { const y0 = i * row + head, mid = y0 + (bh + 2) * series.length / 2 - 1; s.append(sv("text", over ? { x: 0, y: y0 - 7, class: "lab" } : { x: lw - 12, y: mid, class: "lab", "text-anchor": "end", "dominant-baseline": "central" }, clip(x, Math.floor((over ? W : lw - 12) / 6.4))));
      series.forEach((q, j) => { const v = q.y[i]; if (v == null) return; const a = px(0), e = px(v), y = y0 + j * (bh + 2), p = bar(Math.min(a, e), y, Math.max(1, Math.abs(e - a)), bh, v >= 0 ? "x" : "-x", tone(i, j), a);
        p.addEventListener("pointermove", ev => showTip(ev.clientX, ev.clientY, x, [[tone(i, j), q.name, fmt(v, b.unit)]])); p.addEventListener("pointerleave", hideTip); s.append(p);
        s.append(sv("text", { x: Math.max(a, e) + 8, y: y + bh / 2, class: i === story ? "val top" : "val", "dominant-baseline": "central" }, fmt(v, b.unit))); }); });
    s.append(sv("line", { x1: px(0), x2: px(0), y1: head, y2: H - 12, class: "axis" })); return s;
  }
  function upright(W) {
    // With the value printed on each bar, a scale beside them would only say it twice.
    const bare = kind === "bar" && one && X.length <= 8 && !mark, H = Math.round(Math.max(230, Math.min(380, W * .44))), P = bare ? 30 : 16, B = 32, ts = bare ? [lo, hi] : ticks(lo, hi, 4), y0 = ts[0], y1 = ts[ts.length - 1] || (y0 < 0 ? 0 : 1), L = bare ? 0 : 12 + 6.9 * Math.max(...ts.map(t => fmt(t, b.unit).length)), R = scatter ? 24 : ends ? 18 + 6.9 * Math.max(...series.map(q => q.name.length)) : bare ? 0 : 12;
    const base = lo < 0 && bare ? 28 : 0, s = sv("svg", { viewBox: `0 0 ${W} ${H}`, role: "img", "aria-label": name }), py = v => P + (y1 - v) / ((y1 - y0) || 1) * (H - P - B - base), band = (W - L - R) / X.length;
    if (!bare) ts.forEach(t => s.append(sv("line", { x1: L, x2: W - R, y1: py(t), y2: py(t), class: t === 0 ? "axis" : "grid" }), sv("text", { x: L - 10, y: py(t), class: "tick", "text-anchor": "end", "dominant-baseline": "central" }, fmt(t, b.unit))));
    let xl = Math.min(...nums), xh = Math.max(...nums), xt = scatter ? ticks(xl, xh, W < 520 ? 3 : 5) : []; if (scatter) { xl = xt[0]; xh = xt[xt.length - 1]; }
    const span = W - L - R - 12, px = i => scatter || even ? L + 6 + (nums[i] - xl) / ((xh - xl) || 1) * span : bars ? L + band * (i + .5) : X.length === 1 ? (L + W - R) / 2 : L + 6 + i / (X.length - 1) * span;
    const under = (x, t, on) => s.append(sv("text", { x, y: H - 9, class: on ? "lab top" : bare ? "lab" : "tick", "text-anchor": "middle" }, t));
    if (scatter) xt.forEach(t => under(L + 6 + (t - xl) / ((xh - xl) || 1) * span, fmt(t, b.xunit)));
    // Points that stand unevenly name their ends first, then every other one that has room.
    else if (even && X.length > 2 && nums.some((v, i) => i > 1 && Math.abs(v - 2 * nums[i - 1] + nums[i - 2]) > (xh - xl) * .002)) { const half = i => Math.max(...[X[i]].map(t => t.length)) * 3.5 + 5, end = X.length - 1; let edge = -1e9; X.forEach((x, i) => { if (i < end && (i && px(i) - half(i) < edge || px(i) + half(i) > px(end) - half(end))) return; under(px(i), x, false); edge = px(i) + half(i); }); }
    else { const step = Math.max(1, Math.ceil(X.length * (Math.max(...X.map(x => x.length)) * 6.6 + 12) / (W - L - R))); X.forEach((x, i) => { if (i % step === 0) under(px(i), clip(x, Math.max(6, Math.floor((W - L - R) / 7))), i === story); }); }
    const cross = sv("line", { y1: P, y2: H - B, class: "cross" }); s.append(cross);
    if (bars) { X.forEach((x, i) => { const n = stacked ? 1 : series.length, bw = Math.min(n > 1 ? 34 : 96, band * (n > 1 ? .74 : .62) / n), left = px(i) - ((bw + 2) * n - 2) / 2, last = series.reduce((a, q, j) => q.y[i] ? j : a, 0); let up = 0;
        series.forEach((q, j) => { const v = q.y[i]; if (v == null) return; const from = stacked ? up : 0, a = py(from), e = py(from + v); if (stacked) up += v; const gap = stacked && from ? 2 : 0, h = Math.max(1, Math.abs(a - e) - gap), y = v >= 0 ? a - gap - h : a, x0 = left + (stacked ? 0 : j * (bw + 2));
          s.append(bar(x0, y, bw, h, stacked && j !== last ? "" : v >= 0 ? "y" : "-y", tone(i, j), py(0)));
          if (one && !stacked && X.length <= 8) s.append(sv("text", { x: px(i), y: v >= 0 ? y - 9 : y + h + (bare ? 23 : 17), class: bare ? `val large${i === story ? " top" : ""}` : "val", "text-anchor": "middle" }, fmt(v, b.unit))); }); });
      if (bare) s.append(sv("line", { x1: 0, x2: W, y1: py(0), y2: py(0), class: "axis" })); }
    else { const tail = [];
      series.forEach((q, j) => { const pts = q.y.slice(0, X.length).map((v, i) => v == null ? null : [px(i), py(v)]), ok = pts.filter(Boolean), z = ok[ok.length - 1];
        if (!scatter && ok.length > 1) { let d = "", pen = false; pts.forEach(p => { if (!p) { pen = false; return; } d += (pen ? "L" : "M") + p[0].toFixed(1) + " " + p[1].toFixed(1); pen = true; });
          if (kind === "area" && ok.length === pts.length) s.append(sv("path", { d: d + `L${z[0]} ${py(Math.max(0, y0))}L${ok[0][0]} ${py(Math.max(0, y0))}z`, style: `fill:${hue(j)}`, class: "wash" }));
          s.append(sv("path", { d, class: "line", stroke: hue(j) })); }
        (scatter ? ok : ok.slice(-1)).forEach(p => s.append(sv("circle", { cx: p[0], cy: p[1], r: 4.5, fill: hue(j), class: "dot" })));
        if (ends && z) tail.push({ y: z[1], x: z[0], n: q.name }); else if (!scatter && z) s.append(sv("text", { x: Math.min(z[0], W - R - 4), y: z[1] - 14, class: "val top", "text-anchor": "end" }, fmt(q.y.findLast(v => v != null), b.unit))); });
      tail.sort((a, z) => a.y - z.y).forEach((l, i, a) => { if (i && l.y - a[i - 1].y < 16) l.y = a[i - 1].y + 16; }); let floor = H - B; [...tail].reverse().forEach(l => { l.y = Math.min(l.y, floor); floor = l.y - 16; }); tail.forEach(l => { s.append(sv("text", { x: l.x + 11, y: l.y, class: "lab", "dominant-baseline": "central" }, l.n)); }); }
    if (mark) s.append(sv("line", { x1: L, x2: W - R, y1: py(mark.v), y2: py(mark.v), class: "ref" }), sv("text", { x: L + 6, y: py(mark.v) - 7, class: "lab halo" }, `${mark.l} ${fmt(mark.v, b.unit)}`));
    s.addEventListener("pointermove", ev => { const r = s.getBoundingClientRect(), x = (ev.clientX - r.left) / r.width * W; let best = 0; X.forEach((_, i) => { if (Math.abs(px(i) - x) < Math.abs(px(best) - x)) best = i; }); cross.setAttribute("x1", px(best)); cross.setAttribute("x2", px(best)); cross.classList.toggle("on", !bars); showTip(ev.clientX, ev.clientY, X[best], series.map((q, j) => [tone(best, j), q.name, fmt(q.y[best], b.unit)])); });
    s.addEventListener("pointerleave", () => { hideTip(); cross.classList.remove("on"); }); return s;
  }
  // In a narrow window bars lie down before a name is left out or two values touch.
  const most = (v, px, gap) => X.length * (Math.max(...v.map(t => t.length)) * px + gap), tight = W => kind === "bar" && !mark && X.length <= 8 && (most(X, 6.6, 12) > W - (one ? 0 : 60) || one && most(all.map(v => fmt(v, b.unit)), 11, 8) > W);
  f.append(fluid(W => wide || tight(W) ? across(W) : upright(W))); caption(f, b);
  const d = el("details"), su = el("summary", "", T("Show the numbers", "Voir les chiffres")); d.append(su, dataTable(["", ...series.map(q => q.name)], X.map((x, i) => [x, ...series.map(q => fmt(q.y[i], b.unit))]))); f.append(d); return f;
}

function flow(b) {
  const nodes = arr(b.nodes).slice(0, 14).map(n => ({ id: str(n.id), label: str(n.label), note: str(n.note) })), by = Object.fromEntries(nodes.map(n => [n.id, n])), links = arr(b.links).map(l => ({ a: by[str(arr(l)[0])], b: by[str(arr(l)[1])], t: str(arr(l)[2]) })).filter(l => l.a && l.b && l.a !== l.b);
  if (!nodes.length) return null; nodes.forEach(n => n.d = 0);
  for (let k = 0; k < nodes.length; k++) links.forEach(l => { if (l.b.d < l.a.d + 1 && l.a.d + 1 < nodes.length && nodes.indexOf(l.a) < nodes.indexOf(l.b)) l.b.d = l.a.d + 1; });
  const f = figure(b), layers = []; nodes.forEach(n => (layers[n.d] = layers[n.d] || []).push(n)); const rows = layers.filter(Boolean);
  f.append(fluid(W => {
  // A link that passes other rows goes round them. It takes the side where both its boxes stand free; a box between two others is left and entered through the gap between the rows. The room for these lines is kept free beside the boxes.
  const far = l => l.b.d > l.a.d + 1 || l.b.d < l.a.d - 1 || l.b.d < l.a.d && Math.abs(spot(l.a) - spot(l.b)) < .34, spot = n => { const r = layers[n.d]; return r.indexOf(n) - (r.length - 1) / 2; }, free = (n, left) => { const r = layers[n.d]; return r[left ? 0 : r.length - 1] === n; }, round = links.filter(far);
  round.forEach(l => { l.left = !(free(l.a) && free(l.b)) && free(l.a, 1) && free(l.b, 1); }); const room = k => { const n = round.filter(l => !!l.left === k).length; return n ? 14 + 18 * n : 0; }, mL = room(true), mR = room(false);
  const across = Math.max(...rows.map(r => r.length)), nw = Math.min(248, (W - mL - mR - (across - 1) * 20) / across), all = across * nw + (across - 1) * 20, mid = Math.max(mL + all / 2, Math.min(W - mR - all / 2, W / 2)), chars = Math.floor((nw - 28) / 6.7);
  const wrap = (s, n) => { const out = [""]; s.split(/[ \n\t]+/).forEach(w => { if ((out[out.length - 1] + " " + w).trim().length > n && out[out.length - 1]) out.push(""); out[out.length - 1] = (out[out.length - 1] + " " + w).trim(); }); return out; };
  const s = sv("svg", { role: "img", "aria-label": str(b.title) }), id = "a" + Math.random().toString(36).slice(2), df = sv("defs", {}), m = sv("marker", { id, viewBox: "0 0 8 8", refX: 7, refY: 4, markerWidth: 8, markerHeight: 8, orient: "auto-start-reverse", markerUnits: "userSpaceOnUse" }); m.append(sv("path", { d: "M1 1L7 4L1 7", class: "head" })); df.append(m); s.append(df);
  let y = 2; rows.forEach(r => { r.forEach(n => { n.A = wrap(n.label, chars); n.B = n.note ? wrap(n.note, Math.floor(chars * 1.08)) : []; n.h = 24 + 18 * n.A.length + 16 * n.B.length; }); const h = Math.max(...r.map(n => n.h)), total = r.length * nw + (r.length - 1) * 20; r.forEach((n, i) => { n.x = mid - total / 2 + i * (nw + 20); n.y = y; n.h = h; }); y += h + 44; });
  // A line made of straight pieces with soft corners.
  const bend = p => p.map(([x, y], i) => { if (!i) return `M${x} ${y}`; const n = p[i + 1]; if (!n) return `L${x} ${y}`; const a = p[i - 1], A = Math.hypot(x - a[0], y - a[1]) || 1, B = Math.hypot(n[0] - x, n[1] - y) || 1, q = Math.min(10, A / 2, B / 2); return `L${x - (x - a[0]) / A * q} ${y - (y - a[1]) / A * q}Q${x} ${y} ${x + (n[0] - x) / B * q} ${y + (n[1] - y) / B * q}`; }).join("");
  const words = []; let foot = 0; const lanes = [0, 0]; links.forEach(l => { const { a, b } = l, down = b.y > a.y, x1 = a.x + nw / 2, x2 = b.x + nw / 2, row = layers[a.d]; let d, tx, ty, end = false;
    if (down && b.d === a.d + 1) { const ya = a.y + a.h, yb = b.y - 3; d = `M${x1} ${ya}C${x1} ${ya + 22} ${x2} ${yb - 22} ${x2} ${yb}`; tx = (x1 + x2) / 2 + 8; ty = (ya + yb) / 2 + 4; }
    else if (a.y === b.y) { const r = x2 > x1, ya = a.y + a.h / 2; if (Math.abs(row.indexOf(a) - row.indexOf(b)) === 1) { d = `M${r ? a.x + nw : a.x} ${ya}L${r ? b.x - 3 : b.x + nw + 3} ${ya}`; tx = (x1 + x2) / 2 - 6; ty = ya - 8; } else { const y = a.y + a.h; if (row === rows.at(-1)) foot = 24; d = bend([[x1, y], [x1, y + 16], [x2, y + 16], [x2, y + 3]]); tx = (x1 + x2) / 2; ty = y + 12; } }
    else if (!far(l)) { const s1 = x2 < x1 ? a.x : a.x + nw, ya = a.y + a.h / 2, ye = b.y + b.h + 3, shut = row.some(n => n !== a && (n.x - x1) * (x2 - x1) > 0 && Math.abs(n.x - a.x) <= Math.abs(x2 - x1) + nw / 2); d = shut ? `M${x1 + 14} ${a.y}C${x1 + 14} ${a.y - 24} ${x2 + 14} ${ye + 24} ${x2 + 14} ${ye}` : `M${s1} ${ya}C${x2} ${ya} ${x2} ${ya} ${x2} ${ye}`; tx = shut ? (x1 + x2) / 2 + 20 : (s1 + 3 * x2) / 4 + 6; ty = shut ? (a.y + ye) / 2 + 4 : ya - 4; }
    else { const k = l.left ? -1 : 1, v = down ? 1 : -1, off = 16 + 18 * lanes[l.left ? 0 : 1]++, by = nodes.filter(n => n.y >= Math.min(a.y, b.y) && n.y <= Math.max(a.y, b.y)), sx = l.left ? Math.max(4, Math.min(...by.map(n => n.x)) - off) : Math.min(W - 4, Math.max(...by.map(n => n.x)) + nw + off);
      const out = free(a, l.left), inn = free(b, l.left), ga = down ? a.y + a.h : a.y, gb = down ? b.y - 3 : b.y + b.h + 3, xa = x1 + k * nw / 4, xb = x2 + k * nw / 4, ya = a.y + a.h / 2, yb = b.y + b.h / 2;
      d = bend([...(out ? [[l.left ? a.x : a.x + nw, ya], [sx, ya]] : [[xa, ga], [xa, ga + v * 13], [sx, ga + v * 13]]), ...(inn ? [[sx, yb], [l.left ? b.x - 3 : b.x + nw + 3, yb]] : [[sx, gb - v * 12], [xb, gb - v * 12], [xb, gb]])]);
      // Its words stand outside when there is room, else in the gap before the box it leads to.
      const wide = l.t.length * 6.4 + 8, fits = l.left ? sx > wide : W - sx > wide; tx = fits ? sx + k * 7 : sx - k * 7; ty = fits ? (ya + yb) / 2 + 4 : down ? b.y - (inn ? 16 : 22) : b.y + b.h + (inn ? 24 : 32); end = !!l.left === fits; }
    s.append(sv("path", { d, class: "wire", "marker-end": `url(#${id})` })); if (l.t) words.push(sv("text", { x: tx, y: ty, class: "tick halo", ...(end ? { "text-anchor": "end" } : {}) }, l.t)); });
  nodes.forEach((n, i) => { s.append(sv("rect", { x: n.x, y: n.y, width: nw, height: n.h, rx: 10, class: n.d === 0 && i === 0 ? "node first" : "node" })); let ty = n.y + (n.h - 18 * n.A.length - 16 * n.B.length) / 2 + 13; n.A.forEach(t => { s.append(sv("text", { x: n.x + nw / 2, y: ty, class: "nl", "text-anchor": "middle" }, t)); ty += 18; }); n.B.forEach(t => { s.append(sv("text", { x: n.x + nw / 2, y: ty - 1, class: "tick", "text-anchor": "middle" }, t)); ty += 16; }); });
  words.forEach(t => s.append(t)); s.setAttribute("viewBox", `0 0 ${W} ${y - 42 + foot}`); return s; })); return caption(f, b);
}

// A small calculator for the sliders. Numbers, names, + - * / ^ ( ) and a few functions. Nothing else can run.
const FN = { sin: Math.sin, cos: Math.cos, tan: Math.tan, exp: Math.exp, ln: Math.log, log: Math.log10, log2: Math.log2, sqrt: Math.sqrt, abs: Math.abs, min: Math.min, max: Math.max, round: Math.round, floor: Math.floor, tanh: Math.tanh };
function compile(src) { const k = str(src).match(/\d+\.?\d*(?:e[+-]?\d+)?|\.\d+|[A-Za-z_]\w*|[-+*/^(),]/gi) || []; let i = 0; const eat = t => k[i] === t && ++i, bad = () => { throw new Error("formula"); };
  function atom() { const t = k[i++]; if (t == null) bad(); if (t === "(") { const e = sum(); eat(")") || bad(); return e; } if (t === "-") { const e = power(); return v => -e(v); } if (/^[\d.]/.test(t)) { const n = parseFloat(t); return () => n; }
    if (!/^[A-Za-z_]/.test(t)) bad(); if (eat("(")) { const f = Object.hasOwn(FN, t.toLowerCase()) ? FN[t.toLowerCase()] : bad(), a = [sum()]; while (eat(",")) a.push(sum()); eat(")") || bad(); return v => f(...a.map(x => x(v))); }
    if (t === "pi") return () => Math.PI; if (t === "e") return v => v.has("e") ? v.get("e") : Math.E; return v => v.has(t) ? v.get(t) : NaN; }
  function power() { const a = atom(); if (eat("^")) { const b = power(); return v => a(v) ** b(v); } return a; }
  function prod() { let a = power(); for (;;) { const l = a; if (eat("*")) { const r = power(); a = v => l(v) * r(v); } else if (eat("/")) { const r = power(); a = v => l(v) / r(v); } else return a; } }
  function sum() { let a = prod(); for (;;) { const l = a; if (eat("+")) { const r = prod(); a = v => l(v) + r(v); } else if (eat("-")) { const r = prod(); a = v => l(v) - r(v); } else return a; } }
  const e = sum(); if (i < k.length) bad(); return e; }
function explore(b) {
  const f = figure(b), vars = arr(b.vars).slice(0, 4).map(v => ({ n: str(v.name), l: str(v.label || v.name), a: num(v.min) ?? 0, z: num(v.max) ?? 1, v: num(v.value) ?? 0, s: num(v.step) || "any", u: str(v.unit) })), x = b.x || {}, xa = num(x.min) ?? 0, xz = num(x.max) ?? 10; let e; try { e = compile(b.expr); } catch { return null; }
  const long = phrase(b.unit) ? str(b.unit) + ", " : ""; if (long) b = { ...b, unit: "" };
  let W = 640, H = 260; const B = 30, P = 14, s = sv("svg", { role: "img", "aria-label": str(b.title) }), big = el("p", "big"), g = sv("g", {}), at = new Map(vars.map(v => [v.n, v.v])), xn = str(x.name || "x"); s.append(g); let spot = xa + (xz - xa) * .4;
  const y = t => { const m = new Map(at); m.set(xn, t); return e(m); };
  const extremes = (() => { let lo = Infinity, hi = -Infinity; const go = i => { if (i === vars.length) { for (let k = 0; k <= 12; k++) { const v = y(xa + (xz - xa) * k / 12); if (Number.isFinite(v)) { lo = Math.min(lo, v); hi = Math.max(hi, v); } } return; } [vars[i].a, vars[i].z].forEach(v => { at.set(vars[i].n, v); go(i + 1); }); at.set(vars[i].n, vars[i].v); }; go(0); return [lo, hi]; })();
  function draw() { s.setAttribute("viewBox", `0 0 ${W} ${H}`); g.replaceChildren(); const N = 160, p = []; for (let k = 0; k <= N; k++) { const t = xa + (xz - xa) * k / N, v = y(t); if (Number.isFinite(v)) p.push([t, v]); } if (!p.length) return; let lo = Math.min(...p.map(q => q[1])), hi = Math.max(...p.map(q => q[1])); if (hi > extremes[1] * .3 && b.fixed) hi = extremes[1]; if (lo > 0) lo = 0; const ts = ticks(lo, hi, 4), a = ts[0], z = ts[ts.length - 1], L = 12 + 6.8 * Math.max(...ts.map(t => fmt(t, b.unit).length)), px = t => L + 6 + (t - xa) / (xz - xa) * (W - L - 30), py = v => P + (z - v) / (z - a) * (H - P - B);
    ts.forEach(t => g.append(sv("line", { x1: L, x2: W - 18, y1: py(t), y2: py(t), class: t === 0 ? "axis" : "grid" }), sv("text", { x: L - 8, y: py(t), class: "tick", "text-anchor": "end", "dominant-baseline": "middle" }, fmt(t, b.unit)))); ticks(xa, xz, 5).filter(t => t >= xa && t <= xz).forEach(t => g.append(sv("text", { x: px(t), y: H - 9, class: "tick", "text-anchor": "middle" }, fmt(t, x.unit))));
    g.append(sv("path", { d: "M" + p.map(q => px(q[0]).toFixed(1) + " " + py(q[1]).toFixed(1)).join("L"), class: "line", stroke: hue(0) })); const v = y(spot); if (Number.isFinite(v)) { g.append(sv("line", { x1: px(spot), x2: px(spot), y1: P, y2: H - B, class: "cross on" }), sv("circle", { cx: px(spot), cy: py(v), r: 5, fill: hue(0), class: "dot" })); }
    big.replaceChildren(el("b", "", fmt(v, b.unit)), " " + long + T("at", "à") + ` ${str(x.label || xn)} ${fmt(spot, x.unit)}`); s._x = px; s._L = L; }
  s.addEventListener("pointermove", ev => { const r = s.getBoundingClientRect(), t = ((ev.clientX - r.left) / r.width * W - s._L - 6) / (W - s._L - 30); spot = xa + Math.max(0, Math.min(1, t)) * (xz - xa); draw(); });
  const box = fluid(w => { W = w; H = Math.round(Math.max(220, Math.min(360, w * .42))); draw(); return s; }), ctl = el("div", "ctl"); vars.forEach(v => { const l = el("label"), h = el("span", "", v.l), o = el("output", "", fmt(v.v, v.u)), i = el("input"); i.type = "range"; i.min = v.a; i.max = v.z; i.step = v.s; i.value = v.v; h.append(o); i.addEventListener("input", () => { at.set(v.n, +i.value); o.textContent = fmt(+i.value, v.u); draw(); }); l.append(h, i); ctl.append(l); }); f.append(big, box, ctl); return caption(f, b);
}

// 3D. Simple solids, a camera you can turn, and names that follow them.
const M4 = { mul: (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k]; return o; }, move: (x, y, z) => new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]), size: (x, y, z) => new Float32Array([x, 0, 0, 0, 0, y, 0, 0, 0, 0, z, 0, 0, 0, 0, 1]), rx: a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([1, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, 0, 0, 0, 1]); }, ry: a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]); }, rz: a => { const c = Math.cos(a), s = Math.sin(a); return new Float32Array([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]); }, lens: (f, a, n, z) => { const t = 1 / Math.tan(f / 2); return new Float32Array([t / a, 0, 0, 0, 0, t, 0, 0, 0, 0, (z + n) / (n - z), -1, 0, 0, 2 * z * n / (n - z), 0]); } };
function grid(U, V, f) { const p = [], n = [], P = (i, j) => f(i / U, j / V); for (let i = 0; i < U; i++) for (let j = 0; j < V; j++) [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]].forEach(([a, b]) => { const q = P(i + a, j + b); p.push(...q[0]); n.push(...q[1]); }); return { p, n }; }
const TAU = Math.PI * 2, join = (...m) => ({ p: m.flatMap(x => x.p), n: m.flatMap(x => x.n) }), disc = (y, s, r = 1) => grid(72, 1, (u, v) => [[Math.cos(u * TAU) * v * r, y, Math.sin(u * TAU) * v * r], [0, s, 0]]);
const SHAPES = { sphere: () => grid(40, 24, (u, v) => { const a = u * TAU, b = v * Math.PI, q = [Math.sin(b) * Math.cos(a), Math.cos(b), Math.sin(b) * Math.sin(a)]; return [q, q]; }),
  box: () => join(...[[0, 1], [0, -1], [1, 1], [1, -1], [2, 1], [2, -1]].map(([k, s]) => grid(1, 1, (u, v) => { const q = [0, 0, 0], n = [0, 0, 0]; q[k] = s / 2; n[k] = s; q[(k + 1) % 3] = u - .5; q[(k + 2) % 3] = v - .5; return [q, n]; }))),
  cylinder: () => join(grid(72, 1, (u, v) => { const c = Math.cos(u * TAU), s = Math.sin(u * TAU); return [[c, v - .5, s], [c, 0, s]]; }), disc(.5, 1), disc(-.5, -1)),
  cone: () => join(grid(72, 1, (u, v) => { const c = Math.cos(u * TAU), s = Math.sin(u * TAU); return [[c * (1 - v), v - .5, s * (1 - v)], [c * .8, .6, s * .8]]; }), disc(-.5, -1)),
  torus: k => grid(56, 20, (u, v) => { const a = u * TAU, b = v * TAU, r = k; return [[Math.cos(a) * (1 + r * Math.cos(b)), r * Math.sin(b), Math.sin(a) * (1 + r * Math.cos(b))], [Math.cos(a) * Math.cos(b), Math.sin(b), Math.sin(a) * Math.cos(b)]]; }) };
// Shapes that real things need. `lathe`: a profile turned round the upright axis, which can be cut open; `plate`: a flat outline with a thickness; `sweep`: one skin along a line. Each gives points, normals, and the way every point moves for the outline.
const pairs = (v, most) => arr(v).slice(0, most).map(q => arr(q).map(num)).filter(q => q.length > 1 && q[0] != null && q[1] != null && Math.abs(q[0]) < 1e4 && Math.abs(q[1]) < 1e4).filter((q, i, a) => !i || Math.hypot(q[0] - a[i - 1][0], q[1] - a[i - 1][1]) > 1e-6);
function curve(p, closed, cut) { const n = p.length, at = i => closed ? p[(i + n) % n] : p[Math.max(0, Math.min(n - 1, i))], q = [], gaps = closed ? n : n - 1;
  for (let i = 0; i < gaps; i++) for (let k = 0; k < cut; k++) { const t = k / cut, [a, b, c, d] = [at(i - 1), at(i), at(i + 1), at(i + 2)]; q.push(b.map((_, j) => .5 * (2 * b[j] + (c[j] - a[j]) * t + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t * t * t))); }
  if (!closed) q.push(at(gaps)); return q; }
const area = p => p.reduce((s, a, i) => { const b = p[(i + 1) % p.length]; return s + a[0] * b[1] - b[0] * a[1]; }, 0) / 2;
// A closed outline, taken against the clock, cut into triangles.
function ears(p) { const left = p.map((_, i) => i), out = [], turn = (a, b, c) => (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
  for (let guard = 0; left.length > 2 && guard < 4000; guard++) { const n = left.length; let i = 0, found = false; for (; i < n; i++) { const [x, y, z] = [left[(i + n - 1) % n], left[i], left[(i + 1) % n]], [a, b, c] = [p[x], p[y], p[z]]; if (turn(a, b, c) <= 1e-12) continue; if (left.some(k => k !== x && k !== y && k !== z && turn(a, b, p[k]) > 1e-12 && turn(b, c, p[k]) > 1e-12 && turn(c, a, p[k]) > 1e-12)) continue; out.push([x, y, z]); found = true; break; }
    left.splice(found ? i : 0, 1); }
  return out; }
// The normals of an outline: soft where it bends a little, sharp at a corner. `both` is the mean of the two sides, for the ink line.
function sides(p, smooth) { const n = p.length, N = p.map((a, i) => { const b = p[(i + 1) % n], x = b[1] - a[1], y = a[0] - b[0], L = Math.hypot(x, y) || 1; return [x / L, y / L]; }), mean = (a, b) => { const x = a[0] + b[0], y = a[1] + b[1], L = Math.hypot(x, y); return L < 1e-6 ? a : [x / L, y / L]; };
  return p.map((a, i) => { const m = N[(i + n - 1) % n], o = N[i], z = N[(i + 1) % n], soft = (u, v) => smooth || u[0] * v[0] + u[1] * v[1] > .8; return { a, b: p[(i + 1) % n], na: soft(m, o) ? mean(m, o) : o, nb: soft(o, z) ? mean(o, z) : o, ea: mean(m, o), eb: mean(o, z) }; }); }
const SOLID = {
  lathe({ line, open, smooth }) { const p = [], n = [], e = [], U = Math.max(8, Math.round(72 * (1 - open / 360))), from = (90 + open / 2) / 360 * TAU, turn = (360 - open) / 360 * TAU, at = (r, y, a) => [r * Math.cos(a), y, r * Math.sin(a)], put = (q, m, x) => { p.push(...q); n.push(...m); e.push(...x); };
    sides(line, smooth).forEach(s => { if (s.a[0] < 1e-6 && s.b[0] < 1e-6) return; for (let i = 0; i < U; i++) { const a = from + turn * i / U, z = from + turn * (i + 1) / U; [[s.a, s.na, s.ea, a], [s.b, s.nb, s.eb, a], [s.b, s.nb, s.eb, z], [s.a, s.na, s.ea, a], [s.b, s.nb, s.eb, z], [s.a, s.na, s.ea, z]].forEach(([q, m, x, t]) => put(at(q[0], q[1], t), at(m[0], m[1], t), at(q[0] < 1e-6 ? 0 : x[0], x[1], t))); } });
    if (open) { const E = sides(line, true).map(s => s.ea); [[from, 1], [from + turn, -1]].forEach(([a, k]) => { const m = [k * Math.sin(a), 0, -k * Math.cos(a)]; ears(line).forEach(t => t.forEach(i => put(at(line[i][0], line[i][1], a), m, at(E[i][0], E[i][1], a).map((v, j) => v + m[j] * .4)))); }); }
    return { p, n, e }; },
  plate({ line, h, smooth }) { const p = [], n = [], e = [], put = (q, z, m, x) => { p.push(q[0], q[1], z); n.push(...m); e.push(x[0], x[1], Math.sign(z)); }, k = h / 2, S = sides(line, smooth);
    S.forEach(s => [[s.a, -k, s.na, s.ea], [s.b, -k, s.nb, s.eb], [s.b, k, s.nb, s.eb], [s.a, -k, s.na, s.ea], [s.b, k, s.nb, s.eb], [s.a, k, s.na, s.ea]].forEach(([q, z, m, x]) => put(q, z, [m[0], m[1], 0], x))); ears(line).forEach(t => [k, -k].forEach(z => t.forEach(i => put(line[i], z, [0, 0, Math.sign(z)], S[i].ea)))); return { p, n, e }; },
  sweep({ line, r, r2, closed }) { const p = [], n = [], e = [], K = 16, L = line.length, unit = v => { const l = Math.hypot(...v) || 1; return v.map(x => x / l); }, cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]], dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    const way = line.map((_, i) => { const a = line[closed ? (i + L - 1) % L : Math.max(0, i - 1)], b = line[closed ? (i + 1) % L : Math.min(L - 1, i + 1)]; return unit(b.map((v, j) => v - a[j])); }); let u = unit(cross(way[0], Math.abs(way[0][1]) < .9 ? [0, 1, 0] : [1, 0, 0]));
    const rings = line.map((c, i) => { const d = way[i], k = dot(u, d); u = unit(u.map((v, j) => v - k * d[j])); const w = cross(d, u), R = r + (r2 - r) * i / Math.max(1, L - 1); return Array.from({ length: K + 1 }, (_, m) => { const a = m / K * TAU, x = Math.cos(a), y = Math.sin(a), q = u.map((v, j) => v * x + w[j] * y); return [c.map((v, j) => v + q[j] * R), q]; }); });
    const put = ([q, m]) => { p.push(...q); n.push(...m); e.push(...m); }, end = (i, k) => { const m = way[i].map(v => v * k); for (let j = 0; j < K; j++) [[line[i], m], rings[i][j], rings[i][j + 1]].forEach(([q, x]) => { p.push(...q); n.push(...m); e.push(...x); }); };
    if (!closed) end(0, -1); for (let i = 0; i < (closed ? L : L - 1); i++) for (let j = 0; j < K; j++) { const a = rings[i], b = rings[(i + 1) % L]; [a[j], b[j], b[j + 1], a[j], b[j + 1], a[j + 1]].forEach(put); } if (!closed) end(L - 1, 1); return { p, n, e }; } };
// The outline of a turned shape is always closed: along the axis, or back to its first point when it describes a ring.
function turned(q, open, smooth, extra) { let p = pairs(q, 48).map(([r, y]) => [Math.max(0, r), y]); if (p.length < 2) return null; if (smooth) p = curve(p, false, 5).map(([r, y]) => [Math.max(0, r), y]); const a = p[0], z = p.at(-1), ys = p.map(v => v[1]), ring = a[0] > 1e-6 && z[0] > 1e-6 && p.length > 3 && Math.abs(a[1] - z[1]) < .25 * (Math.max(...ys) - Math.min(...ys)); if (Math.hypot(a[0] - z[0], a[1] - z[1]) < 1e-6) p.pop(); else if (!ring) { if (z[0] > 1e-6) p.push([0, z[1]]); if (a[0] > 1e-6) p.unshift([0, a[1]]); }
  if (p.length < 3 || Math.abs(area(p)) < 1e-9) return null; if (area(p) < 0) p.reverse(); return { shape: "lathe", geo: { line: p, open: Math.max(0, Math.min(300, num(open) || 0)), smooth: false }, ...extra }; }
const vec = (v, d) => { v = arr(v).map(num); return d.map((x, i) => v[i] ?? x); }, rgb = h => { h = h.replace("#", ""); return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16) / 255); };
function between(a, b, r) { const d = b.map((v, i) => v - a[i]), L = Math.hypot(...d) || 1e-6, yaw = Math.atan2(d[0], d[2]), pitch = Math.acos(Math.max(-1, Math.min(1, d[1] / L))); return [M4.move(...a.map((v, i) => (v + b[i]) / 2)), M4.ry(yaw), M4.rx(pitch), M4.size(r, L, r)].reduce(M4.mul); }
// Short forms: a smooth line through points, an arrow, and copies round an axis. All become plain solids.
function expand(o) {
  if (!o || typeof o !== "object") return [];
  let out = [o];
  if (o.shape === "arrow" && o.from && o.to) { const a = vec(o.from, [0, 0, 0]), z = vec(o.to, [0, 1, 0]), r = num(o.r) ?? .05, L = Math.hypot(...z.map((v, i) => v - a[i])) || 1e-6, k = Math.max(.4, 1 - r * 7 / L), m = a.map((v, i) => v + (z[i] - v) * k); out = [{ ...o, shape: "tube", r, to: m }, { ...o, shape: "cone", r: r * 2.6, from: m, label: null }]; }
  if (o.shape === "path") {
    const h = o.helix && typeof o.helix === "object" ? o.helix : null, r = Math.max(.001, num(o.r) ?? .05), r2 = Math.max(.001, num(o.r2) ?? r); let line;
    // A coil climbs the way a screw does, and the strands of DNA.
    if (h) { const R = num(h.r) ?? .5, H = num(h.h) ?? 2, N = Math.max(.1, Math.min(40, Math.abs(num(h.turns) ?? 2))), f = (num(h.phase) || 0) * TAU / 360, n = Math.min(480, Math.ceil(N * 24)); line = Array.from({ length: n + 1 }, (_, i) => { const a = f + i / n * N * TAU; return [Math.cos(a) * R, i / n * H, -Math.sin(a) * R]; }); }
    else { const p = arr(o.points).slice(0, 60).map(q => vec(q, [0, 0, 0])); if (p.length < 2) return []; line = curve(p, !!o.closed, p.length > 20 ? 4 : 8); }
    out = [{ ...o, shape: "sweep", geo: { line, r, r2, closed: !!o.closed && !h }, from: null, to: null }];
    if (o.arrow) { const z = line.at(-1), y = line.at(-2), L = Math.hypot(...z.map((v, i) => v - y[i])) || 1e-6; out.push({ ...o, shape: "cone", r: r2 * 2.6, at: null, from: z, to: z.map((v, i) => v + (v - y[i]) / L * r2 * 7), label: null }); }
  }
  const cut = num(o.open) > 0, R = num(o.r) ?? .5, H = num(o.h) ?? 1, inn = Math.max(0, num(o.inner) ?? 0), wall = q => { const t = turned(q, o.open, o.smooth); return t ? [{ ...o, ...t }] : []; };
  if (o.shape === "lathe") out = wall(o.profile);
  else if (o.shape === "plate") { let p = pairs(o.outline, 80); if (o.smooth && p.length > 2) p = curve(p, true, 5); if (p.length < 3 || Math.abs(area(p)) < 1e-9) return []; if (area(p) < 0) p.reverse(); out = [{ ...o, geo: { line: p, h: Math.max(.002, num(o.h) ?? .2), smooth: !!o.smooth } }]; }
  else if (o.shape === "box" && num(o.round) > 0) { const [w, h, d] = vec(o.size, [R * 2, R * 2, R * 2]), q = Math.min(num(o.round), w / 2, h / 2); out = [{ ...o, shape: "plate", geo: { line: [[1, -1, -90], [1, 1, 0], [-1, 1, 90], [-1, -1, 180]].flatMap(([x, y, a]) => [0, 1, 2, 3, 4, 5, 6].map(k => { const t = (a + k * 15) * TAU / 360; return [x * (w / 2 - q) + Math.cos(t) * q, y * (h / 2 - q) + Math.sin(t) * q]; })), h: d, smooth: false } }]; }
  else if (!o.from && (o.shape === "cylinder" || o.shape === "cone") && (cut || inn || num(o.r2) != null)) { const T2 = num(o.r2) ?? (o.shape === "cone" ? 0 : R), k = Math.min(1, inn / R); out = wall(inn ? [[inn, -H / 2], [R, -H / 2], [T2, H / 2], [T2 * k, H / 2]] : [[0, -H / 2], [R, -H / 2], [T2, H / 2], [0, H / 2]]); }
  else if (o.shape === "sphere" && (cut || inn)) { const k = Math.min(.98, inn / R), half = (q, up) => Array.from({ length: 25 }, (_, i) => { const a = (up ? i : 24 - i) / 24 * Math.PI - Math.PI / 2; return [Math.abs(Math.cos(a)) < 1e-6 ? 0 : Math.cos(a) * q, Math.sin(a) * q]; }), t = turned(half(1, true).concat(inn ? half(k, false) : []), o.open); out = t ? [{ ...o, ...t, scale: o.size ? vec(o.size, [R, R, R]) : [R, R, R] }] : []; }
  const c = out.length && o.copies && Math.max(1, Math.min(60, Math.round(num(o.copies.n) || 1)));
  if (!c) return out; const ax = Math.max(0, ["x", "y", "z"].indexOf(o.copies.axis ?? "y")), spin = M4["r" + "xyz"[ax]], step = o.copies.step ? vec(o.copies.step, [0, 0, 0]) : [0, 0, 0], turn = num(o.copies.angle) != null ? num(o.copies.angle) * TAU / 360 : o.copies.step ? 0 : TAU / c; step[ax] += num(o.copies.rise) || 0;
  return Array.from({ length: c }, (_, i) => out.map(x => ({ ...x, pre: M4.mul(M4.move(...step.map(v => v * i)), spin(i * turn)), label: i ? null : x.label }))).flat();
}
const canvases = new Set();
// How a model is painted: warm light from above, cool light from below, an ink line round every solid, and a soft shadow on the ground.
const PAINT = { v: `attribute vec3 p,n,e;uniform mat4 m,v,l;uniform vec3 x;varying vec3 N,E;varying float y;
void main(){vec4 q=m*vec4(p,1.);y=q.y;mat3 k=mat3(m[0].xyz,m[1].xyz,m[2].xyz),t=mat3(v[0].xyz,v[1].xyz,v[2].xyz);vec3 z=vec3(dot(k[0],k[0]),dot(k[1],k[1]),dot(k[2],k[2]))+1e-9;N=t*(k*(n/z));vec4 w=v*q;E=-w.xyz;gl_Position=l*w;
if(x.z>0.){vec3 d=t*(k*(e/sqrt(z)));vec4 a=l*(w+vec4(d*.004*length(w.xyz),0.));vec2 g=(a.xy/a.w-gl_Position.xy/gl_Position.w)/x.xy;gl_Position.xy+=g/max(length(g),1e-5)*x.z*x.xy*gl_Position.w;gl_Position.z+=.0006*gl_Position.w;}}`,
  f: `precision highp float;varying vec3 N,E;varying float y;uniform vec4 c;uniform vec2 g;uniform float mode,glow;
void main(){if(mode==3.){gl_FragColor=c;return;}if(mode==4.){float a=c.a*exp(-max(y-g.x,0.)*2.2/g.y);gl_FragColor=vec4(0.,0.,0.,a);return;}
vec3 n=normalize(N),e=normalize(E);float s=dot(n,e);if(mode==1.&&s>0.)discard;if(mode>0.){gl_FragColor=vec4(c.rgb*c.a,c.a);return;}
if(s<0.)n=-n;float d=dot(n,normalize(vec3(-.45,.8,.55)))*.5+.5,k=smoothstep(.12,.92,d);vec3 o=c.rgb*mix(vec3(.60,.62,.68),vec3(1.06,1.03,.99),k);o*=mix(.84,1.,smoothstep(0.,.4,(y-g.x)/g.y));o=mix(o,c.rgb*1.06,glow);gl_FragColor=vec4(o*c.a,c.a);}`,
  qv: `attribute vec2 p;uniform mat4 l;uniform vec4 g;uniform float sheet;varying vec2 u;void main(){u=p*.5+.5;gl_Position=sheet>0.?vec4(p,0.,1.):l*vec4(g.x+p.x*g.w,g.y,g.z+p.y*g.w,1.);}`,
  qf: `precision mediump float;varying vec2 u;uniform sampler2D t;uniform vec2 d;uniform vec4 c;void main(){if(c.a>0.){float a=texture2D(t,u).a*c.a;gl_FragColor=vec4(c.rgb*a,a);return;}vec4 s=texture2D(t,u)*.227;s+=(texture2D(t,u+d)+texture2D(t,u-d))*.1946;s+=(texture2D(t,u+d*2.)+texture2D(t,u-d*2.))*.1216;s+=(texture2D(t,u+d*3.)+texture2D(t,u-d*3.))*.054;s+=(texture2D(t,u+d*4.)+texture2D(t,u-d*4.))*.0162;gl_FragColor=s;}` };
// Turning by the clock, not by the frame: the same angle on every screen. After a drag the model glides to rest.
const TURN = .16, GLIDE = .34, SWAY = .5, tilt = a => Math.max(-1.5, Math.min(1.5, a));
function coast(s, dt) { const k = Math.exp(-dt / GLIDE); if (s.auto && s.cut) { s.ph += dt * TURN / SWAY; s.yaw += (s.front + SWAY * Math.sin(s.ph) - s.yaw) * (1 - Math.exp(-dt / .5)); } s.yaw += (s.auto && !s.cut ? TURN * dt : 0) + s.vy * GLIDE * (1 - k); s.pitch = tilt(s.pitch + s.vp * GLIDE * (1 - k)); s.vy *= k; s.vp *= k; }

// A model can be built while it is still being described: `push` adds parts, `close` completes it.
function scene(b) {
  const f = figure(b), wrap = el("div", "scene"), cv = el("canvas"), gl = cv.getContext("webgl", { antialias: true, alpha: true, stencil: true, preserveDrawingBuffer: true }); if (!gl || !arr(b.objects).length) return null;
  canvases.add(gl); cv.tabIndex = 0; cv.setAttribute("role", "img"); cv.setAttribute("aria-label", `${str(b.title)}. ${T("Drag or use the arrow keys to turn, plus and minus to zoom.", "Glissez ou utilisez les flèches pour tourner, plus et moins pour zoomer.")}`);
  const wires = sv("svg", { class: "wires", "aria-hidden": "true" }); wrap.append(cv, wires); f.append(wrap); f.classList.add("model");
  const D = Math.PI / 180, cam = vec(b.camera, [25, 20]), home = { yaw: cam[0] * D, pitch: tilt(cam[1] * D), vy: 0, vp: 0, auto: b.turn !== false, cut: false, ph: 0, front: Math.max(-.6, Math.min(.6, cam[0] * D)) }, eye = { ...home }, obs = [], parts = [], hull = [];
  let size = [], zoom = 1, near = 1, T0 = 0, t0 = performance.now(), live = true, taken = 0, focus = null, pinned = null, held = null, last = "", stale = true, W = 0, H = 0, onscreen = true, printing = false, queued = false, rested = still;
  const hint = el("p", "hint", T("Drag to turn, pinch to zoom", "Glissez pour tourner, pincez pour zoomer"));

  // The two painters and the two small sheets they work on: one for the shadow, one that says which part is where.
  const build = (vs, fs, names) => { const p = gl.createProgram(), sh = (t, s) => { const o = gl.createShader(t); gl.shaderSource(o, s); gl.compileShader(o); if (!gl.getShaderParameter(o, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(o)); gl.attachShader(p, o); }; sh(gl.VERTEX_SHADER, vs); sh(gl.FRAGMENT_SHADER, fs); ["p", "n", "e"].forEach((a, i) => gl.bindAttribLocation(p, i, a)); gl.linkProgram(p); return { p, ...Object.fromEntries(names.map(n => [n, gl.getUniformLocation(p, n)])) }; };
  const S = build(PAINT.v, PAINT.f, ["m", "v", "l", "x", "c", "g", "mode", "glow"]), Q = build(PAINT.qv, PAINT.qf, ["l", "g", "sheet", "t", "d", "c"]), cache = new Map();
  const buffer = d => { const x = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, x); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(d), gl.STATIC_DRAW); return x; }, square = buffer([-1, -1, 1, -1, 1, 1, -1, -1, 1, 1, -1, 1]);
  // `e` is the way each point moves when the solid is made a little larger for its outline.
  const mesh = o => { let g = cache.get(o.key); if (!g) { const m = o.geo ? SOLID[o.shape](o.geo) : SHAPES[o.shape](o.k), out = m.e || (o.shape === "box" ? m.p.map(v => v * 2) : o.shape === "cylinder" || o.shape === "cone" ? m.p.map((v, i) => i % 3 === 1 ? v * 2 : v) : m.n); cache.set(o.key, g = { p: buffer(m.p), n: buffer(m.n), e: buffer(out), c: m.p.length / 3 }); } return g; };
  const film = (w, h, depth) => { const t = gl.createTexture(), fb = gl.createFramebuffer(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null); [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T].forEach(k => gl.texParameteri(gl.TEXTURE_2D, k, gl.CLAMP_TO_EDGE)); [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER].forEach(k => gl.texParameteri(gl.TEXTURE_2D, k, gl.LINEAR));
    gl.bindFramebuffer(gl.FRAMEBUFFER, fb); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); if (depth) { const r = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, r); gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT16, w, h); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, r); } gl.bindFramebuffer(gl.FRAMEBUFFER, null); return { t, fb, w, h }; };
  const dark = [film(256, 256), film(256, 256)], map = film(240, 150, true), seenAt = new Uint8Array(map.w * map.h * 4), depth = new Float32Array(map.w * map.h);
  // Colours follow the theme, so they are read again when the paper changes.
  let paper = ""; const tones = new Map(), tone = n => tones.get(n) || (tones.set(n, rgb(css(n))), tones.get(n));
  const colour = c => tone(["black", "white", "ink"].includes(c) ? "--" + c : c === "muted" ? "--stone" : c === "line" ? "--edge" : `--c${Math.max(1, Math.min(5, parseInt(c) || 1))}`);

  const make = o => { const shape = o.geo ? o.shape : Object.hasOwn(SHAPES, o.shape) ? o.shape : o.shape === "tube" || o.shape === "line" ? "cylinder" : "sphere", r = num(o.r) ?? .5, h = num(o.h) ?? 1, sz = o.geo ? o.scale || [1, 1, 1] : shape === "box" ? vec(o.size, [r * 2, r * 2, r * 2]) : o.size ? vec(o.size, [r, r, r]) : shape === "cylinder" || shape === "cone" ? [r, h, r] : [r, r, r];
    const k = shape === "torus" ? Math.max(.01, Math.min(.6, (num(o.tube) ?? r * .2) / r)) : 0, g = o.geo, pts = g?.line, heart = !g ? [0, 0, 0] : shape === "sweep" ? pts[pts.length >> 1] : shape === "lathe" ? [0, (Math.min(...pts.map(p => p[1])) + Math.max(...pts.map(p => p[1]))) / 2, 0] : [...[0, 1].map(i => pts.reduce((a, p) => a + p[i], 0) / pts.length), 0];
    return { shape, geo: g, key: g ? shape + JSON.stringify(g) : shape + k, heart, pre: o.pre, k, at: vec(o.at, [0, 0, 0]), sz, rot: vec(o.rot, [0, 0, 0]).map(x => x * D), spin: (num(o.spin) || 0) * D, from: !g && o.from && vec(o.from, [0, 0, 0]), to: !g && o.to && vec(o.to, [0, 1, 0]), r, c: o.color, a: Math.max(.08, Math.min(1, num(o.alpha) ?? 1)), g: o.glow ? 1 : 0, orbit: o.orbit && { r: num(o.orbit.r) ?? 2, s: (num(o.orbit.speed) ?? 20) * D, t: (num(o.orbit.tilt) || 0) * D, p: (num(o.orbit.phase) || 0) * D } }; };
  const place = (o, t) => { const q = o.orbit; if (!q) return o.at; const a = q.p + q.s * t, x = Math.cos(a) * q.r; return [o.at[0] + x * Math.cos(q.t), o.at[1] + x * Math.sin(q.t), o.at[2] + Math.sin(a) * q.r]; };
  const stand = (o, at, turn) => { const m = o.from && o.to ? between(o.from, o.to, o.r) : [M4.move(...at), M4.ry(o.rot[1] + turn), M4.rx(o.rot[0]), M4.rz(o.rot[2]), M4.size(...o.sz)].reduce(M4.mul); return o.pre ? M4.mul(o.pre, m) : m; };
  const ring = (r, ys) => ys.flatMap(y => [0, 1, 2, 3, 4, 5, 6, 7].map(i => [Math.cos(i * TAU / 8) * r, y, Math.sin(i * TAU / 8) * r]));
  // The points that decide how much room a solid takes: its farthest ones in every direction.
  const outer = (p, k) => [...new Set(Array.from({ length: k }, (_, i) => { const x = Math.cos(i * TAU / k), y = Math.sin(i * TAU / k); return p.reduce((a, q) => q[0] * x + q[1] * y > a[0] * x + a[1] * y ? q : a); }))];
  const bounds = o => o.shape === "lathe" ? outer(o.geo.line, 12).flatMap(q => ring(q[0], [q[1]])) : o.shape === "plate" ? outer(o.geo.line, 12).flatMap(q => [-1, 1].map(k => [...q, k * o.geo.h / 2])) : o.geo.line.filter((_, i, a) => i === a.length - 1 || i % Math.max(1, Math.ceil(a.length / 24)) === 0).flatMap(q => { const r = Math.max(o.geo.r, o.geo.r2); return [[r, 0, 0], [-r, 0, 0], [0, r, 0], [0, -r, 0], [0, 0, r], [0, 0, -r]].map(d => q.map((v, i) => v + d[i])); });
  const edge = o => { const m = stand(o, o.at, 0), pts = o.geo ? bounds(o) : o.shape === "sphere" ? [...ring(1, [0]), ...ring(.7, [-.7, .7]), [0, 1, 0], [0, -1, 0]] : o.shape === "torus" ? ring(1 + o.k, [-o.k, o.k]) : o.shape === "box" ? [-.5, .5].flatMap(x => [-.5, .5].flatMap(y => [-.5, .5].map(z => [x, y, z]))) : ring(1, [-.5, .5]), out = pts.map(p => [0, 1, 2].map(r => m[r] * p[0] + m[4 + r] * p[1] + m[8 + r] * p[2] + m[12 + r])); return o.orbit ? ring(o.orbit.r, [0]).flatMap(c => out.map(p => [p[0] + c[0] * Math.cos(o.orbit.t), p[1] + c[0] * Math.sin(o.orbit.t), p[2] + c[2]])) : out; };
  let mid = null, aim = [0, 0, 0], box = null, dist = 0, far = 0, reach = 1; const measure = () => { box = [0, 1, 2].map(i => hull.reduce((a, p) => [Math.min(a[0], p[i]), Math.max(a[1], p[i])], [1e9, -1e9])); aim = box.map(([a, z]) => (a + z) / 2); reach = hull.reduce((a, p) => Math.max(a, Math.hypot(p[0] - aim[0], p[2] - aim[2])), .1); };
  // The nearest distance from which the whole model stays in view while it turns, with room at the sides for its names, and how far to raise it so that it stands in the middle.
  let raise = 0, lift = 0, tall = 0;
  function fit() { const tn = Math.tan(.31), c = Math.cos(eye.pitch), s = Math.sin(eye.pitch), side = parts.some(p => p.tag) ? Math.max(.4, 1 - 2 * (Math.min(W * .27, Math.max(...parts.map(p => p.tag ? p.tag.offsetWidth : 0))) + 14) / W) : .88, P = [];
    for (let k = 0; k < 12; k++) { const cy = Math.cos(k * TAU / 12), sy = Math.sin(k * TAU / 12); hull.forEach(p => { const x = p[0] - aim[0], y = p[1] - aim[1], z = p[2] - aim[2], Z = -sy * x + cy * z; P.push([Math.abs(cy * x + sy * z), c * y - s * Z, s * y + c * Z]); }); }
    const flat = P.reduce((d, p) => Math.max(d, p[0] / (tn * W / H * side) + p[2]), .1), deep = P.reduce((a, p) => Math.max(a, p[2]), 0) * 1.05 + .01; let d = Math.max(flat, deep), up, down;
    for (let k = 0; k < 8; k++) { up = -1e9; down = 1e9; P.forEach(p => { const v = p[1] / Math.max(.01, d - p[2]); up = Math.max(up, v); down = Math.min(down, v); }); d = Math.max(flat, deep, d * (up - down) / 2 / (tn * .86)); }
    raise = (up + down) / 2 / tn; tall = (up - down) / 2 / (tn * .86); return d; }
  // New parts grow into place one after another, and the view glides back to hold them all.
  function push(list, slow) { const fresh = arr(list).slice(0, Math.max(0, 300 - taken)); taken += arr(list).length; const gap = slow ? Math.min(.09, 1.6 / Math.max(1, fresh.length)) : .05;
    fresh.forEach((q, i) => { const all = expand(q).slice(0, Math.max(0, 700 - obs.length)); if (!all.length) return; const part = { obs: [], fade: 0, show: 0, side: 0 }; parts.push(part);
      all.forEach((x, k) => { const o = make(x); o.born = still ? -9 : T0 + i * gap + Math.min(.5, k * .025); o.part = part; part.obs.push(o); obs.push(o); hull.push(...edge(o)); if (o.geo?.open && !eye.cut) { eye.cut = home.cut = true; home.yaw = home.front; if (still || !W) eye.yaw = home.front; } }); if (str(q.label)) name(part, str(q.label)); });
    measure(); mid = mid || aim.slice(); stale = true; last = ""; if (W) far = fit(); }
  const grown = o => { const x = Math.max(0, Math.min(1, (T0 - o.born) / .5)); return still ? 1 : 1 - (1 - x) ** 3; };

  // A name is a button. Pointing at it, or reaching it with the keyboard, leaves its part and fades the rest. A click keeps it so.
  function name(p, label) { const t = p.tag = el("button", "tag", label); t.type = "button"; t.setAttribute("aria-pressed", "false"); const back = () => { focus = pinned; };
    t.addEventListener("pointerenter", () => { focus = p; }); t.addEventListener("focus", () => { if (t.matches(":focus-visible")) focus = p; }); t.addEventListener("pointerleave", back); t.addEventListener("blur", back);
    t.addEventListener("click", () => { pinned = focus = pinned === p ? null : p; parts.forEach(q => q.tag?.setAttribute("aria-pressed", String(q === pinned))); });
    p.halo = sv("path", { class: "lead under" }); p.line = sv("path", { class: "lead" }); p.dot = sv("circle", { r: 3, class: "end" }); wires.append(p.halo, p.line, p.dot); wrap.append(t);
    hint.textContent = T("Drag to turn, pinch to zoom, point at a name to see its part", "Glissez pour tourner, pincez pour zoomer, pointez un nom pour voir sa pièce"); }

  const solidOn = (V, L) => { gl.useProgram(S.p); [0, 1, 2].forEach(i => gl.enableVertexAttribArray(i)); gl.uniformMatrix4fv(S.v, false, V); gl.uniformMatrix4fv(S.l, false, L); gl.uniform2f(S.g, box[1][0], Math.max(.01, box[1][1] - box[1][0])); };
  function stroke(o, mode, c, a) { const g = mesh(o); gl.uniform1f(S.mode, mode); gl.uniform3f(S.x, 2 / W, 2 / H, mode === 1 || mode === 2 ? 1.15 : 0); gl.uniformMatrix4fv(S.m, false, o.M); gl.uniform4f(S.c, c[0], c[1], c[2], a); gl.uniform1f(S.glow, o.g);
    [g.p, g.n, g.e].forEach((x, i) => { gl.bindBuffer(gl.ARRAY_BUFFER, x); gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 0, 0); }); gl.drawArrays(gl.TRIANGLES, 0, o.shape === "sweep" && o.show < 1 ? Math.floor(g.c / 3 * o.show) * 3 : g.c); }
  function quad(set) { gl.useProgram(Q.p); gl.disableVertexAttribArray(1); gl.disableVertexAttribArray(2); gl.bindBuffer(gl.ARRAY_BUFFER, square); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0); gl.uniform1i(Q.t, 0); set(); gl.drawArrays(gl.TRIANGLES, 0, 6); }
  const SAME = new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]), extent = () => Math.max(reach, (box[1][1] - box[1][0]) * .3) * 1.35;
  // The shadow: the model seen from straight above, lighter the higher a part stands, then blurred.
  function shade(seen) { const s = 1 / extent(), top = new Float32Array([s, 0, 0, 0, 0, 0, 0, 0, 0, s, 0, 0, -aim[0] * s, -aim[2] * s, 0, 1]); gl.viewport(0, 0, 256, 256); gl.disable(gl.DEPTH_TEST); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.bindFramebuffer(gl.FRAMEBUFFER, dark[0].fb); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
    solidOn(SAME, top); seen.forEach(o => { if (!o.g) stroke(o, 4, [0, 0, 0], o.a < 1 ? o.a * .45 : 1); }); gl.disable(gl.BLEND);
    [1.1, 2.1].forEach(r => [[r / 256, 0], [0, r / 256]].forEach((d, i) => { gl.bindFramebuffer(gl.FRAMEBUFFER, dark[1 - i].fb); gl.bindTexture(gl.TEXTURE_2D, dark[i].t); quad(() => { gl.uniform1f(Q.sheet, 1); gl.uniform2f(Q.d, ...d); gl.uniform4f(Q.c, 0, 0, 0, 0); }); })); gl.bindFramebuffer(gl.FRAMEBUFFER, null); }
  // Which part shows where, so that every line ends on something the reader can see. Clear parts only count where nothing solid stands.
  function look(seen, V, L) { gl.bindFramebuffer(gl.FRAMEBUFFER, map.fb); gl.viewport(0, 0, map.w, map.h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.disable(gl.BLEND); gl.enable(gl.DEPTH_TEST); gl.depthMask(true); solidOn(V, L);
    const id = o => { const i = parts.indexOf(o.part) + 1; return [(i & 255) / 255, (i >> 8) / 255, 0]; }; seen.filter(o => o.a < 1).forEach(o => stroke(o, 3, id(o), 1)); gl.clear(gl.DEPTH_BUFFER_BIT); seen.filter(o => o.a >= 1).forEach(o => stroke(o, 3, id(o), 1));
    gl.readPixels(0, 0, map.w, map.h, gl.RGBA, gl.UNSIGNED_BYTE, seenAt); gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    const sum = parts.map(p => p.tag && { n: 0, x: 0, y: 0, a: 1e9, z: -1, d: 1e9 }), each = go => { for (let i = 0, y = 0; y < map.h; y++) for (let x = 0; x < map.w; x++, i += 4) { const k = seenAt[i] + seenAt[i + 1] * 256; if (k && sum[k - 1]) go(sum[k - 1], x, y, parts[k - 1]); } };
    each((s, x, y) => { s.n++; s.x += x; s.y += y; s.a = Math.min(s.a, x); s.z = Math.max(s.z, x); });
    // How deep inside its part every point lies. A name points well inside, near the middle and a little to its own side, never at an edge where another part begins.
    const w = map.w, id2 = i => seenAt[i * 4] + seenAt[i * 4 + 1] * 256; for (let i = 0, y = 0; y < map.h; y++) for (let x = 0; x < w; x++, i++) { const k = id2(i); depth[i] = !k || !x || !y || x === w - 1 || y === map.h - 1 ? k ? 1 : 0 : 1 + Math.min(id2(i - 1) === k ? depth[i - 1] : 0, id2(i - w) === k ? depth[i - w] : 0, id2(i - w - 1) === k ? depth[i - w - 1] + .4 : 0, id2(i - w + 1) === k ? depth[i - w + 1] + .4 : 0); }
    for (let i = w * map.h - 1, y = map.h - 1; y >= 0; y--) for (let x = w - 1; x >= 0; x--, i--) { const k = id2(i); if (!k || !x || !y || x === w - 1 || y === map.h - 1) continue; depth[i] = Math.min(depth[i], 1 + Math.min(id2(i + 1) === k ? depth[i + 1] : 0, id2(i + w) === k ? depth[i + w] : 0, id2(i + w + 1) === k ? depth[i + w + 1] + .4 : 0, id2(i + w - 1) === k ? depth[i + w - 1] + .4 : 0)); }
    each((s, x, y, p) => { const side = p.side || (s.x / s.n < w / 2 ? -1 : 1), was = p.spot, d = Math.hypot(x - s.x / s.n - side * (s.z - s.a) * .3, y - s.y / s.n) * .12 - Math.min(9, depth[y * w + x]) * 1.6 - (was && Math.hypot(x - was[0] * w, y - (1 - was[1]) * map.h) < 5 ? 1.5 : 0); if (d < s.d) { s.d = d; s.u = x; s.v = y; } });
    sum.forEach((s, i) => { if (s) parts[i].spot = s.n > 3 ? [(s.u + .5) / map.w, 1 - (s.v + .5) / map.h] : null; }); }

  let looked = -9, sided = -9, owed = false;
  // Names stand in two columns beside the model, each joined to its part by a thin line. The line is dashed when the part is behind something.
  function names(dt, VP, t) { const named = parts.filter(p => p.tag), on = named.filter(p => p.obs.some(o => grown(o) > .6)), ease = still ? 1 : 1 - Math.exp(-dt / .1), wide = Math.min(W / 2, reach / dist * zoom * H / 2 / Math.tan(.31) * 1.06); if (!on.length || !b.live && on.length < named.length) return on.length > 0; let busy = false;
    on.forEach(p => { p.behind = !p.spot; let s = p.spot; if (!s) { const o = p.obs[p.obs.length >> 1], m = o.M, h = o.heart, q = [...[0, 1, 2].map(r => m[r] * h[0] + m[4 + r] * h[1] + m[8 + r] * h[2] + m[12 + r]), 1], c = [0, 1, 3].map(r => VP[r] * q[0] + VP[4 + r] * q[1] + VP[8 + r] * q[2] + VP[12 + r]); s = [(c[0] / c[2] + 1) / 2, (1 - c[1] / c[2]) / 2]; }
      const x = s[0] * W, y = s[1] * H; if (p.x == null) { p.x = x; p.y = y; } if (Math.hypot(x - p.x, y - p.y) > .3) busy = true; p.x += (x - p.x) * ease; p.y += (y - p.y) * ease; if (p.key == null || Math.abs(p.y - p.key) > 12) p.key = p.y; });
    if (still || t - sided > .7) { sided = t; on.forEach(p => { p.want = !p.side ? (p.x < W / 2 ? -1 : 1) : p.x < W * .44 ? -1 : p.x > W * .56 ? 1 : p.side; });
      const most = Math.max(1, Math.ceil(on.length * .6)); [-1, 1].forEach(s => { const mine = on.filter(p => p.want === s).sort((a, z) => Math.abs(a.x - W / 2) - Math.abs(z.x - W / 2)); while (mine.length > most) mine.shift().want = -s; }); on.forEach(p => { if (!p.side || still) p.side = p.want; }); }
    on.forEach(p => { const turn = p.want !== p.side; p.show = still ? 1 : Math.max(0, Math.min(1, p.show + (turn ? -dt : dt) / .15)); if (turn && !p.show) { p.side = p.want; p.ty = null; } });
    [-1, 1].forEach(s => { const mine = on.filter(p => p.side === s).sort((a, z) => a.key - z.key); let y = 4; mine.forEach(p => { p.w = p.tag.offsetWidth; p.h = p.tag.offsetHeight; p.goal = Math.max(y, p.y - p.h / 2 - 10); y = p.goal + p.h + 6; }); let low = H - 4; [...mine].reverse().forEach(p => { p.goal = Math.min(p.goal, low - p.h); low = p.goal - 6; });
      mine.forEach(p => { p.ty = p.ty == null || still || p.show < .4 ? p.goal : p.ty + (p.goal - p.ty) * ease; const x = s < 0 ? Math.max(0, W / 2 - wide - 30 - p.w) : Math.min(W - p.w, W / 2 + wide + 30), y = p.ty + p.h / 2, from = s < 0 ? x + p.w + 4 : x - 4, dim = focus && focus !== p ? .3 : 1, fits = p.goal > -4, knee = from - s * 10;
        busy = busy || Math.abs(p.goal - p.ty) > .3 || p.show < 1; p.tag.style.transform = `translate(${x.toFixed(1)}px,${p.ty.toFixed(1)}px)`; p.tag.style.textAlign = s < 0 ? "right" : "left"; p.tag.style.opacity = fits ? p.show * dim : 0; p.tag.classList.toggle("on", focus === p);
        const dx = p.x - knee, dy = p.y - y, n = Math.hypot(dx, dy) || 1, d = `M${from.toFixed(1)} ${y.toFixed(1)}H${knee.toFixed(1)}L${(p.x - dx / n * 3).toFixed(1)} ${(p.y - dy / n * 3).toFixed(1)}`; p.halo.setAttribute("d", d); p.line.setAttribute("d", d); p.dot.setAttribute("cx", p.x.toFixed(1)); p.dot.setAttribute("cy", p.y.toFixed(1));
        [p.halo, p.line, p.dot].forEach(e => { e.style.opacity = fits ? p.show * dim : 0; e.classList.toggle("behind", p.behind); e.classList.toggle("on", focus === p); }); }); }); return busy; }

  function frame(now) { const dt = Math.max(0, Math.min(.05, (now - t0) / 1000)); t0 = now; if (!still) T0 += dt; if (!held) coast(still ? Object.assign(eye, { auto: false, vy: 0, vp: 0 }) : eye, dt);
    const w = wrap.clientWidth, h = Math.round(w < 560 ? w * .86 : Math.min(560, w * .58)), dpr = Math.min(2, devicePixelRatio); if (!w) return;
    if (w !== size[0] || h !== size[1] || cv.width !== Math.round(w * dpr)) { W = w; H = h; if (!b.live) { fit(); H = Math.round(Math.max(Math.min(h, 240), Math.min(h, h * tall * 1.04))); } size = [w, h]; cv.width = Math.round(w * dpr); cv.height = Math.round(H * dpr); cv.style.height = H + "px"; wires.setAttribute("viewBox", `0 0 ${W} ${H}`); far = fit(); if (!dist) { dist = far; lift = raise; } last = ""; }
    if (rested !== still) { rested = still; stale = true; }   // everything stands at once, so its shadow does too
    const now2 = css("--paper"); if (now2 !== paper) { paper = now2; tones.clear(); last = ""; }
    const ease = still ? 1 : 1 - Math.exp(-dt / .17), t = still && !printing ? 0 : T0; dist += (far - dist) * ease; lift += (raise - lift) * ease; near += (zoom - near) * (still ? 1 : 1 - Math.exp(-dt / .07)); mid = mid.map((v, i) => v + (aim[i] - v) * ease);
    parts.forEach(p => { const to = focus && focus !== p ? 1 : 0; p.fade += (to - p.fade) * (still ? 1 : 1 - Math.exp(-dt / .06)); if (Math.abs(to - p.fade) < .01) p.fade = to; });
    // Nothing is painted again while nothing moves.
    const growing = obs.some(o => grown(o) < 1), moves = !still && obs.some(o => o.orbit || o.spin), key = [eye.yaw, eye.pitch, dist, lift, near, W, H, ...mid].map(v => v.toFixed(4)).join() + parts.map(p => p.fade.toFixed(2)).join(); if (key === last && !growing && !moves && !stale) return; last = key;
    obs.forEach(o => { if (o.M && !o.orbit && !o.spin && o.done) return; const z = grown(o); o.M = stand(o, place(o, t), o.spin * t); o.show = z; if (z < 1 && o.shape !== "sweep") o.M = M4.mul(o.M, M4.size(z, z, z)); o.done = z >= 1; });
    const seen = obs.filter(o => grown(o) > .01), d = dist / near, V = [M4.move(0, 0, -d), M4.rx(eye.pitch), M4.ry(eye.yaw), M4.move(...mid.map(v => -v))].reduce(M4.mul), L = M4.lens(.62, W / H, d * .05, d * 6); L[9] = lift * near; const VP = M4.mul(L, V), ink = tone("--line3d"), left = .13;
    if (stale || growing || moves) { shade(seen); stale = false; }
    if (!parts.some(p => p.tag)) owed = false; else if (still || held || now - looked > 60) { looked = now; owed = false; look(seen, V, L); } else owed = true;
    gl.viewport(0, 0, cv.width, cv.height); gl.depthMask(true); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT | gl.STENCIL_BUFFER_BIT); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.disable(gl.DEPTH_TEST);
    const ground = Math.max(0, Math.min(1, eye.pitch * 5)); if (ground) { gl.bindTexture(gl.TEXTURE_2D, dark[0].t); quad(() => { gl.uniform1f(Q.sheet, 0); gl.uniformMatrix4fv(Q.l, false, VP); gl.uniform4f(Q.g, aim[0], box[1][0], aim[2], extent()); gl.uniform4f(Q.c, ...tone("--shade3d"), parseFloat(css("--shade3d-a")) * ground * (1 - .6 * Math.max(0, ...parts.map(p => p.fade)))); }); }
    gl.enable(gl.DEPTH_TEST); solidOn(V, L); const full = seen.filter(o => o.a >= 1), ghosts = full.filter(o => o.part.fade > 0), clear = seen.filter(o => o.a < 1), thin = o => 1 - (1 - left) * o.part.fade;
    full.forEach(o => { if (!o.part.fade) stroke(o, 0, colour(o.c), 1); }); full.forEach(o => { if (!o.part.fade) stroke(o, 1, ink, 1); });
    // Faded parts become one thin veil: their depth is laid down first, so only the nearest surface shows.
    if (ghosts.length) { gl.colorMask(false, false, false, false); ghosts.forEach(o => stroke(o, 0, ink, 1)); gl.colorMask(true, true, true, true); gl.depthFunc(gl.LEQUAL); ghosts.forEach(o => stroke(o, 0, colour(o.c), thin(o))); gl.depthFunc(gl.LESS); gl.depthMask(false); ghosts.forEach(o => stroke(o, 1, ink, Math.min(1, thin(o) * 1.6))); gl.depthMask(true); }
    if (clear.length) { gl.depthMask(false); gl.enable(gl.STENCIL_TEST); [...new Set(clear.map(o => o.part))].forEach((p, i) => { const id = i % 255 + 1, mine = clear.filter(o => o.part === p); gl.stencilFunc(gl.ALWAYS, id, 255); gl.stencilOp(gl.KEEP, gl.REPLACE, gl.REPLACE); mine.forEach(o => stroke(o, 0, colour(o.c), o.a * thin(o))); gl.stencilFunc(gl.NOTEQUAL, id, 255); gl.stencilOp(gl.KEEP, gl.KEEP, gl.KEEP); mine.forEach(o => stroke(o, 2, ink, .75 * thin(o))); }); gl.disable(gl.STENCIL_TEST); gl.depthMask(true); }
    if (names(dt, VP, T0) || owed) last = ""; }
  const next = () => { if (live && !queued) { queued = true; requestAnimationFrame(draw); } }, draw = now => { queued = false; if (!cv.isConnected) return; frame(now); next(); };

  const closer = z => { zoom = Math.max(.6, Math.min(2.5, z)); }, nudge = (y, p) => { Object.assign(eye, { auto: false, yaw: eye.yaw + y, pitch: tilt(eye.pitch + p) }); }, reset = () => { closer(1); Object.assign(eye, { ...home, yaw: eye.yaw + Math.atan2(Math.sin(home.yaw - eye.yaw), Math.cos(home.yaw - eye.yaw)) }); };
  cv.addEventListener("pointerdown", e => { if (e.button) return; held = { x: e.clientX, y: e.clientY, t: e.timeStamp }; Object.assign(eye, { auto: false, vy: 0, vp: 0 }); cv.setPointerCapture(e.pointerId); });
  cv.addEventListener("pointermove", e => { if (!held) return; const dx = (e.clientX - held.x) * .008, dy = (e.clientY - held.y) * .008, s = Math.max(.004, (e.timeStamp - held.t) / 1000); nudge(dx, dy); eye.vy = eye.vy * .6 + dx / s * .4; eye.vp = eye.vp * .6 + dy / s * .4; held = { x: e.clientX, y: e.clientY, t: e.timeStamp }; });
  // A hand that stopped before letting go leaves the model where it is.
  const release = e => { if (!held) return; const rest = e.timeStamp - held.t > 70 || e.type === "pointercancel"; held = null; eye.vy = rest ? 0 : Math.max(-6, Math.min(6, eye.vy)); eye.vp = rest ? 0 : Math.max(-3, Math.min(3, eye.vp)); }; cv.addEventListener("pointerup", release); cv.addEventListener("pointercancel", release);
  let start = 1; cv.addEventListener("gesturestart", e => { e.preventDefault(); start = zoom; }); cv.addEventListener("gesturechange", e => { e.preventDefault(); closer(start * e.scale); }); cv.addEventListener("wheel", e => { if (e.ctrlKey) { e.preventDefault(); closer(zoom * Math.exp(-e.deltaY * .01)); } }, { passive: false }); cv.addEventListener("dblclick", reset);
  cv.addEventListener("keydown", e => { const k = { ArrowLeft: [-.12, 0], ArrowRight: [.12, 0], ArrowUp: [0, -.12], ArrowDown: [0, .12] }[e.key]; if (e.metaKey || !k && !"+=-0".includes(e.key)) return; e.preventDefault(); k ? nudge(...k) : e.key === "0" ? reset() : closer(zoom * (e.key === "-" ? 1 / 1.2 : 1.2)); });
  wrap.addEventListener("keydown", e => { if (e.key === "Escape") { e.preventDefault(); focus = pinned = null; parts.forEach(q => q.tag?.setAttribute("aria-pressed", "false")); } });
  push(b.objects, !b.live); if (!obs.length) return null;
  new IntersectionObserver(es => { onscreen = es[es.length - 1].isIntersecting; if (printing) return; if (onscreen && !live) t0 = performance.now(); live = onscreen; next(); }).observe(cv); next();
  f.append(hint);
  // A model the reader never scrolled to is completed first, with its names. Paper is narrower than the window: the picture shrinks as a whole, and its names keep their place in it.
  f.paper = on => { printing = on; last = ""; if (on) { const was = still, kept = { ...eye }; T0 = Math.max(T0, ...obs.map(o => o.born + .5)); still = true; frame(performance.now()); still = was; Object.assign(eye, kept); live = false; } else { live = onscreen; t0 = performance.now(); next(); } parts.forEach(p => { if (!p.tag || p.ty == null) return; const s = p.tag.style, x = parseFloat(s.transform.slice(10)); s.whiteSpace = on && p.h < 30 ? "nowrap" : ""; s.maxWidth = on && p.h < 30 ? "none" : ""; if (on) { s.transform = "none"; s.top = p.ty / H * 100 + "%"; s.left = p.side < 0 ? "auto" : x / W * 100 + "%"; s.right = p.side < 0 ? (W - x - p.w) / W * 100 + "%" : "auto"; } else s.top = s.left = s.right = ""; }); };
  f.push = l => push(l); f.frame = frame; f.solids = () => obs.map(o => ({ shape: o.shape, at: [...stand(o, o.at, 0)].slice(12, 15), ...(o.shape === "sweep" ? { points: o.geo.line } : {}) })); f.view = () => ({ yaw: eye.yaw, pitch: eye.pitch, zoom }); f.close = whole => { push(arr(whole.objects).slice(taken)); if (whole.title && !f.querySelector("h3")) f.prepend(el("h3", "", whole.title)); return caption(f, whole); };
  return b.live ? f : caption(f, b);
}

// A table to sort, filter and take away. Values are shown exactly as the page wrote them; numbers are only read out of them to sort.
const PLAIN = /^\s*(non.?stop|direct|sans escale|aucune|none)/i;
function reading(kind, s) { s = str(s).trim(); if (!s) return null; let m;
  if (kind === "time") { m = s.match(/(\d{1,2})(?:\s*(?::|h)\s*(\d{2})?)?\s*([ap])?\.?m?/i); if (!m) return null; let h = +m[1]; if (m[3]) h = h % 12 + (/p/i.test(m[3]) ? 12 : 0); const d = s.match(/[+]\s?(\d)/); return h * 60 + +(m[2] || 0) + (d ? 1440 * d[1] : 0); }
  if (kind === "duration") { const g = r => { const x = s.match(r); return x ? parseFloat(x[1].replace(",", ".")) : 0; }, v = g(/([\d.,]+)\s*(?:d|j)(?:ays?|ours?)?\b/i) * 1440 + g(/([\d.,]+)\s*h/i) * 60 + (g(/(\d+)\s*m/i) || g(/h\w*\s*(\d{1,2})\s*$/i)); return v || null; }
  if (kind === "stops" && PLAIN.test(s)) return 0;
  m = s.replace(/[\s\u00a0\u202f](?=\d{3})/g, "").match(/-?\d[\d.,]*/); if (!m) return null; let t = m[0].replace(/[.,]$/, ""); const cut = Math.max(t.lastIndexOf("."), t.lastIndexOf(",")), tail = cut < 0 ? 0 : t.length - cut - 1;
  t = cut >= 0 && (tail !== 3 || kind === "rating") ? t.slice(0, cut).replace(/[.,]/g, "") + "." + t.slice(cut + 1) : t.replace(/[.,]/g, ""); const v = parseFloat(t); return Number.isFinite(v) ? v * (/\d\s*k\b/i.test(s) ? 1e3 : /\d\s*M\b/.test(s) ? 1e6 : 1) : null; }
let sheet = null;
function listing(b) {
  const cols = arr(b.cols).map(c => ({ name: str(c.name), kind: str(c.kind) })), rows = [], right = k => k === "price" || k === "duration" || k === "number" || k === "rating";
  const f = el("section", "sheet"), top = el("div", "facts"), bar = el("div", "bar"), find = el("input"), count = el("span", "count"), acts = el("span", "acts"), box = el("div", "scroll"), hold = el("div", "hold"), t = el("table"), hr = el("tr"), th = el("thead"), tb = el("tbody");
  find.type = "search"; find.placeholder = T("Filter", "Filtrer"); find.setAttribute("aria-label", T("Filter the table", "Filtrer le tableau")); count.setAttribute("role", "status");
  [["glide:copy", T("Copy", "Copier")], ["glide:save", T("Save for Excel", "Enregistrer pour Excel")]].forEach(([h, n]) => { const a = el("a", "btn", n); a.href = h; a.setAttribute("role", "button"); acts.append(a); });
  bar.append(find, count, acts); th.append(hr); t.append(th, tb); box.append(t); top.hidden = true; if (str(b.title)) f.append(el("h1", "", b.title)); hold.append(box); f.append(top, bar, hold);
  let by = -1, up = true, full = false;
  const heads = cols.map((c, i) => { const h = el("th", right(c.kind) ? "r" : ""), k = el("button", "", c.name); h.scope = "col"; k.type = "button"; k.addEventListener("click", () => { if (by === i) up = !up; else { by = i; up = c.kind !== "rating"; } order(); }); h.append(k); hr.append(h); return h; });
  const at = k => cols.findIndex(c => c.kind === k), P = at("price"), D = at("duration"), S = at("stops"), R = at("rating");
  const least = (i, ok) => i < 0 ? null : rows.filter(r => r.v[i] != null && (!ok || ok(r))).reduce((a, r) => !a || r.v[i] < a.v[i] ? r : a, null), most = i => i < 0 ? null : rows.filter(r => r.v[i] != null).reduce((a, r) => !a || r.v[i] > a.v[i] ? r : a, null);
  const seen = () => rows.filter(r => !r.e.hidden);
  function order() { heads.forEach((h, i) => { h.setAttribute("aria-sort", i === by ? (up ? "ascending" : "descending") : "none"); });
    const loc = fr ? "fr" : "en", s = up ? 1 : -1; if (by >= 0) rows.sort((a, z) => { const x = a.v[by], y = z.v[by]; if (x == null || y == null) return (x == null) - (y == null) || a.n - z.n; return (typeof x === "string" ? x.localeCompare(y, loc) : x - y) * s || (P >= 0 ? (a.v[P] ?? 1e12) - (z.v[P] ?? 1e12) : 0) || a.n - z.n; }); tb.append(...rows.map(r => r.e)); }
  function sift(only) { const q = find.value.trim().toLowerCase().split(/\s+/).filter(Boolean); (only ? [only] : rows).forEach(r => { const s = r.c.join(" ").toLowerCase(); r.e.hidden = !q.every(w => s.includes(w)); }); const n = seen().length; count.textContent = n === rows.length ? T(`${n} results`, `${n} résultats`) : T(`${n} of ${rows.length}`, `${n} sur ${rows.length}`); }
  function best() { f.querySelectorAll(".best").forEach(e => { e.classList.remove("best"); e.querySelector(".mini")?.remove(); }); top.replaceChildren(); if (rows.length < 2) return;
    const put = (r, i, name) => { if (!r) return; const v = r.c[i]; const c = el("div"); c.append(el("dt", "", name), fit(v), el("p", "", [r.c[0], i !== P && P >= 0 ? r.c[P] : "", i !== D && D >= 0 ? r.c[D] : ""].filter(Boolean).join(", "))); top.append(c); };
    const mark = (i, v, name) => rows.forEach(r => { if (r.v[i] === v) { const d = r.e.children[i]; d.classList.add("best"); d.append(el("span", "mini", name)); } });
    const low = least(P), quick = least(D), high = most(R), direct = S >= 0 ? least(P, r => r.v[S] === 0) : null;
    if (low) { put(low, P, T("Cheapest", "Le moins cher")); mark(P, low.v[P], T("cheapest", "le moins cher")); }
    if (direct && direct !== low) put(direct, P, T("Cheapest nonstop", "Le moins cher sans escale"));
    if (quick) { put(quick, D, T("Fastest", "Le plus rapide")); mark(D, quick.v[D], T("fastest", "le plus rapide")); }
    if (high && top.childElementCount < 4) { put(high, R, T("Best rated", "Le mieux noté")); }
    top.hidden = !top.childElementCount; }
  find.addEventListener("input", () => sift());
  let due = 0; const follow = () => { due = 0; const e = tb.lastChild; if (e && tip.isConnected) tip.style.transform = `translateY(${e.offsetTop + e.offsetHeight}px)`; };
  sheet = { add(c) { const e = el("tr"), v = cols.map((k, i) => k.kind === "text" ? (c[i] || null) : reading(k.kind, c[i])); cols.forEach((k, i) => { const d = el(i ? "td" : "th", right(k.kind) ? "r" : k.kind === "time" ? "n" : ""); if (!i) { d.scope = "row"; d.title = c[0] || ""; } d.append(el("span", "", c[i] || "–")); e.append(d); }); rows.push({ c, v, e, n: rows.length }); tb.append(e); sift(rows.at(-1)); if (!still) { moving = performance.now() + 400; e.animate(shown, { duration: 220, easing: OUT }); due ||= setTimeout(follow, 0); } return true; },
    end() { if (full) return; full = true; cols.forEach((k, i) => { if (i && rows.length && rows.every(r => !r.c[i])) { k.empty = true; heads[i].hidden = true; rows.forEach(r => { r.e.children[i].hidden = true; }); } }); if (rows.some(r => r.c[0].length > 45)) t.classList.add("long"); tip.classList.add("off"); setTimeout(() => tip.remove(), 300); best(); if (by < 0 && P >= 0) { by = P; up = true; } order(); },
    out() { const keep = (_, i) => !cols[i].empty; return { title: str(b.title), cols: cols.filter(keep), rows: seen().map(r => r.c.map((s, i) => ({ s, v: typeof r.v[i] === "number" && ["price", "number", "rating", "stops"].includes(cols[i].kind) ? r.v[i] : null })).filter(keep)) }; } };
  const tip = el("i", "writer"); tip.setAttribute("aria-hidden", "true"); if (!still) hold.append(tip); root.classList.add("wide"); sift(); return f;
}

// A long address could carry words from the screen out with one click, so only a short one is a link, and where it goes is shown.
function address(s) { try { const u = new URL(str(s)); return /^https?:$/.test(u.protocol) ? { short: str(s).length < 200 && u.href.length < 200 && u.search.length < 40 && !u.username && !u.password, shown: (u.host.replace(/^www\./, "") + (u.pathname === "/" ? "" : u.pathname)).slice(0, 200) } : null; } catch { return null; } }

// A key figure stands as large as its words allow.
const fit = v => { const n = str(v).length, d = el("dd", n > 18 ? "long" : n > 9 ? "mid" : ""); d.append(el("span", "", v)); return d; };
// A key figure settles digit by digit. The value on the page is the right one from the start: only its digits move, and the plain text is back as soon as they rest.
function roll(x, wait) { const s = x.textContent, d = x.parentNode, n = [...s].length; if (n > 9 || !/\d/.test(s)) { x.animate(shown, { duration: 220, delay: wait, fill: "backwards", easing: OUT }); return; }
  x.replaceChildren(...[...s].map(c => el("i", "", c))); d.classList.add("rolling"); const all = [...x.children].map((c, i) => c.animate(/\d/.test(c.textContent) ? [{ opacity: 0, transform: "translateY(.45em)" }, { opacity: 1, transform: "none" }] : shown, { duration: 240, delay: wait + i * 30, fill: "backwards", easing: OUT }));
  const rest = () => { x.textContent = s; d.classList.remove("rolling"); }; Promise.all(all.map(a => a.finished)).then(rest, rest); }
const heading1 = t => el("h1", str(t).length > 56 ? "small" : "", t);
const checkMark = () => { const k = sv("svg", { viewBox: "0 0 14 14", class: "check", "aria-hidden": "true" }); k.append(sv("path", { d: "M2.5 7.5 L6 11 L12 3.5", pathLength: 20 })); return k; };
// The same list again takes the place of the old one, and only a new check moves.
function retick(b) { const old = root.querySelector(".block[data-t=todo] ol"); if (!old) return false; const now = BLOCKS.todo(b).querySelector("ol"), was = new Set([...old.querySelectorAll("li.done")].map(l => l.dataset.n)); old.replaceWith(now); if (!still) now.querySelectorAll("li.done").forEach(l => { if (!was.has(l.dataset.n)) l.querySelector(".check path").animate([{ strokeDashoffset: 20 }, { strokeDashoffset: 0 }], { duration: 260, easing: "ease-out" }); }); return true; }
// A text of its own, such as a letter or study cards: line breaks stay, and one press copies all of it, or only the code.
const taken = () => { const a = el("a", "btn", T("Copy", "Copier")); a.href = "glide:copy"; a.setAttribute("role", "button"); return a; };
function words(s) { const d = el("div", "prose words"); let list = null, kind = "", p = null; str(s).split("\n").forEach(l => { const m = l.match(/^\s*(?:([-•*])|(\d{1,2})[.)])\s+(.*)$/), k = m ? (m[1] ? "ul" : "ol") : "";
    if (m) { p = null; if (kind !== k) { d.append(list = el(k)); if (m[2]) list.start = +m[2]; kind = k; } list.append(rich(el("li"), m[3])); } else if (!l.trim()) { p = list = null; kind = ""; } else { list = null; kind = ""; if (p) p.append(el("br")); else d.append(p = el("p")); rich(p, l); } }); return d; }
let plain = [];
function note(b) { const t = b.t === "cards" ? arr(b.items).map(i => `${str(i.q)}\n${str(i.a)}`).join("\n\n") : b.t === "table" ? [arr(b.head), ...arr(b.rows)].map(r => arr(r).join("\t")).join("\n") : b.t === "title" ? "" : b.t === "working" ? [...arr(b.items).map(i => `${str(i.say)}\n${str(i.tex)}`), str(b.checked)].join("\n") : str(b.text); if (t) plain.push(t.replace(/\*\*([^*]+)\*\*/g, "$1")); }
function cardsInto(d, items) { arr(items).forEach(i => { if (!str(i.q) || !str(i.a)) return; const c = el("details", "card"), s = el("summary"); s.append(rich(el("span"), i.q)); c.append(s, rich(el("p"), i.a)); d.append(c); }); return d.childElementCount > 0; }
const BLOCKS = {
  words: b => str(b.text).trim() ? words(b.text) : null,
  cards: b => { const f = el("section"), d = el("div", "cards"), all = el("button", "btn", T("Show all answers", "Voir toutes les réponses")); if (!cardsInto(d, b.items)) return null; all.type = "button"; all.addEventListener("click", () => d.querySelectorAll("details").forEach(c => { c.open = true; })); f.append(d, all); return f; },
  title: b => { const h = el("header"); h.append(heading1(b.text)); if (b.copy) { const a = el("div", "acts"); a.append(taken()); h.append(a); } if (b.sub) h.append(rich(el("p", "lede"), b.sub)); return h; },
  heading: b => el("h2", "", b.text),
  text: b => { const d = el("div", "prose"); let u = null, p = null; str(b.text).split("\n").forEach(l => { if (/^\s*[-•]\s/.test(l)) { p = null; if (!u) d.append(u = el("ul")); u.append(rich(el("li"), l.replace(/^\s*[-•]\s+/, ""))); } else if (!l.trim()) { p = u = null; } else { u = null; if (p) p.append(" "); else d.append(p = el("p")); rich(p, l); } }); return d; },
  facts: b => { const d = el("dl", "facts"); arr(b.items).slice(0, 4).forEach(i => { const c = el("div"); c.append(el("dt", "", i.label), fit(i.value)); if (i.note) c.append(el("p", "", i.note)); d.append(c); }); return d.childElementCount ? d : null; },
  steps: b => { const f = el("section"), o = el("ol", "steps"); if (b.title) f.append(el("h3", "", b.title)); arr(b.items).forEach(i => { const l = el("li"); l.append(el("strong", "", i.title)); if (i.text) l.append(rich(el("p"), i.text)); o.append(l); }); f.append(o); return f; },
  // A checklist that is worked through while the page is open. Every value stands exactly as it was copied.
  todo: b => { const f = el("section"), o = el("ol", "steps todo"); arr(b.items).forEach(i => { const l = el("li", str(i.state).replace(/[^a-z]/g, "")); l.dataset.n = str(i.n); l.append(el("strong", "", i.title)); if (i.text) l.append(el("p", "", i.text)); const v = arr(i.values); if (v.length) { const d = el("dl"); v.forEach(x => { const c = el("dd", x.seen ? "seen" : "", x.value); d.append(el("dt", "", x.name), c); }); l.append(d); } if (i.note) l.append(el("p", "note", i.note)); if (i.state === "done") l.append(checkMark()); o.append(l); }); f.append(o); return f; },
  example: b => { const a = el("aside"); a.append(el("span", "eyebrow", b.label || T("In real life", "En vrai")), el("h3", "", b.title)); a.append(BLOCKS.text(b)); return a; },
  table: b => { const f = figure(b); f.append(dataTable(arr(b.head).map(str), arr(b.rows).map(r => arr(r).map(str)))); return caption(f, b); },
  code: b => { const f = figure(b), p = el("pre"); p.append(el("code", "", b.text)); f.append(p); return caption(f, b); },
  sources: b => { const s = el("section", "sources"); s.append(el("h3", "", T("Sources", "Sources"))); const o = el("ol"); arr(b.items).forEach(i => { const l = el("li"); const u = address(i.url); if (u && u.short) { const a = el("a", "", i.title || u.shown); a.href = str(i.url); a.rel = "noreferrer"; l.append(a); } else l.append(el("span", "", i.title)); if (u) l.append(el("span", "where", " " + u.shown)); o.append(l); }); s.append(o); return o.childElementCount ? s : null; },
  design: b => { const f = el("section", "design"), r = el("div", "room"), x = cleanDesign(b.html); if (!x) return null; if (b.title) f.append(el("h1", "small", b.title)); f.append(r); drawDesign(r, b, x);
    const one = x.one, bar = el("div", "bar takes"), take = (k, t) => { const a = el("a", "btn", t); a.href = "glide:" + k; bar.append(a); }; f.take = { html: x.html, one, deck: b.kind === "deck", w: num(b.w), h: num(b.h) || 0, title: str(b.title) };
    if (!b.live) { take("design-copy", T("Copy picture", "Copier l’image")); take("design-png", "PNG"); take("design-pdf", "PDF"); take(one ? "design-svg" : "design-html", one ? "SVG" : "HTML"); f.append(bar); if (b.hint) f.append(el("p", "hint", b.hint)); } return f; },
  chart, flow, explore, scene, grid: listing, ...glideMath({ el, sv, arr, num, str, rich, figure, caption, ticks, fluid, legend, hue, fmt, T }) };
// A design is markup from a writer. Only plain elements and drawings stay; what could run, load or lead away is taken out, and the page's own rules allow no script and no network anyway.
const TAGS_OK = new Set("style div span p h1 h2 h3 h4 h5 h6 ul ol li dl dt dd section header footer main nav article aside figure figcaption table caption thead tbody tfoot tr th td br hr strong b em i u s small sub sup a button time address blockquote q cite abbr mark".split(" "));
const DRAWN = new Set("svg g path rect circle ellipse line polyline polygon text tspan textPath defs linearGradient radialGradient stop clipPath mask pattern filter use symbol marker title desc feGaussianBlur feOffset feBlend feColorMatrix feComposite feFlood feMerge feMergeNode feTurbulence feDisplacementMap feMorphology".split(" "));
const WORDS_OK = /^(class|id|style|role|dir|lang|colspan|rowspan|aria-[a-z]+|viewBox|preserveAspectRatio|xmlns|d|x|y|x1|y1|x2|y2|cx|cy|r|rx|ry|fx|fy|dx|dy|width|height|points|transform|offset|rotate|textLength|lengthAdjust|startOffset|pathLength|gradientUnits|gradientTransform|spreadMethod|patternUnits|patternContentUnits|patternTransform|clipPathUnits|maskUnits|maskContentUnits|filterUnits|primitiveUnits|markerWidth|markerHeight|markerUnits|refX|refY|orient|in|in2|result|stdDeviation|mode|type|values|operator|k[1-4]|baseFrequency|numOctaves|seed|stitchTiles|scale|xChannelSelector|yChannelSelector|radius|fill|stroke|color|opacity|mask|filter|marker|display|visibility|overflow|cursor|[a-z]+(-[a-z]+)+)$/;
const calmCss = s => str(s).replace(/@import[^;]*;?/gi, "").replace(/@font-face\s*\{[^}]*\}/gi, "").replace(/url\(\s*(?!["']?#)[^)]*\)/gi, "none").replace(/(image-set|expression|src)\s*\([^)]*\)/gi, "none").replace(/:root\b|(^|[}\s,])(html|body)(?=\s*[{,])/g, (m, a) => (a || "") + ".canvas");
function cleanDesign(html) { const d = new DOMParser().parseFromString(`<body>${str(html)}`, "text/html"), walk = n => { [...n.childNodes].forEach(c => { if (c.nodeType === 3) return; const svg = c.namespaceURI === SVG;
      if (c.nodeType !== 1 || !(svg ? DRAWN : TAGS_OK).has(c.localName)) return c.remove();
      [...c.attributes].forEach(a => { const v = a.value; if (/^(xlink:)?href$/.test(a.name)) { if (!/^#[\w-]+$/.test(v) || !svg) c.removeAttribute(a.name); } else if (!WORDS_OK.test(a.name) || /^(on|data|form)/.test(a.name)) c.removeAttribute(a.name); else if (/url\(|@import|expression/i.test(v)) c.setAttribute(a.name, calmCss(v)); });
      if (c.localName === "style") c.textContent = calmCss(c.textContent); else walk(c); }); };
  // Styles may have been put in the head by the parser.
  [...d.head.querySelectorAll("style")].reverse().forEach(s => d.body.prepend(s)); walk(d.body);
  let own = [...d.body.childNodes].filter(c => c.nodeType === 1 || c.textContent.trim());
  const room = own.find(c => c.nodeType === 1 && c.classList.contains("canvas")); if (room) { room.replaceWith(...room.childNodes); own = [...d.body.childNodes].filter(c => c.nodeType === 1 || c.textContent.trim()); }
  if (!own.some(c => c.localName !== "style")) return null;
  const rest = own.filter(c => c.localName !== "style"), one = rest.length === 1 && rest[0].localName === "svg" && !own.some(c => c.localName === "style") ? new XMLSerializer().serializeToString(rest[0]) : null;
  return { html: d.body.innerHTML, one }; }
// The slides of a deck stand one under the other, each at its full size.
const slides = w => `.canvas{background:none!important}.slide{position:relative;overflow:hidden;width:${w}px!important;height:${Math.round(w * 9 / 16)}px!important;margin:0}.slide+.slide{margin-top:40px}`;
const roomCss = (w, h) => `*{box-sizing:border-box;margin:0;padding:0}.canvas{position:relative;overflow:hidden;width:${w}px;${h ? `height:${h}px` : "container-type:inline-size"};background:#fff;color:#111;font:20px/1.4 "Helvetica Neue",sans-serif;-webkit-font-smoothing:antialiased}.canvas>svg:only-child{display:block;width:100%;height:100%}a{color:inherit;text-decoration:none}button{font:inherit;border:0;background:none;color:inherit}`;
// Its own room: the page's styles do not reach in, and the design's do not reach out. It is drawn at its real size and made smaller as a whole.
function drawDesign(r, b, x) { const w = Math.max(100, num(b.w) || 1000), h = num(b.h) || 0, s = r.shadowRoot || r.attachShadow({ mode: "open" }), st = document.createElement("style"), c = document.createElement("div"); st.textContent = roomCss(w, h) + ".canvas{transform-origin:0 0}"; const deck = b.kind === "deck"; if (deck) { const more = document.createElement("style"); more.textContent = slides(w); r.deck = more; } c.className = "canvas"; c.innerHTML = x.html; s.replaceChildren(st, c, ...(deck ? [r.deck] : []));
  // Its words are there to be read. Only a design without any is a picture.
  r.setAttribute("role", [...c.querySelectorAll("*")].some(e => !["style", "title", "desc"].includes(e.localName) && [...e.childNodes].some(n => n.nodeType === 3 && n.data.trim())) || [...c.childNodes].some(n => n.nodeType === 3 && n.data.trim()) ? "group" : "img"); r.setAttribute("aria-label", str(b.title));
  r.fit = () => { const room = r.parentElement?.clientWidth || 0; if (room < 80) return; const tall = h || c.scrollHeight, k = Math.min(room / w, h ? Math.max(420, innerHeight - 250) / h : 1, 1); r.style.width = w * k + "px"; r.style.height = tall * k + "px"; c.style.transform = `scale(${k})`; };
  requestAnimationFrame(() => r.fit()); }
// One observer for every design there will be: it asks the page which one is there now.
new ResizeObserver(() => root.querySelectorAll(".room").forEach(r => r.fit?.())).observe(document.documentElement);
// What is being made right now. Every line stands for something a writer really sent.
const DOING = {
  title: ["Writing the short answer", "J’écris la réponse courte", "Short answer written", "Réponse courte écrite"], text: ["Writing", "J’écris", "Text written", "Texte écrit"], heading: ["Writing", "J’écris", "Text written", "Texte écrit"],
  todo: ["Doing what Claude asks", "Je fais ce que Claude demande", "Step done", "Étape faite"],
  steps: ["Writing the steps", "J’écris les étapes", "Steps written", "Étapes écrites"], example: ["Finding a real example", "Je cherche un exemple réel", "Real example written", "Exemple réel écrit"], code: ["Writing the code", "J’écris le code", "Code written", "Code écrit"],
  scene: ["Building the 3D model", "Je construis le modèle 3D", "3D model built", "Modèle 3D construit", "parts", "pièces"], flow: ["Drawing the diagram", "Je dessine le schéma", "Diagram drawn", "Schéma dessiné", "boxes", "cases"], explore: ["Making a live curve", "Je prépare une courbe vivante", "Live curve ready", "Courbe vivante prête"],
  design: ["Drawing your design", "Je dessine votre création", "Design drawn", "Création dessinée"], change: ["Making the change", "Je fais le changement", "Change made", "Changement fait"], check: ["Checking every line of it", "Je vérifie chaque ligne", "Checked", "Vérifié"],
  chart: ["Drawing the chart", "Je dessine le graphique", "Chart drawn", "Graphique dessiné"], facts: ["Picking the key figures", "Je choisis les chiffres clés", "Key figures picked", "Chiffres clés choisis"], table: ["Filling in the table", "Je remplis le tableau", "Table filled in", "Tableau rempli"],
  search: ["Searching the web", "Je cherche sur le web", "Searched the web", "Recherche faite sur le web"], sources: ["Listing the sources", "Je note les sources", "Sources listed", "Sources notées"], row: ["Copying the results", "Je copie les résultats", "Results copied", "Résultats copiés", "found", "trouvés"] };
const MOOD = { design: "draw", change: "draw", search: "search", scene: "draw", flow: "draw", explore: "draw", chart: "draw", table: "draw", row: "draw" };
// Glide's own small companion: the circle from its line, with eyes that follow the work.
function mate() { const s = sv("svg", { class: "mate", viewBox: "0 0 44 44", width: 44, height: 44, "aria-hidden": "true" }), body = sv("g", { class: "body" }), eyes = sv("g", { class: "eyes" }), lids = sv("g", { class: "lids" }), glad = sv("g", { class: "glad" });
  lids.append(sv("circle", { cx: 17.5, cy: 19, r: 1.8 }), sv("circle", { cx: 26.5, cy: 19, r: 1.8 })); eyes.append(lids); glad.append(sv("path", { d: "M15 20 q2.5 -3.4 5 0" }), sv("path", { d: "M24 20 q2.5 -3.4 5 0" }));
  body.append(sv("path", { class: "grip", d: "M31.5 28.5 L38 35" }), sv("circle", { class: "face", cx: 22, cy: 19, r: 12.5 }), eyes, glad); s.append(sv("path", { class: "trail", d: "M4 39 C 10 34, 15 34, 21 39 S 33 44, 40 38", pathLength: 100 }), body); return s; }
let desk = null, model = null;
function openDesk(first) { const e = el("section", "desk"), now = el("p", "now"), what = el("b", "", first), more = el("span"), list = el("ol"), face = mate(), side = el("div"); e.id = "wait"; now.setAttribute("role", "status"); now.append(what, more); side.append(now, list); e.append(face, side);
  desk = { e, what, more, list, face, now: new Map(), log: [], t0: performance.now() }; return e; }
function paint() { if (!desk) return; const a = [...desk.now.values()].at(-1), d = a && DOING[a.kind]; if (!d) return; const s = T(d[0], d[1]);
  if (desk.what.textContent !== s) { desk.what.textContent = s; if (!still) desk.what.animate([{ opacity: 0, transform: "translateY(5px)" }, { opacity: 1, transform: "none" }], { duration: 200, easing: "ease-out" }); }
  desk.more.textContent = [a.n > 1 && d[4] ? `${a.n} ${T(d[4], d[5])}` : "", a.label].filter(Boolean).join(", "); desk.face.dataset.mood = MOOD[a.kind] || "write"; }
function tick(a) { const d = DOING[a.kind]; if (!desk || !d) return; const li = el("li", "", T(d[2], d[3]) + (a.n > 1 && d[4] ? `, ${a.n} ${T(d[4], d[5])}` : "")), k = sv("svg", { viewBox: "0 0 14 14", width: 14, height: 14, "aria-hidden": "true" }), p = sv("path", { d: "M2.5 7.5 L6 11 L12 3.5", pathLength: 20 }); k.append(p); li.prepend(k); desk.log.push(li.lastChild.textContent); desk.list.append(li);
  if (!still) { li.animate([{ opacity: 0, transform: "translateY(6px)" }, { opacity: 1, transform: "none" }], { duration: 220, easing: "ease-out" }); p.animate([{ strokeDashoffset: 20 }, { strokeDashoffset: 0 }], { duration: 260, delay: 80, fill: "backwards", easing: "ease-out" }); }
  while (desk.list.childElementCount > 3) desk.list.firstChild.remove(); }
function closeDesk(quiet) { if (!desk) return; [...desk.now.values()].forEach(a => { if (!quiet) tick(a); }); const { e, log, t0, face } = desk; desk = null; if (model) { model.remove(); model = null; }
  const bye = () => e.remove(); if (still || quiet || near) bye(); /* the sheet is measured now, so nothing may leave later */ else { e.id = ""; face.dataset.mood = "glad"; e.querySelector(".now").replaceChildren(el("b", "", T("Done", "C’est prêt"))); e.animate([{ opacity: 1 }, { opacity: 1, offset: .75 }, { opacity: 0 }], { duration: 1500 }).finished.then(bye, bye); }
  if (log.length > 1) { const d = el("details", "made"), l = el("ol"), s = Math.max(1, Math.round((performance.now() - t0) / 1000)); d.append(el("summary", "", T(`Made in ${s} s, ${log.length} steps`, `Fait en ${s} s, ${log.length} étapes`))); log.forEach(x => l.append(el("li", "", x))); d.append(l); root.append(d); } }
// Each block waits for the reader: it moves when it comes into view, in the way that fits what it is. Printing or Reduce Motion shows everything at once.
const views = new IntersectionObserver(es => es.forEach(x => { if (x.isIntersecting) reveal(x.target); }), { rootMargin: "0px 0px -32px 0px" });
const OUT = "cubic-bezier(.2,.7,.2,1)", rise = [{ opacity: 0, transform: "translateY(8px)" }, { opacity: 1, transform: "none" }], shown = [{ opacity: 0 }, { opacity: 1 }];
function show(e) { views.unobserve(e); e.classList.remove("later"); }
const showAll = () => root.querySelectorAll(".later").forEach(show);
// Nobody waits for a movement: the first scroll, press or key puts everything that is still arriving in its place.
let moving = 0;
function hurry() { if (performance.now() > moving) return; moving = 0; root.getAnimations({ subtree: true }).forEach(a => { if (a.effect?.getTiming().iterations !== Infinity) a.finish(); }); }
["wheel", "pointerdown", "keydown"].forEach(n => addEventListener(n, hurry, { capture: true, passive: true }));
function reveal(e) { show(e); if (still) return; moving = performance.now() + 1600; const run = (x, k, duration, delay = 0, more) => x.animate(k, { duration, delay, fill: "backwards", easing: OUT, ...more }), each = (q, k, ms, gap, from = 0) => { const all = [...e.querySelectorAll(q)]; gap = Math.min(gap, 480 / Math.max(1, all.length)); all.forEach((x, i) => run(x, k, ms, from + i * gap)); };
  if (e.dataset.sweep) { const p = el("i", "stroke"); p.append(el("b")); p.setAttribute("aria-hidden", "true"); e.classList.add("drawn"); e.prepend(p); setTimeout(() => { p.remove(); e.classList.remove("drawn"); }, 850); }
  if (e.dataset.t === "title") { e.querySelectorAll("h1").forEach(x => run(x, rise, 240)); each(".lede", rise, 240, 0, 80); return; }
  if (e.dataset.t === "heading") { run(e, [{ transform: "scaleX(0)" }, { transform: "none" }], 250, 0, { pseudoElement: "::before" }); run(e, shown, 220); return; }
  if (e.dataset.t === "facts") { e.querySelectorAll("dd span").forEach((x, i) => roll(x, 60 + i * 70)); each("dt, p", shown, 240, 40); return; }
  if (e.dataset.t === "steps") { e.querySelectorAll(".steps li").forEach((x, i) => { const at = Math.min(i * 90, 420); run(x, shown, 220, at); run(x, [{ transform: "scaleY(0)" }, { transform: "none" }], 260, at + 80, { pseudoElement: "::after" }); }); return; }
  run(e, e.dataset.sweep ? shown : rise, 220);
  e.querySelectorAll(".mark").forEach((x, i, all) => run(x, [{ transform: `scale${x.dataset.grow}(0)` }, { transform: "none" }], 250, 60 + i * Math.min(40, 280 / all.length)));
  e.querySelectorAll("svg .line, svg .wire").forEach((x, i) => { const n = x.getTotalLength?.() || 0; if (n && getComputedStyle(x).strokeDasharray === "none") run(x, [{ strokeDasharray: `${n} ${n}`, strokeDashoffset: n }, { strokeDasharray: `${n} ${n}`, strokeDashoffset: 0 }], 640, 80 + i * 60, { easing: "ease-in-out" }); });
  each("svg .val, svg .dot, svg .wash", shown, 220, 40, 240); each("svg .node, svg .nl", shown, 220, 40); each("tbody tr", shown, 220, 40, 60); }
addEventListener("beforeprint", () => { showAll(); root.querySelectorAll(".deeper").forEach(d => { d.dataset.shut ??= d.open ? "" : "1"; d.open = true; }); root.querySelectorAll(".model").forEach(m => m.paper(true)); });
addEventListener("afterprint", () => { root.querySelectorAll(".model").forEach(m => m.paper(false)); root.querySelectorAll(".deeper").forEach(d => { if (d.dataset.shut) d.open = false; delete d.dataset.shut; }); });

const PICTURES = ["chart", "scene", "flow", "explore"];
// The small sheet beside the user's window. Its steps are the marks on the screen, under the same numbers; the writer only adds words to them.
let near = false, lesson = null;
const stepOf = n => lesson && [...lesson.querySelectorAll("li")].find(l => l.dataset.n === String(n));
function addToSheet(b, e) { const old = root.querySelector(".quick"), fade = x => { if (!still) x.animate(rise, { duration: 240, easing: OUT }); };
  if (b.t === "steps" && lesson) { arr(b.items).forEach(i => { const l = stepOf(i.n); if (!l || !str(i.text)) return; l.querySelector("p")?.remove(); const p = rich(el("p"), i.text); l.append(p); fade(p); }); return true; }
  if (!e) return false; e.classList.add("block"); e.dataset.t = b.t;
  if (b.t === "title") { ownTitle(); if (b.sub) old?.remove(); root.prepend(e); fade(e); return true; }
  const w = document.getElementById("wait"); w ? w.before(e) : root.append(e); e.querySelectorAll(".plot").forEach(p => p.fit()); if (still) return true; e.classList.add("later"); views.observe(e); return true; }

// Puts a block on the page. The first picture under the title opens the page: wider, and straight on the paper.
function settle(e, kind, first) { e.classList.add("block"); e.dataset.t = kind; if (first && PICTURES.includes(kind)) { e.classList.add("opening"); e.dataset.sweep = 1; } if (kind === "title") e.dataset.sweep = 1; }
const opens = () => !root.querySelector(".block:not([data-t=title])");
// The request stands as the title until the page has its own.
const ownTitle = () => root.querySelector(".ask")?.remove();

window.glide = { beside(on) { near = !!on; root.classList.toggle("beside", near); },
  marks(list) { if (!lesson) { lesson = el("section", "block lesson"); lesson.append(el("ol", "steps")); const w = document.getElementById("wait"), q = root.querySelector(".quick, .ask, .block"); q ? q.after(lesson) : w ? w.before(lesson) : root.append(lesson); }
    arr(list).forEach(m => { const n = num(m.n); if (n == null) return; let l = stepOf(n); if (!l) { l = el("li"); l.dataset.n = n; l.append(el("strong")); lesson.firstChild.append(l); if (!still) l.animate(shown, { duration: 220 }); } l.firstChild.textContent = str(m.label); }); },
  tick(n) { const l = stepOf(n); if (!l || l.classList.contains("did")) return; l.classList.add("did"); l.setAttribute("aria-label", T("Done", "Fait")); const k = sv("svg", { viewBox: "0 0 14 14", class: "check", "aria-hidden": "true" }), p = sv("path", { d: "M2.5 7.5 L6 11 L12 3.5", pathLength: 20 }); k.append(p); l.append(k); if (!still) p.animate([{ strokeDashoffset: 20 }, { strokeDashoffset: 0 }], { duration: 260, easing: "ease-out" }); },
  current(n) { lesson?.querySelectorAll("li").forEach(l => l.classList.toggle("now-on", l.dataset.n === String(n))); },
  at(y) { const l = lesson && [...lesson.querySelectorAll("li")].find(l => { const r = l.getBoundingClientRect(); return y >= r.top && y < r.bottom; }); return l ? +l.dataset.n : 0; },
  row(n) { const l = stepOf(n); return l ? l.getBoundingClientRect().top + 14 : 0; },
  height() { return Math.ceil(root.offsetHeight); },
  step(s) { if (s && !desk && (s.kind === "change" || s.kind === "design")) this.wait(""); if (!desk || !s) return; const was = desk.now.get(s.id); if (s.end) { if (was && !s.failed) tick(was); desk.now.delete(s.id); return paint(); } if (!Object.hasOwn(DOING, s.kind)) return;
    if (was && (was.kind !== s.kind || s.kind === "search")) tick(was); desk.now.delete(s.id); desk.now.set(s.id, { kind: s.kind, n: num(s.n) || 0, label: str(s.label) }); paint();
    if (s.kind === "scene" && arr(s.parts).length) { try { if (model) model.push(tidy(s.parts)); else { model = scene({ ...tidy(s.head || {}), objects: tidy(s.parts), live: true }); if (model) { settle(model, "scene", opens()); if (!still) { model.classList.add("later"); views.observe(model); } root.querySelector(".quick")?.classList.add("small"); desk.e.before(model); } } } catch (x) { console.log("live model", String(x)); model?.remove(); model = null; } } },
  begin(title, french, ask) { canvases.forEach(g => g.getExtension("WEBGL_lose_context")?.loseContext()); canvases.clear(); model = null; desk = null; fr = !!french; lesson = null; document.documentElement.lang = fr ? "fr" : "en"; hideTip(); sheet = null; plain = []; root.classList.remove("wide"); root.replaceChildren(); if (ask) { const h = el("header", "ask"), t = heading1(ask); h.append(t); root.append(h); if (!still) t.animate(rise, { duration: 240, easing: OUT }); } this.wait(title); }, wait(t) { document.getElementById("wait")?.remove(); root.append(openDesk(t)); },
  quick(t) { if (root.querySelector(near ? '[data-t=title]' : '.block')) return; const d = el('div', 'quick'); d.append(el('span', 'eyebrow', T('Quick answer', 'Réponse rapide')), rich(el('p', 'lede'), nice(str(t)))); const a = root.querySelector('.ask'); near && !a ? root.prepend(d) : a ? a.after(d) : root.prepend(d); if (!still) d.animate(rise, { duration: 220, easing: OUT }); },
  design() { return root.querySelector("[data-t=design]")?.take || null; },
  sheet() { return sheet && sheet.out(); }, words() { return plain.join("\n\n"); },
  add(b) { let e = null; if (b && !RAW.has(b.t)) b = tidy(b); if (b && b.t !== "grid" && b.t !== "row" && b.t !== "design") note(b);
    if (b && b.t === "cards") { const last = [...root.querySelectorAll(".block")].at(-1); if (last && last.dataset.t === "cards") return cardsInto(last.querySelector(".cards"), b.items); }
    if (b && b.t === "todo" && retick(b)) return true; if (b && b.t === "row") { const ok = !!sheet && sheet.add(arr(b.c).map(str)); if (ok) this.step({ id: "list", kind: "row", n: (desk?.now.get("list")?.n || 0) + 1, label: str(arr(b.c)[0]).slice(0, 40) }); return ok; }
    // A design that is still being drawn, or was changed, takes its own place again.
    if (b && b.t === "design") { const old = root.querySelector("[data-t=design]"); if (old) { let e = null; try { e = BLOCKS.design(b); } catch (x) { console.log("design", String(x)); } if (!e) return false; settle(e, "design", false); old.replaceWith(e); e.querySelector(".room").fit(); return true; } }
    // The model that was built before the reader\u2019s eyes is the model of the page.
    if (b && b.t === "scene" && model && !b.more) { model.style.paddingBottom = ""; model.close(b); model = null; root.querySelector(".quick")?.remove(); return true; }
    try { e = b && Object.hasOwn(BLOCKS, b.t) ? BLOCKS[b.t](b) : null; } catch (x) { console.log("block", b && b.t, String(x)); } if ((near || lesson) && b) return addToSheet(b, e); if (!e) return false; settle(e, b.t, !b.more && opens()); if (e.querySelector("h1")) ownTitle(); root.querySelector(".quick")?.remove(); if (b.below && model) model.style.paddingBottom = "76px";      // room for the words that come under it, so nothing moves later
    const w = !b.below && model || document.getElementById("wait"); let deep = root.querySelector(".deeper");
    if (b.more) { if (!deep) { deep = el("details", "deeper"); deep.append(el("summary", "", T("More detail", "Plus de détails"))); w ? w.before(deep) : root.append(deep); } deep.append(e); } else if (deep && b.t !== "sources") deep.before(e); else w ? w.before(e) : root.append(e);
    e.querySelectorAll(".plot").forEach(p => p.fit()); if (b.t === "design") e.querySelector(".room").fit(); if (!still && b.t !== "grid" && b.t !== "design") { e.classList.add("later"); views.observe(e); } return true; },
  done(note) { closeDesk(!!note); sheet?.end(); if (note) root.append(el("p", "endnote", note)); } };
})();
