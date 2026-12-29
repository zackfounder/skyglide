// The pen. The same line as in the app: thin where it lands, fuller as it goes, and never quite even.
(() => {
  const still = matchMedia('(prefers-reduced-motion: reduce)'), dark = matchMedia('(prefers-color-scheme: dark)');
  const root = document.documentElement, mem = {};
  dark.addEventListener('change', () => { for (const k in mem) delete mem[k]; dispatchEvent(new Event('inkchange')); });
  const color = n => mem[n] || (mem[n] = getComputedStyle(root).getPropertyValue('--' + n).trim());
  const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const mix = (a, b, t) => { const x = rgb(a), y = rgb(b); return `rgb(${x.map((v, i) => Math.round(v + (y[i] - v) * t))})`; };
  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const out = t => 1 - Math.pow(1 - clamp(t), 3), inout = t => { t = clamp(t); return t * t * (3 - 2 * t); };

  /** Points at equal distances along a line. */
  function even(p, n) {
    const far = [0]; for (let i = 1; i < p.length; i++) far.push(far[i - 1] + Math.hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]));
    const all = far[far.length - 1] || 1, o = []; let i = 0;
    for (let k = 0; k < n; k++) {
      const want = all * k / (n - 1); while (i < p.length - 2 && far[i + 1] < want) i++;
      const f = clamp((want - far[i]) / ((far[i + 1] - far[i]) || 1)); o.push([p[i][0] + (p[i + 1][0] - p[i][0]) * f, p[i][1] + (p[i + 1][1] - p[i][1]) * f]);
    }
    o.length_ = all; return o;
  }
  /** A loop drawn by hand round a box: it runs a little past its own start. Same seed, same loop. */
  function loop(x, y, w, h, seed = 1, pad = 8) {
    const k = 3.3 + clamp((Math.min(w, h) - 30) / 22, 0, 9), a0 = w / 2, b0 = h / 2; let a = a0 + pad + 1, b = b0 + pad;
    while (Math.pow(a0 / a, k) + Math.pow(b0 / b, k) > .82) { a++; b++; }
    const o = [], from = -Math.PI * (.66 + .03 * Math.sin(seed * 2.4));
    for (let i = 0; i <= 160; i++) {
      const u = i / 160, t = from + u * Math.PI * 2.14, c = Math.cos(t), n = Math.sin(t), d = 1.5 * Math.sin(2 * t + seed * 1.9) + 1.1 * Math.sin(3 * t + seed * 2.7) + (u - .35) * 5;
      o.push([x + a0 + Math.sign(c) * Math.pow(Math.abs(c), 2 / k) * (a + d), y + b0 + Math.sign(n) * Math.pow(Math.abs(n), 2 / k) * (b + d)]);
    }
    return o;
  }
  const quad = (a, c, b, n = 40) => Array.from({ length: n + 1 }, (_, i) => { const t = i / n, s = 1 - t; return [s * s * a[0] + 2 * s * t * c[0] + t * t * b[0], s * s * a[1] + 2 * s * t * c[1] + t * t * b[1]]; });
  const press = u => 1.1 + 2.1 * Math.pow(Math.sin(Math.PI * Math.min(1, u * 1.04 + .02)), .6) * (.85 + .15 * Math.cos(u * 9));

  /** The ink as a filled outline, for SVG. `upto` is how much of it is drawn. */
  function outline(p, width, upto = 1) {
    const n = Math.max(1, Math.round((p.length - 1) * upto)), l = [], r = [];
    for (let i = 0; i <= n; i++) {
      const a = p[Math.max(0, i - 1)], b = p[Math.min(p.length - 1, i + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, w = width(i / (p.length - 1)) / 2, x = -(b[1] - a[1]) / d * w, y = (b[0] - a[0]) / d * w;
      l.push(`${(p[i][0] + x).toFixed(1)} ${(p[i][1] + y).toFixed(1)}`); r.unshift(`${(p[i][0] - x).toFixed(1)} ${(p[i][1] - y).toFixed(1)}`);
    }
    return 'M' + l.join('L') + 'L' + r.join('L') + 'Z';
  }
  /** The ink on a canvas: a smooth curve through the points, filled as one shape so no joint shows. */
  const smooth = p => { const o = [p[0]], n = p.length - 1; for (let i = 0; i < n; i++) { const a = p[Math.max(0, i - 1)], b = p[i], c = p[i + 1], d = p[Math.min(n, i + 2)]; for (const t of [.25, .5, .75, 1]) o.push([0, 1].map(k => .5 * (2 * b[k] + (c[k] - a[k]) * t + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * t * t + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * t * t * t))); } return o; };
  function stroke(g, p, col, width, gap = 0) {
    if (gap > .004) { const n = p.length - 1; stroke(g, p.slice(0, Math.max(2, Math.floor(n * (.5 - gap)))), col, u => width(u * (.5 - gap))); return stroke(g, p.slice(Math.ceil(n * (.5 + gap))), col, u => width(.5 + gap + u * (.5 - gap))); }
    const q = smooth(p), n = q.length - 1, l = [], r = []; let nx = 0, ny = 1;
    for (let i = 0; i <= n; i++) { const a = q[Math.max(0, i - 1)], b = q[Math.min(n, i + 1)], x = b[0] - a[0], y = b[1] - a[1], d = Math.hypot(x, y); if (d > .01) { nx = -y / d; ny = x / d; } const w = width(i / n) / 2; l.push([q[i][0] + nx * w, q[i][1] + ny * w]); r.push([q[i][0] - nx * w, q[i][1] - ny * w]); }
    g.fillStyle = col; g.beginPath(); g.moveTo(...l[0]); for (const z of l) g.lineTo(...z); for (let i = n; i >= 0; i--) g.lineTo(...r[i]); g.closePath(); g.fill('nonzero');
    for (const i of [0, n]) { g.beginPath(); g.arc(q[i][0], q[i][1], width(i / n) / 2, 0, 7); g.fill(); }
  }
  function fit(c, w, h) {
    const d = Math.min(2, devicePixelRatio || 1); w = Math.round(w); h = Math.round(h);
    if (c.width !== Math.round(w * d) || c.height !== Math.round(h * d)) { c.width = Math.round(w * d); c.height = Math.round(h * d); c.style.width = w + 'px'; c.style.height = h + 'px'; }
    const g = c.getContext('2d'); g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h); return g;
  }
  /** How loud a sentence is at each moment: one bump per syllable, small rests between words. */
  function voice(text) {
    const beats = [], words = []; let t = .08;
    for (const w of text.split(' ')) {
      words.push({ w, t }); const n = clamp(Math.round(w.length / 2.7), 1, 5);
      for (let i = 0; i < n; i++) { beats.push([t, .55 + .45 * Math.abs(Math.sin(beats.length * 2.3 + w.length))]); t += .115; }
      t += .05;
    }
    const end = t + .1;
    return { words, end, level: s => { let v = 0; for (const [b, a] of beats) { const d = s - b; if (d > -.05 && d < .5) v = Math.max(v, a * (d < .04 ? clamp((d + .05) / .09) : Math.exp(-(d - .04) * 9))); } return v; } };
  }
  /** One height of the moving paper. `n` counts the levels ever drawn, so the wave travels with it. */
  const wave = n => Math.sin(n * .68) * .78 + Math.sin(n * .29 + 1) * .22;
  const svg = (tag, at = {}, parent) => { const e = document.createElementNS('http://www.w3.org/2000/svg', tag); for (const k in at) e.setAttribute(k, at[k]); parent && parent.append(e); return e; };
  window.Ink = { still, color, mix, clamp, out, inout, even, loop, quad, press, outline, stroke, fit, voice, wave, svg };
})();
