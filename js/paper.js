// The paper behind the page: slow contour lines, like a map drawn in thin ink. They lift under the pointer, follow the scroll a little,
// and take a drop of ink when a request runs. It stops while the tab is hidden or covered, and stands still with Reduce Motion.
(() => {
  const I = window.Ink, c = document.createElement('canvas'), covers = document.querySelectorAll('.ask, .stop'); c.className = 'paper-bg'; c.setAttribute('aria-hidden', 'true'); document.body.prepend(c);
  const CELL = 22, LEVELS = [-1.35, -.9, -.45, 0, .45, .9, 1.35], mouse = { x: 0, y: 0, tx: 0, ty: 0, up: 0, on: 0 }, trail = [], drops = [];
  let W = 0, H = 0, cols = 0, rows = 0, field = new Float32Array(0), id = 0, last = 0, clock = 40, scroll = scrollY;
  const now = () => performance.now() / 1000;
  function size() { W = innerWidth; H = innerHeight; cols = Math.ceil(W / CELL) + 2; rows = Math.ceil(H / CELL) + 2; field = new Float32Array(cols * rows); ask(); }
  const covered = () => { let y = 0; for (const e of covers) { const r = e.getBoundingClientRect(); if (r.top <= 0 && r.bottom >= innerHeight) y = 1; } return y; };
  /** The land: a few long waves, so the lines never close into busy patterns. */
  function land(t) {
    const oy = scroll * .22, sx = [], cx = []; for (let i = 0; i < cols; i++) { const x = i * CELL; sx[i] = Math.sin(x / 310 + t * .05); cx[i] = Math.cos(x / 530 - t * .04 + 1); }
    for (let j = 0; j < rows; j++) {
      const y = j * CELL + oy, a = Math.sin(y / 270 - t * .045), b = Math.cos(y / 420 + t * .03 + 2);
      for (let i = 0; i < cols; i++) {
        const x = i * CELL; let v = sx[i] * b + cx[i] * a + .55 * Math.sin((x + y * .8) / 240 + t * .06) + .35 * Math.sin((x * .6 - y) / 190 + 3);
        if (mouse.up > .01) { const dx = x - mouse.x, dy = j * CELL - mouse.y, d = (dx * dx + dy * dy) / 26000; if (d < 6) v += mouse.up * .75 * Math.exp(-d); }
        for (const p of drops) { const d = Math.hypot(x - p.x, j * CELL + scrollY - p.y) - p.r; if (d > -120 && d < 120) v += p.wave * Math.exp(-d * d / 2600); }
        field[j * cols + i] = v;
      }
    }
  }
  function contours(g) {
    g.beginPath();
    for (let j = 0; j < rows - 1; j++) for (let i = 0; i < cols - 1; i++) {
      const k = j * cols + i, a = field[k], b = field[k + 1], d = field[k + cols], e = field[k + cols + 1], lo = Math.min(a, b, d, e), hi = Math.max(a, b, d, e), x = i * CELL, y = j * CELL;
      for (const l of LEVELS) {
        if (l <= lo || l > hi) continue; const p = [];
        if (a < l !== b < l) p.push(x + (l - a) / (b - a) * CELL, y); if (b < l !== e < l) p.push(x + CELL, y + (l - b) / (e - b) * CELL);
        if (d < l !== e < l) p.push(x + (l - d) / (e - d) * CELL, y + CELL); if (a < l !== d < l) p.push(x, y + (l - a) / (d - a) * CELL);
        for (let q = 0; q + 3 < p.length; q += 4) { g.moveTo(p[q], p[q + 1]); g.lineTo(p[q + 2], p[q + 3]); }
      }
    }
    g.lineWidth = 1; g.strokeStyle = I.color('line'); g.stroke();
  }
  /** A drop of ink on wet paper: an uneven edge that creeps out, then dries away. */
  function spill(g, p, s) {
    const age = s - p.t0, grow = I.out(age / 2.6), dry = 1 - I.inout((age - 1.6) / 2.4); p.r = 60 + p.size * grow; p.wave = .8 * dry;
    g.fillStyle = I.color('accent');
    for (const [scale, alpha] of [[1, .04], [.8, .04], [.55, .06]]) {
      g.globalAlpha = alpha * dry; g.beginPath();
      for (let i = 0; i <= 90; i++) { const a = i / 90 * Math.PI * 2, w = 1 + .07 * Math.sin(a * 5 + p.seed) + .05 * Math.sin(a * 9 + p.seed * 2.1 + scale * 4) + .03 * Math.sin(a * 17 - p.seed), r = p.r * scale * w, x = p.x + Math.cos(a) * r * 1.35, y = p.y - scrollY + Math.sin(a) * r * .72; i ? g.lineTo(x, y) : g.moveTo(x, y); }
      g.fill();
    }
    g.globalAlpha = 1; return age < 4;
  }
  function pen(g, s) {
    while (trail.length && s - trail[0][2] > .7) trail.shift(); if (trail.length < 3) return; g.strokeStyle = I.color('accent'); g.lineCap = 'round';
    for (let i = 1; i < trail.length; i++) { const a = trail[i - 1], b = trail[i], left = 1 - (s - b[2]) / .7, fast = Math.hypot(b[0] - a[0], b[1] - a[1]); if (fast > 160) continue; g.globalAlpha = .5 * left; g.lineWidth = Math.max(.6, 3.4 - fast * .05) * left; g.beginPath(); g.moveTo(a[0], a[1]); g.lineTo(b[0], b[1]); g.stroke(); }
    g.globalAlpha = 1;
  }
  function draw() {
    id = 0; if (document.hidden) return; const s = now(), still = I.still.matches, quick = trail.length > 2 || drops.length || Math.abs(scrollY - scroll) > .5;
    if (covered()) { drops.length = trail.length = 0; return; }
    if (!still && s - last < (quick ? .015 : .032)) return ask(); const dt = Math.min(.1, s - last); last = s;
    if (!still) { clock += dt; const f = 1 - Math.exp(-dt * 7); mouse.x += (mouse.tx - mouse.x) * f; mouse.y += (mouse.ty - mouse.y) * f; mouse.up += (mouse.on - mouse.up) * f * .6; scroll += (scrollY - scroll) * f; } else scroll = 0;
    const g = I.fit(c, W, H); for (let i = drops.length - 1; i >= 0; i--) if (!spill(g, drops[i], s)) drops.splice(i, 1);
    land(clock); contours(g); if (!still) { pen(g, s); ask(); }
  }
  const ask = () => { id = id || requestAnimationFrame(draw); };
  if (matchMedia('(hover: hover) and (pointer: fine)').matches) {
    addEventListener('pointermove', e => { if (I.still.matches || e.pointerType === 'touch') return; if (!mouse.on && mouse.up < .05) { mouse.x = e.clientX; mouse.y = e.clientY; } mouse.on = 1; mouse.tx = e.clientX; mouse.ty = e.clientY; trail.push([e.clientX, e.clientY, now()]); if (trail.length > 90) trail.shift(); }, { passive: true });
    document.documentElement.addEventListener('pointerleave', () => { mouse.on = 0; });
  }
  addEventListener('inkrun', e => { if (I.still.matches) return; const r = e.detail.getBoundingClientRect(); drops.push({ x: r.left + r.width / 2, y: r.top + scrollY + r.height / 2, r: 60, wave: 0, size: Math.max(r.width, r.height) * .5, seed: Math.random() * 6, t0: now() }); if (drops.length > 2) drops.shift(); ask(); });
  addEventListener('resize', size); addEventListener('scroll', ask, { passive: true }); addEventListener('inkchange', ask); document.addEventListener('visibilitychange', ask); I.still.addEventListener('change', ask); size();
})();
