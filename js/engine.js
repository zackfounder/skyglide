// A jet engine you can turn. Every shape is worked out here and drawn with plain WebGL, no library and no model file.
(() => {
  const I = window.Ink, fr = document.documentElement.lang === 'fr', fig = document.querySelector('.engine'); if (!fig) return;
  const stage = fig.querySelector('.stage'), tagEl = fig.querySelector('.tag'), cv = document.createElement('canvas'), over = document.createElement('canvas');
  const gl = cv.getContext('webgl', { antialias: true, alpha: true, premultipliedAlpha: true }); if (!gl) return;

  // ---- shapes: x runs along the shaft, angle 0 is up ----
  const TAU = Math.PI * 2, rad = d => d * Math.PI / 180;
  const mesh = () => ({ p: [], n: [] });
  const cross = (a, b, c) => { const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], v = [c[0] - a[0], c[1] - a[1], c[2] - a[2]], n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]], l = Math.hypot(...n) || 1; return n.map(x => x / l); };
  function quad(m, a, b, c, d, na, nb, nc, nd) { if (!na) na = nb = nc = nd = cross(a, d, c); m.p.push(...a, ...d, ...c, ...a, ...c, ...b); m.n.push(...na, ...nd, ...nc, ...na, ...nc, ...nb); }
  const at = (x, r, t) => [x, r * Math.cos(t), r * Math.sin(t)];
  /** Turns a profile round the shaft. `side` is 1 for an outer skin and -1 for an inner one. */
  function skin(m, prof, a0, a1, side, seg = 56) {
    const nn = prof.map((_, i) => { const a = prof[Math.max(0, i - 1)], b = prof[Math.min(prof.length - 1, i + 1)], dx = b[0] - a[0], dr = b[1] - a[1], l = Math.hypot(dx, dr) || 1; return [-dr / l * side, dx / l * side]; });
    for (let j = 0; j < seg; j++) { const t0 = a0 + (a1 - a0) * j / seg, t1 = a0 + (a1 - a0) * (j + 1) / seg;
      for (let i = 0; i < prof.length - 1; i++) { const [x0, r0] = prof[i], [x1, r1] = prof[i + 1], N = (k, t) => [nn[k][0], nn[k][1] * Math.cos(t), nn[k][1] * Math.sin(t)], q = [[at(x0, r0, t0), N(i, t0)], [at(x0, r0, t1), N(i, t1)], [at(x1, r1, t1), N(i + 1, t1)], [at(x1, r1, t0), N(i + 1, t0)]]; if (side > 0) q.reverse(); quad(m, ...q.map(z => z[0]), ...q.map(z => z[1])); } }
  }
  function shell(m, outer, inner, a0, a1) {
    skin(m, outer, a0, a1, 1); skin(m, inner, a0, a1, -1);
    for (const [i, s] of [[0, 1], [outer.length - 1, -1]]) { const p = [outer[i], inner[i]]; for (let j = 0; j < 56; j++) { const t0 = a0 + (a1 - a0) * j / 56, t1 = a0 + (a1 - a0) * (j + 1) / 56, q = [at(...p[0], t0), at(...p[0], t1), at(...p[1], t1), at(...p[1], t0)]; if (s < 0) q.reverse(); quad(m, ...q); } }
    for (const [t, s] of [[a0, 1], [a1, -1]]) for (let i = 0; i < outer.length - 1; i++) { const q = [at(...outer[i], t), at(...inner[i], t), at(...inner[i + 1], t), at(...outer[i + 1], t)]; if (s < 0) q.reverse(); quad(m, ...q); }
  }
  function blades(m, n, x, r0, r1, chord, tw0, tw1, thick, seg = 3) {
    for (let k = 0; k < n; k++) { const t = TAU * k / n, ct = Math.cos(t), st = Math.sin(t), rows = [];
      for (let s = 0; s <= seg; s++) { const u = s / seg, r = r0 + (r1 - r0) * u, w = tw0 + (tw1 - tw0) * u, c = chord * (1 - .12 * u) / 2, h = thick * (1 - .5 * u) / 2, cx = Math.cos(w) * c, cz = Math.sin(w) * c, hx = -Math.sin(w) * h, hz = Math.cos(w) * h;
        rows.push([[cx + hx, cz + hz], [-cx + hx, -cz + hz], [-cx - hx, -cz - hz], [cx - hx, cz - hz]].map(([a, z]) => [x + a, r * ct - z * st, r * st + z * ct])); }
      for (let s = 0; s < seg; s++) for (let e = 0; e < 4; e++) { const f = (e + 1) % 4; quad(m, rows[s][e], rows[s][f], rows[s + 1][f], rows[s + 1][e]); }
      quad(m, ...rows[seg]); }
  }
  const cut0 = rad(128), cut1 = rad(364), curve = (pts, n = 14) => Array.from({ length: n + 1 }, (_, i) => { const u = i / n * (pts.length - 1), k = Math.min(pts.length - 2, Math.floor(u)), t = u - k, a = pts[Math.max(0, k - 1)], b = pts[k], c = pts[k + 1], d = pts[Math.min(pts.length - 1, k + 2)]; return [0, 1].map(j => .5 * (2 * b[j] + (c[j] - a[j]) * t + (2 * a[j] - 5 * b[j] + 4 * c[j] - d[j]) * t * t + (3 * b[j] - a[j] - 3 * c[j] + d[j]) * t * t * t)); });
  const parts = [];
  const part = (id, tone, move, spin, center, build) => { const m = mesh(); build(m); parts.push({ id, tone, move, spin, center, m }); };
  part('cowl', 'e1', [-2.3, 0, 0], 0, [-1.9, 1.7, 0], m => shell(m, curve([[-2.95, 1.66], [-2.6, 1.86], [-1.9, 1.9], [-1.1, 1.78], [-.45, 1.56]]), curve([[-2.95, 1.6], [-2.5, 1.53], [-1.9, 1.56], [-1.1, 1.58], [-.45, 1.52]]), cut0, cut1));
  part('fan', 'e3', [-1.35, 0, 0], .55, [-2.15, .95, .2], m => { blades(m, 20, -2.15, .42, 1.48, .46, rad(28), rad(62), .07, 5); skin(m, curve([[-2.95, .001], [-2.82, .16], [-2.5, .36], [-1.92, .46]]), 0, TAU, 1); skin(m, [[-1.92, .46], [-1.92, .001]], 0, TAU, 1); });
  part('case', 'e2', [0, -1.85, 0], 0, [.2, -1, 0], m => shell(m, curve([[-1.55, .98], [-1, 1.04], [-.3, .92], [.4, 1], [1, .98], [1.62, .98]]), curve([[-1.55, .93], [-1, .93], [-.3, .8], [.4, .9], [1, .9], [1.62, .92]]), cut0, cut1));
  part('comp', 'e4', [-.55, 0, 0], 1, [-.75, .72, .2], m => { skin(m, curve([[-1.5, .4], [-.8, .5], [-.12, .58]]), 0, TAU, 1); skin(m, [[-1.5, .001], [-1.5, .4]], 0, TAU, 1); skin(m, [[-.12, .58], [-.12, .001]], 0, TAU, 1); for (let i = 0; i < 7; i++) { const u = i / 6; blades(m, 26 + i * 3, -1.38 + u * 1.16, .38 + u * .18, .89 - u * .12, .13 - u * .035, rad(35), rad(50), .024, 1); } });
  part('burn', 'e3', [.35, 0, 0], 0, [.38, .7, .3], m => { const o = curve([[.02, .72], [.12, .82], [.4, .85], [.68, .8], [.8, .7]]), n = curve([[.02, .6], [.12, .47], [.4, .44], [.68, .5], [.8, .6]]); shell(m, o, n, cut0 - rad(26), cut1 + rad(4)); for (let k = 0; k < 14; k++) { const t = cut0 - rad(18) + (cut1 - cut0 + rad(18)) * k / 13, c = mesh(); skin(c, [[-.12, .001], [-.12, .035], [.06, .035]], 0, TAU, 1, 10); for (let i = 0; i < c.p.length; i += 3) { m.p.push(c.p[i], c.p[i + 1] + Math.cos(t) * .66, c.p[i + 2] + Math.sin(t) * .66); m.n.push(c.n[i], c.n[i + 1], c.n[i + 2]); } } });
  part('turb', 'e4', [1.25, 0, 0], 1, [1.22, .7, .2], m => { skin(m, curve([[.9, .5], [1.2, .48], [1.6, .4]]), 0, TAU, 1); skin(m, [[.9, .001], [.9, .5]], 0, TAU, 1); skin(m, [[1.6, .4], [1.6, .001]], 0, TAU, 1); for (let i = 0; i < 4; i++) blades(m, 30 + i * 2, .98 + i * .18, .47 - i * .02, .78 + i * .035, .13, rad(-42), rad(-54), .03, 1); });
  part('nozz', 'e2', [2.3, 0, 0], 0, [2.2, .75, .2], m => { shell(m, curve([[1.68, .97], [2.1, .92], [2.6, .72]]), curve([[1.68, .91], [2.1, .86], [2.6, .68]]), cut0, cut1); skin(m, curve([[1.68, .38], [2.1, .32], [2.5, .16], [2.86, .001]]), 0, TAU, 1); skin(m, [[1.68, .001], [1.68, .38]], 0, TAU, 1); });
  part('shaft', 'e5', [0, 0, 0], 1, [0, 0, 0], m => { skin(m, [[-2.6, .001], [-2.6, .1], [2.2, .1], [2.2, .001]], 0, TAU, 1, 20); });

  // ---- drawing ----
  const vs = `attribute vec3 p,n,h;uniform mat4 V;uniform vec3 mv;uniform float a,w;uniform vec2 px;uniform mat3 R;varying vec3 N;
  vec3 s(vec3 v){float c=cos(a),d=sin(a);return vec3(v.x,v.y*c-v.z*d,v.y*d+v.z*c);}
  void main(){N=R*s(n);vec4 q=V*vec4(s(p)+mv,1.);if(w>0.){vec4 e=V*vec4(s(p)+mv+s(h)*.02,1.);vec2 o=e.xy/e.w-q.xy/q.w;o/=px;float l=length(o);q.xy+=(l>1e-4?o/l:vec2(0.))*w*px*q.w;q.z+=.0008*q.w;}gl_Position=q;}`;
  const fs = `precision highp float;varying vec3 N;uniform vec3 c,k;uniform float w,d;void main(){if(w>0.){gl_FragColor=vec4(k,1.);return;}vec3 n=normalize(N);if(!gl_FrontFacing)n=-n;
  float l=dot(n,normalize(vec3(-.35,.8,.55)))*.5+.5;float t=.72+.2*smoothstep(.36,.4,l)+.16*smoothstep(.66,.7,l)+l*.06;gl_FragColor=vec4(min(c*t,vec3(1.)),1.);}`;
  const sh = (t, s) => { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); return x; }, pr = gl.createProgram();
  gl.attachShader(pr, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, fs)); gl.linkProgram(pr); if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) return; gl.useProgram(pr);
  const U = {}; for (const k of ['V', 'mv', 'a', 'w', 'px', 'R', 'c', 'k']) U[k] = gl.getUniformLocation(pr, k);
  for (const q of parts) { // the outline follows the average direction of all faces that meet in a point, so it never tears
    const { p, n } = q.m, sum = new Map(), key = i => `${p[i].toFixed(3)},${p[i + 1].toFixed(3)},${p[i + 2].toFixed(3)}`, h = new Float32Array(p.length);
    for (let i = 0; i < p.length; i += 3) { const k = key(i), s = sum.get(k) || [0, 0, 0]; s[0] += n[i]; s[1] += n[i + 1]; s[2] += n[i + 2]; sum.set(k, s); }
    for (let i = 0; i < p.length; i += 3) { const s = sum.get(key(i)), l = Math.hypot(...s) || 1; h[i] = s[0] / l; h[i + 1] = s[1] / l; h[i + 2] = s[2] / l; }
    q.count = p.length / 3; q.buf = [new Float32Array(p), new Float32Array(n), h].map(d => { const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, d, gl.STATIC_DRAW); return b; }); q.m = null;
  }
  const loc = ['p', 'n', 'h'].map(k => gl.getAttribLocation(pr, k)); loc.forEach(l => gl.enableVertexAttribArray(l)); gl.enable(gl.DEPTH_TEST);
  const hex = v => [1, 3, 5].map(i => parseInt(v.slice(i, i + 2), 16) / 255);

  let yaw = -.62, pitch = .3, vy = 0, vp = 0, open = 0, want = 0, spin = !I.still.matches, turn = 0, sel = 'fan', seen = false, raf = 0, last = 0, drag = null, fade = 0;
  stage.classList.add('live'); fig.classList.add('live'); stage.querySelector('img').replaceWith(cv); over.className = 'over'; stage.append(over); fig.querySelector('.engine-ui').hidden = false; tagEl.hidden = false;
  cv.tabIndex = 0; cv.setAttribute('role', 'img'); cv.setAttribute('aria-label', fr ? 'Réacteur en 3D. Tournez-le en le tirant, ou avec les flèches.' : 'Jet engine in 3D. Drag to turn it, or use the arrow keys.');
  const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) o[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k]; return o; };

  function draw(ms) {
    raf = 0; const dt = Math.min(.05, (ms - last) / 1000 || .016); last = ms; const w = stage.clientWidth, h = stage.clientHeight, d = Math.min(2, devicePixelRatio || 1); if (!w) return;
    if (cv.width !== Math.round(w * d) || cv.height !== Math.round(h * d)) { cv.width = Math.round(w * d); cv.height = Math.round(h * d); }
    if (!drag) { yaw += vy * dt; pitch += vp * dt; vy *= Math.exp(-3 * dt); vp *= Math.exp(-3 * dt); } pitch = I.clamp(pitch, -1.2, 1.2);
    open = I.still.matches || Math.abs(want - open) < .001 ? want : open + (want - open) * (1 - Math.exp(-9 * dt)); if (spin) turn += dt * 1.5; fade = Math.min(1, fade + dt * 5);
    const cy = Math.cos(yaw), sy = Math.sin(yaw), cp = Math.cos(pitch), sp = Math.sin(pitch), R = [cy, sp * sy, -cp * sy, 0, cp, sp, sy, -sp * cy, cp * cy];
    const f = 1 / Math.tan(rad(13)), asp = w / h, reach = 3.3 + open * 2.45, dist = Math.max(reach * f / asp * (.62 + .4 * Math.abs(cy)), (1.95 + open * 1) * f) + .6 + Math.max(0, 1.6 - asp) * 3, zn = 2, zf = 60, up = -.12 + open * .5;
    const P = [f / asp, 0, 0, 0, 0, f, 0, 0, 0, 0, (zf + zn) / (zn - zf), -1, 0, 0, 2 * zf * zn / (zn - zf), 0], V = mul(P, [R[0], R[1], R[2], 0, R[3], R[4], R[5], 0, R[6], R[7], R[8], 0, 0, up, -dist, 1]);
    gl.viewport(0, 0, cv.width, cv.height); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.uniformMatrix4fv(U.V, false, V); gl.uniformMatrix3fv(U.R, false, R); gl.uniform2f(U.px, 2 / w, 2 / h); gl.uniform3fv(U.k, hex(I.color(matchMedia('(prefers-color-scheme: dark)').matches ? 'night' : 'ink')));
    for (const q of parts) {
      const on = q.id === sel || (sel === 'comp' && q.id === 'none'); gl.uniform3fv(U.c, hex(I.color(on ? 'accent' : q.tone))); gl.uniform3fv(U.mv, q.move.map(v => v * open)); gl.uniform1f(U.a, turn * q.spin);
      q.buf.forEach((b, i) => { gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.vertexAttribPointer(loc[i], 3, gl.FLOAT, false, 0, 0); });
      gl.enable(gl.CULL_FACE); gl.cullFace(gl.FRONT); gl.uniform1f(U.w, 1.25); gl.drawArrays(gl.TRIANGLES, 0, q.count); gl.disable(gl.CULL_FACE); gl.uniform1f(U.w, 0); gl.drawArrays(gl.TRIANGLES, 0, q.count);
    }
    // The pen goes from the name to the part.
    const q = parts.find(x => x.id === sel), c = [...q.center.map((v, i) => v + q.move[i] * open), 1], e = [0, 1, 3].map(r => V[r] * c[0] + V[4 + r] * c[1] + V[8 + r] * c[2] + V[12 + r]), x = (e[0] / e[2] * .5 + .5) * w, y = (.5 - e[1] / e[2] * .5) * h;
    const tw = tagEl.offsetWidth, tx = I.clamp(x + (x < w * .5 ? -tw * .9 : tw * .1), 12, w - tw - 12), ty = 10; tagEl.style.left = tx + 'px'; tagEl.style.top = ty + 'px';
    const g = I.fit(over, w, h), a = [tx + tw / 2, ty + 34], b = [x, y], line = I.quad(a, [a[0] + (b[0] - a[0]) * .15, a[1] + (b[1] - a[1]) * .6], b, 40), col = I.color('ink'), k = I.still.matches ? 1 : I.out(fade);
    I.stroke(g, line.slice(0, Math.max(2, Math.round(39 * k))), col, u => 1 + .8 * u); if (k > .9) { g.beginPath(); g.fillStyle = I.color('surface'); g.arc(b[0], b[1], 5, 0, 7); g.fill(); g.lineWidth = 2; g.strokeStyle = col; g.stroke(); }
    if (seen && (spin || drag || Math.abs(vy) > .01 || Math.abs(vp) > .01 || open !== want || fade < 1)) ask();
  }
  const ask = () => { if (!raf && seen) { raf = requestAnimationFrame(draw); } };
  function pick(id) { sel = id; fade = 0; fig.querySelectorAll('[data-part]').forEach(b => { const on = b.dataset.part === id; b.setAttribute('aria-pressed', on); if (on) tagEl.textContent = b.textContent; }); fig.querySelectorAll('[data-about]').forEach(p => p.classList.toggle('on', p.dataset.about === id)); ask(); }
  fig.querySelectorAll('[data-part]').forEach(b => b.addEventListener('click', () => pick(b.dataset.part))); fig.querySelector('figcaption').setAttribute('aria-live', 'polite');
  fig.querySelector('#apart').addEventListener('input', e => { want = e.target.value / 100; ask(); });
  const sb = fig.querySelector('#spin'), label = () => { sb.textContent = spin ? sb.dataset.on : sb.dataset.off; sb.removeAttribute('aria-pressed'); }; label(); sb.addEventListener('click', () => { spin = !spin; label(); ask(); });
  cv.addEventListener('pointerdown', e => { if (e.button) return; drag = { x: e.clientX, y: e.clientY, t: e.timeStamp }; vy = vp = 0; cv.setPointerCapture(e.pointerId); ask(); });
  cv.addEventListener('pointermove', e => { if (!drag) return; const k = 5 / stage.clientWidth, dx = (e.clientX - drag.x) * k, dy = (e.clientY - drag.y) * k, dt = Math.max(8, e.timeStamp - drag.t) / 1000; yaw += dx; pitch = I.clamp(pitch + dy, -1.2, 1.2); vy = vy * .6 + dx / dt * .4; vp = vp * .6 + dy / dt * .4; drag = { x: e.clientX, y: e.clientY, t: e.timeStamp }; });
  const drop = e => { if (!drag) return; if (I.still.matches || e.timeStamp - drag.t > 90) vy = vp = 0; drag = null; ask(); }; cv.addEventListener('pointerup', drop); cv.addEventListener('pointercancel', drop);
  cv.addEventListener('keydown', e => { const m = { ArrowLeft: [-.18, 0], ArrowRight: [.18, 0], ArrowUp: [0, -.14], ArrowDown: [0, .14] }[e.key]; if (!m) return; e.preventDefault(); yaw += m[0]; pitch += m[1]; ask(); });
  cv.addEventListener('webglcontextlost', e => e.preventDefault());
  new IntersectionObserver(x => { seen = x[0].isIntersecting; ask(); }, { rootMargin: '80px' }).observe(stage); new ResizeObserver(ask).observe(stage); addEventListener('inkchange', ask); I.still.addEventListener('change', () => { if (I.still.matches) { spin = false; label(); } });
  pick('fan');
})();
