// Everything below the desktop: the thread in the margin, the marks, the talk key, the list, the curve and the stop line.
(() => {
  const I = window.Ink, fr = document.documentElement.lang === 'fr', $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)], now = () => performance.now() / 1000;
  const animate = (sec, f, end) => { if (I.still.matches) { f(1); end && end(); return; } const t0 = now(), tick = () => { const u = Math.min(1, (now() - t0) / sec); f(u); u < 1 ? requestAnimationFrame(tick) : end && end(); }; requestAnimationFrame(tick); };

  // ---- download ----
  const url = String(window.DOWNLOAD_URL || ''); if (/^https:\/\/[^\s]+$/.test(url)) {
    const a = $('[data-download]'); a.href = url; a.hidden = false; $$('[data-closed]').forEach(e => e.hidden = true); $('[data-open]').hidden = false; $('[data-get-note]').hidden = true; $('[data-get]').textContent = a.textContent;
  }
  // The language links keep the place on the page.
  $$('[data-lang]').forEach(a => { const base = a.getAttribute('href'); a.addEventListener('click', () => { a.href = base + location.hash; }); });

  // ---- marks on words, drawn when the pen passes ----
  const marks = $$('[data-mark]').map((el, seed) => { const s = I.svg('svg', { class: 'pen', 'aria-hidden': 'true' }, el), p = I.svg('path', {}, s); return { el, p, seed: seed + 2, done: false }; });
  const lineOf = m => {
    const w = m.el.offsetWidth, h = m.el.offsetHeight; if (m.el.dataset.mark === 'loop') return I.even(I.loop(2, h * .14, w - 4, h * .78, m.seed, 7), 150);
    const y = h * .985; return I.even(Array.from({ length: 40 }, (_, i) => { const u = i / 39; return [-4 + u * (w + 10), y + Math.sin(u * 2.7 + m.seed) * 2.4 - u * 3]; }), 90);
  };
  const paint = (m, u) => m.p.setAttribute('d', u <= 0 ? '' : I.outline(lineOf(m), v => m.el.dataset.mark === 'loop' ? I.press(v) * 1.05 : 1.6 + 2.6 * Math.sin(Math.PI * Math.min(1, v * .9 + .08)), I.inout(u)));
  const mark = m => { if (m.done) return; m.done = true; animate(m.el.dataset.mark === 'loop' ? .75 : .5, u => paint(m, u)); };

  // ---- the thread: one pen line that runs down the margin as you read ----
  const cv = document.createElement('canvas'); cv.className = 'thread'; cv.setAttribute('aria-hidden', 'true'); document.body.append(cv);
  let path = [], far = [], len = 0, goal = 0, raf = 0, wide = 0;
  function plan() {
    const left = $('.talk').getBoundingClientRect().left, from = $('.desk').getBoundingClientRect().bottom + scrollY + 10, last = $('.sign'), end = last.getBoundingClientRect().top + scrollY + 20; wide = left; path = []; far = [];
    if (left < 92) { cv.hidden = true; return; } cv.hidden = false;
    const mid = left - 46, loops = $$('main h2').map(h => h.getBoundingClientRect().top + scrollY + 26).filter(y => y > from + 200 && y < end - 200), x = y => mid + Math.sin(y / 210) * 13 + Math.sin(y / 97 + 1) * 5;
    path.push(...I.quad([left + 6, from - 30], [mid, from - 6], [x(from + 80), from + 80], 24)); let k = 0;
    for (let y = from + 84; y < end; y += 6) { if (k < loops.length && y >= loops[k]) { const x0 = x(y), r = 13; for (let i = 1; i <= 36; i++) { const a = i / 36 * Math.PI * 2; path.push([x0 + r * (Math.cos(a) - 1), y + r * Math.sin(a) + i / 36 * 6]); } k++; continue; } path.push([x(y), y]); }
    const tip = path[path.length - 1]; path.push(...I.quad(tip, [tip[0] + 4, end + 34], [last.getBoundingClientRect().left + 8, end + 34], 24));
    let sum = 0; far = path.map((p, i) => { if (i) sum += Math.hypot(p[0] - path[i - 1][0], p[1] - path[i - 1][1]); return sum; });
  }
  function reach() { const y = scrollY + innerHeight * .66; let i = path.findIndex(p => p[1] > y); if (i < 0) i = path.length - 1; goal = Math.max(goal, path.length ? far[i] : 0); }
  function thread() {
    raf = 0; if (!cv.hidden && path.length) {
      len = I.still.matches ? goal : Math.abs(goal - len) < .5 ? goal : len + (goal - len) * .11; const g = I.fit(cv, wide + 16, innerHeight), top = scrollY - 20, bot = scrollY + innerHeight + 20; g.translate(0, -scrollY);
      g.strokeStyle = I.color('accent'); g.lineCap = g.lineJoin = 'round'; g.lineWidth = 2; g.beginPath(); let pen = false, tip = path[0];
      for (let i = 0; i < path.length && far[i] <= len; i++) { tip = path[i]; if (tip[1] < top || tip[1] > bot) { pen = false; continue; } pen ? g.lineTo(...tip) : g.moveTo(...tip); pen = true; } g.stroke();
      if (len > 12 && len < far[far.length - 1] - 2) { g.fillStyle = g.strokeStyle; g.beginPath(); g.arc(tip[0], tip[1], 4, 0, 7); g.fill(); }
      if (len !== goal) raf = requestAnimationFrame(thread);
    }
  }
  const signature = $('.sign path'); let signed = false;
  function onScroll() {
    reach(); raf = raf || requestAnimationFrame(thread); const line = innerHeight * .74; for (const m of marks) if (!m.done && m.el.getBoundingClientRect().bottom < line) mark(m);
    if (!signed && $('.sign').getBoundingClientRect().top < innerHeight * .92) { signed = true; sign(); }
  }
  const signPts = (() => { const p = []; let x = 0, y = 0; for (let i = 0; i < 600; i++) { const s = (i + .5) / 600, a = -.06 + .2 * s * s + 2 * Math.PI / (1 + Math.exp(-(s - .71) / .043)); x += Math.cos(a); y += Math.sin(a); p.push([x + y * .4, y]); } const w = Math.max(...p.map(q => q[0])); return I.even(p.map(([a, b]) => [10 + a / w * 400, 66 - b / w * 400]), 260); })();
  function sign() { animate(1.15, u => signature.setAttribute('d', I.outline(signPts, v => (1 + 3.4 * Math.pow(Math.min(1, v / .35), .8)) * Math.pow(Math.max(0, Math.min(1, (1.01 - v) / .28)), .8) + .4, I.inout(u)))); }
  signature.setAttribute('d', ''); signature.setAttribute('class', 'pen-fill');
  const layout = () => { goal = goal && 0; plan(); reach(); len = Math.min(len, goal); for (const m of marks) if (m.done) paint(m, 1); onScroll(); };
  addEventListener('scroll', onScroll, { passive: true }); addEventListener('load', layout); addEventListener('inkchange', () => { raf = raf || requestAnimationFrame(thread); }); new ResizeObserver(layout).observe(document.body);

  // ---- hold the key ----
  (() => {
    const box = $('.hold'), c = $('canvas', box), key = $('.key', box), text = $('.hold-say', box), lines = fr ? ['Ouvre Notes', 'Descends un peu', 'Mets de la musique calme', 'Ouvre les réglages Bluetooth'] : ['Open Notes', 'Scroll down a little', 'Play some calm music', 'Open the Bluetooth settings'];
    let held = false, t0 = 0, off = -9, n = 0, speech = I.voice(lines[0]), id = 0; const N = 110;
    function draw() {
      id = 0; const w = box.clientWidth, g = I.fit(c, w, 120), s = now() - t0, calm = I.out((now() - off) / .5), lift = held ? Math.min(1, s / .12) : 1 - calm, loopS = s % (speech.end + .5), a = 24, b = w - 24;
      const p = Array.from({ length: N }, (_, i) => { const age = (N - 1 - i) / 62, v = s - age < 0 ? 0 : speech.level((s - age) % (speech.end + .5)); return [a + (b - a) * i / (N - 1), 66 - I.wave(s * 62 - (N - 1 - i)) * v * Math.min(1, i / 14) * 46 * lift]; });
      const col = I.mix(I.color('ink'), I.color('accent'), held ? 1 : 1 - calm); if (I.still.matches && held) p.forEach((q, i) => { q[1] = 66 - Math.sin(i * .55) * 14 * Math.min(1, i / 14); });
      I.stroke(g, p, col, u => 1.6 + 1.4 * u); g.fillStyle = col; g.beginPath(); g.arc(b, p[N - 1][1], 4.5, 0, 7); g.fill();
      if (held) { const words = speech.words.filter(x => x.t < loopS || s > speech.end).map(x => x.w).join(' '); if (words) say(words, true); }
      if ((held && !I.still.matches) || now() - off < .6) id = requestAnimationFrame(draw);
    }
    const say = (x, said) => { if (text.textContent !== x) text.textContent = x; text.classList.toggle('said', said); }, ask = () => { id = id || requestAnimationFrame(draw); };
    const down = () => { if (held) return; held = true; speech = I.voice(lines[n]); t0 = now(); key.classList.add('down'); say(fr ? 'J’écoute' : 'Listening', true); if (I.still.matches) say(lines[n], true); ask(); };
    const up = () => { if (!held) return; held = false; off = now(); key.classList.remove('down'); const enough = off - t0 > .45 || I.still.matches; say(enough ? (fr ? `« ${lines[n]} ». Lâché, donc il commence.` : `“${lines[n]}”. You let go, so it starts.`) : text.dataset.hint, enough); if (enough) n = (n + 1) % lines.length; ask(); };
    key.addEventListener('pointerdown', e => { if (e.button) return; key.setPointerCapture(e.pointerId); down(); }); ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(k => key.addEventListener(k, up)); key.addEventListener('contextmenu', e => e.preventDefault());
    key.addEventListener('keydown', e => { if (e.key === ' ' || e.key === 'Enter') { e.preventDefault(); down(); } }); key.addEventListener('keyup', e => { if (e.key === ' ' || e.key === 'Enter') up(); }); key.addEventListener('blur', up);
    let near = false; new IntersectionObserver(x => { near = x[0].isIntersecting; ask(); }).observe(box); addEventListener('keydown', e => { if (e.code === 'AltRight' && near) down(); }); addEventListener('keyup', e => { if (e.code === 'AltRight') up(); }); addEventListener('blur', up); addEventListener('inkchange', ask); new ResizeObserver(ask).observe(box);
  })();

  // ---- lines that draw themselves ----
  const trace = (paths, sec = .9, gap = .12) => paths.forEach((p, i) => { if (I.still.matches) return; const l = p.getTotalLength(); p.style.strokeDasharray = `${l} ${l}`; p.style.strokeDashoffset = l; animate(sec + i * gap, u => { p.style.strokeDashoffset = l * (1 - I.inout(i * gap ? (u * (sec + i * gap) - i * gap) / sec : u)); }, () => { p.style.strokeDasharray = p.style.strokeDashoffset = ''; }); });
  const whenSeen = (el, f, threshold = .35) => new IntersectionObserver((x, o) => { if (x[0].isIntersecting) { o.disconnect(); f(); } }, { threshold }).observe(el);
  const press1 = (all, b) => all.forEach(x => x.setAttribute('aria-pressed', x === b));

  // ---- three ways, one pen ----
  (() => {
    const box = $('.ways'), s = $('.flow', box), all = $$('button', box), end = $('.flow-end', box), lines = [48, 144, 240].map(y => { const d = `M4 ${y}C130 ${y} 120 144 236 144`; I.svg('path', { d }, s); return d; }), hot = I.svg('path', { class: 'hot' }, s), ring = I.svg('svg', { class: 'pen', 'aria-hidden': 'true' }, end), loop = I.svg('path', {}, ring);
    let at = 0, turn = 0, touched = false;
    function run(i) {
      at = i; const id = ++turn; press1(all, all[i]); hot.setAttribute('d', lines[i]); loop.setAttribute('d', ''); const l = hot.getTotalLength(), room = s.clientWidth / 300; hot.style.strokeDasharray = `${l * Math.max(1, room) * 1.4}`;
      animate(.7, u => { if (id === turn) hot.style.strokeDashoffset = l * Math.max(1, room) * 1.4 * (1 - I.inout(u)); }, () => id === turn && animate(.55, u => { if (id === turn) loop.setAttribute('d', I.outline(I.even(I.loop(0, 0, end.offsetWidth - 2, end.offsetHeight - 2, i + 1, 6), 120), v => I.press(v) * 1.05, I.inout(u))); }));
    }
    all.forEach((b, i) => { b.addEventListener('click', () => { touched = true; run(i); }); }); whenSeen(box, () => { run(0); if (!I.still.matches) [1, 2, 0].forEach((k, n) => setTimeout(() => { if (!touched) run(k); }, 1900 * (n + 1))); });
  })();

  // ---- what to ask ----
  const PIC = {
    poster: ['M58 14h84v122H58zM72 104h56M72 118h36', 'M100 32l8 17 19 2-14 13 4 19-17-10-17 10 4-19-14-13 19-2z'], curve: ['M30 128h140M100 20v116', 'M58 26c14 128 70 128 84 0'], note: ['M46 18h78l30 30v84H46zM124 18v30h30M62 48h40M66 72h58M62 96h72M62 114h48', 'M60 72c14-8 66-8 78 0-10 10-64 12-78 0'],
    report: ['M40 18h84v114H40zM54 36h40M54 54h56M54 88h56M54 106h34', 'M100 71h36M136 52a19 19 0 1 0 .1 0M149 86l16 18'], code: ['M26 22h148v106H26zM26 42h148M44 62l14 11-14 11M66 88h28', 'M112 96l12 14 28-34'],
    window: ['M30 28h140v96H30zM30 48h140M42 38h.1M52 38h.1M62 38h.1M52 68h56M52 84h84M52 100h40'], swap: ['M36 46h128M36 76h30M120 76h44M36 106h90', 'M72 80c14-9 26 4 40-9M76 62c10-10 24-10 32 0M108 52v11h-11'], folder: ['M28 24h26l8 8v32H28zM74 24h26l8 8v32H74zM120 24h26l8 8v32h-34z', 'M54 90h34l8 9h54v34H54zM100 70v14M93 78l7 7 7-7'], read: ['M44 16h80l18 18v100H44zM60 44h50M60 62h66M60 98h66M60 116h40', 'M58 81h70M150 92a16 16 0 1 0 .1 0M161 120l14 14'],
    hop: ['M20 36h64v72H20zM116 36h64v72h-64zM32 56h40M32 72h26M128 56h40M128 88h26', 'M52 28c20-24 76-24 96-2M138 25l11 2 2-11M148 118c-20 22-76 22-96 2'], calc: ['M58 14h84v122H58zM70 28h60v22H70zM74 70h.1M100 70h.1M126 70h.1M74 92h.1M100 92h.1M126 92h.1M74 114h.1M100 114h.1', 'M104 45v-10l-7 7h11M114 37c1-5 9-4 7 1l-7 7h8'], button: ['M56 56h88v36H56zM74 74h52', 'M48 78c-6-36 40-36 66-34 44 2 52 22 42 40-12 24-96 26-106-2-2-10 2-18 8-24'], switch: ['M34 40h70M34 75h54M34 110h64M128 28h30a12 12 0 0 1 0 24h-30a12 12 0 0 1 0-24M128 98h30a12 12 0 0 1 0 24h-30a12 12 0 0 1 0-24', 'M128 63h30a12 12 0 0 1 0 24h-30a12 12 0 0 1 0-24M157 70a5 5 0 1 0 .1 0'], scroll: ['M50 18h100v114H50zM66 38h60M66 54h68M66 70h40', 'M100 84v32M86 104l14 14 14-14'], keys: ['M28 48h62v56H28zM110 48h62v56h-62z', 'M50 72h18v14H50zM50 72a6 6 0 1 1 6-6v26a6 6 0 1 1-6-6h24a6 6 0 1 1-6 6V66a6 6 0 1 1 6 6zM150 67c-8-8-22-3-16 6 4 6 15 3 16 11 0 9-14 10-18 2'], back: ['M66 34h76v82H66zM82 56h44M82 74h44M82 92h26', 'M44 96C14 70 26 28 58 26M48 15l11 11-12 10'],
    tower: ['M100 12v14M96 26h8L122 132M96 26L78 132M90 66h20M84 98h32M88 132c2-18 22-18 24 0M66 132h68', 'M148 20v112M141 20h14M141 132h14'], plane: ['M24 118h152M44 104h.1M156 40h.1', 'M44 104c20-52 64-78 106-66M136 26l16 13-17 11'], cart: ['M30 30h16l14 66h76l14-48H52M70 116a7 7 0 1 0 .1 0M124 116a7 7 0 1 0 .1 0', 'M80 66l12 12 24-26'], music: ['M30 24h140v90H30zM60 132h80', 'M88 50v38l34-19z'], globe: ['M100 20a55 55 0 1 0 .1 0M46 75h108M100 20c-34 34-34 76 0 110M100 20c34 34 34 76 0 110', 'M112 84l34 13-15 6-6 15z'], engine: ['M26 38c40-14 96-14 142 8v58c-46 22-102 22-142 8zM54 34v82M84 32v86M118 34v80M26 75h142', 'M38 48l8 54M46 48l-8 54M66 44l6 62M74 44l-6 62'], chart: ['M34 20v106h136M58 126V84h20v42M94 126V62h20v64', 'M130 126V34h20v92'], planet: ['M100 40a35 35 0 1 0 .1 0M168 34a7 7 0 1 0 .1 0M24 112a4 4 0 1 0 .1 0', 'M68 90c-30 16-44 26-36 32 12 9 128-46 134-66 2-9-14-7-34 1'], map: ['M28 34l48-14 48 14 48-14v96l-48 14-48-14-48 14zM76 20v96M124 34v96', 'M44 98c10-24 22 4 34-18s26-8 40-30M118 34c-12 0-12 16 0 24 12-8 12-24 0-24'],
    chess: ['M66 128h68M72 116h56l-6-20c12-30-4-62-34-70l-4 14-22 24 6 10 22-6c0 14-16 18-14 48', 'M96 46h.1M150 128V96M138 108l12-13 12 13'], turn: ['M30 100h60', 'M90 100c44 0 46-14 46-56M122 58l14-15 14 15'], chat: ['M28 22h100v60H66l-18 16V82H28zM44 42h66M44 58h44', 'M92 104h80v32H92zM128 88v14M122 97l6 6 6-6'], mic: ['M86 20h28a0 0 0 0 1 0 0v50a14 14 0 0 1-28 0zM70 66c0 40 60 40 60 0M100 98v26M82 124h36', 'M40 42c-10 18-10 34 0 52M160 42c10 18 10 34 0 52'], ring: ['M26 34h148v92H26zM26 58h148M92 46h16M100 38v16M44 82h84M44 100h60', 'M80 46c0-26 40-26 41-1 0 26-41 26-41-3 1-10 6-15 12-19'], early: ['M22 118h156M86 30h84v64H86zM86 46h84', 'M22 60c6-3 8-20 14-20s6 40 12 40 6-32 12-32 5 14 12 12'], hidden: ['M30 26h140v98H30zM30 46h140', 'M78 66h44v38H78zM94 75v20l16-10z'], parts: ['M28 30h46v34H28zM126 30h46v34h-46zM76 100h48v34H76z', 'M76 46h46M114 38l9 8-9 8M52 68c0 30 8 46 20 48M148 68c0 30-8 46-20 48'], clock: ['M100 22a54 54 0 1 0 .1 0M100 30v5M100 117v5M54 76h5M141 76h5', 'M100 44v32l22 14'], table: ['M28 26h144v100H28zM28 50h144M28 76h144M28 101h144M112 26v100', 'M146 62v0M136 40l7-7 7 7M40 63h54M40 88h40M40 113h28'], again: ['M62 34h76v82H62zM78 56h44M78 74h30', 'M42 100C18 70 30 24 72 16M158 50c24 30 12 76-30 84M60 10l13 5-7 12M140 140l-13-5 7-12']
  };
  (() => {
    const list = $('.asks'), rows = $$('li', list), count = $('[data-count]'), find = $('#find'), more = $('[data-all]'), grid = $('.ask-grid'), look = $('.look'), words = $('[data-look]', look), watch = $('[data-look-watch]', look), small = matchMedia('(max-width:920px)'); let group = 'all', full = false, chosen = null, seen = false; more.textContent = more.textContent.replace('%', rows.length); $('.ask-tools').hidden = false; look.hidden = false; list.classList.add('wall'); grid.classList.add('live');
    const plain = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
    for (const r of rows) { const p = $('.say', r), b = document.createElement('button'); b.type = 'button'; b.className = 'say'; b.append(...p.childNodes); p.replaceWith(b); b.addEventListener('click', () => pick(r)); }
    const place = () => small.matches ? chosen.append(look) : grid.append(look);
    function pick(r) {
      chosen = r; for (const x of rows) { x.classList.toggle('now', x === r); $('.say', x).setAttribute('aria-pressed', x === r); } place(); words.textContent = $('.does', r).textContent; watch.hidden = !r.dataset.watch;
      const s = $('svg', look); s.textContent = ''; const [ink, clay] = PIC[r.dataset.p]; const p = [I.svg('path', { d: ink }, s)]; if (clay) p.push(I.svg('path', { d: clay, class: 'a' }, s)); if (seen) trace(p, .7, .35);
    }
    function sift() { const q = plain(find.value.trim()), few = group === 'all' && !q && !full; let n = 0, first = null; for (const r of rows) { const on = (group === 'all' || r.dataset.g === group) && (!q || q.split(/\s+/).every(w => plain(r.textContent).includes(w))); r.hidden = !on || (few && !('top' in r.dataset)); if (!r.hidden) { n++; first = first || r; } } more.hidden = !few; count.hidden = few; count.textContent = n ? (n === 1 ? count.dataset.one : count.dataset.many).replace('%', n) : count.dataset.none; if (first && (!chosen || chosen.hidden)) pick(first); }
    $$('[data-g]', $('.groups')).forEach((b, _, all) => b.addEventListener('click', () => { group = b.dataset.g; press1(all, b); sift(); })); find.addEventListener('input', sift); more.addEventListener('click', () => { full = true; sift(); $('.say', rows.find(x => !('top' in x.dataset))).focus({ preventScroll: true }); });
    $$('[data-say-in]').forEach((b, _, all) => b.addEventListener('click', () => { list.dataset.in = b.dataset.sayIn; press1(all, b); })); watch.addEventListener('click', e => Desk.play(chosen.dataset.watch, e.detail === 0)); small.addEventListener('change', place); sift(); whenSeen(look, () => { seen = true; pick(chosen); });
  })();

  // ---- the comparison: pick a topic, and the strokes are counted out ----
  (() => {
    const box = $('.compare'), all = $$('[data-topic]', box), topics = $$('.topic', box), done = new WeakSet(); $('.cmp-top', box).hidden = false; box.classList.add('live');
    const off = (e, x) => e.toggleAttribute('data-off', x);
    function count(svg) { if (done.has(svg)) return; done.add(svg); const p = $('.hit', svg), d = p.getAttribute('d').split(/(?=M)/); p.setAttribute('d', ''); const n = svg.parentNode.querySelector('.big'), total = +n.textContent; animate(.5 + d.length / 130, u => { const k = Math.round(d.length * u); p.setAttribute('d', d.slice(0, k).join('')); n.textContent = u < 1 ? k : total; }); }
    const watch = new IntersectionObserver(x => x.forEach(e => { if (e.isIntersecting) { watch.unobserve(e.target); count(e.target); } }), { threshold: .4 }); $$('.tally', box).forEach(s => watch.observe(s));
    function pick(b) { const t = b.dataset.topic, gaps = t === 'behind'; press1(all, b); box.classList.toggle('mixed', gaps); for (const s of topics) { const r = $$('[data-row]', s); r.forEach(x => off(x, gaps && !('behind' in x.dataset))); off(s, gaps ? !r.some(x => 'behind' in x.dataset) : s.dataset.in !== t); $$('.matrix', s).forEach(m => off(m, !$('[data-row]:not([data-off])', m))); } if (!I.still.matches) topics.filter(s => !s.hasAttribute('data-off')).forEach(s => trace($$('.v .mk :is(path,circle):not(.f)', s).slice(0, 60), .6, 0)); }
    all.forEach(b => b.addEventListener('click', () => pick(b))); pick(all[0]);
  })();

  // ---- the sketches of the three steps ----
  $$('.steps li').forEach((li, i) => { const p = $$('path', li); if (!I.still.matches) p.forEach(x => { x.style.opacity = 0; }); whenSeen(li, () => setTimeout(() => { p.forEach(x => { x.style.opacity = ''; }); trace(p, .8, .4); }, i * 220)); });

  // ---- where it stops: the line is sent out, and each time something else happens ----
  (() => {
    const box = $('.gate'), c = $('canvas', box), all = $$('[data-gate]', box), words = Object.fromEntries(all.map((b, i) => [b.dataset.gate, c.dataset.words.split('|')[i]])); let kind = 'pay', t0 = now(), id = 0, near = false; const cap = $$('[data-about]', box);
    $('.parts', box).hidden = c.hidden = false; box.classList.add('live');
    const path = pts => I.even(pts, 160), cut = (p, a, b) => { const n = p.length - 1, i = Math.round(a * n), j = Math.max(i + 2, Math.round(b * n)); return p.slice(Math.min(i, n - 2), Math.min(j, n) + 1); };
    function draw() {
      id = 0; const w = box.clientWidth, h = c.clientHeight, g = I.fit(c, w, h), s = I.still.matches ? 9 : now() - t0, y = h / 2, ink = I.color('ink'), clay = I.color('accent'), edge = I.color('edge'), small = w < 600; g.font = `${small ? 15 : 18}px -apple-system, system-ui, sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle';
      const bw = Math.max(small ? 96 : 150, g.measureText(words[kind]).width + (small ? 28 : 48)), bh = small ? 46 : 58, bx = w - bw - 22, gate = small ? bx - 46 : w * .62, wob = (x, a = 1) => Math.sin(x / 46) * 7 * a + Math.sin(x / 19 + 1) * 3 * a;
      const talk = u => 1 - I.inout((u - .1) / .35), way = to => Array.from({ length: 80 }, (_, i) => { const u = i / 79, x = 6 + (to - 6) * u; return [x, y + wob(x, talk(u)) * (small ? 1.2 : 2.4)]; }), lit = (p, a = 0, b = 1, col = clay) => I.stroke(g, cut(p, a, b), col, u => 2 + 2 * u);
      const button = (text, col = ink) => { g.strokeStyle = edge; g.lineWidth = 1.3; g.fillStyle = I.color('surface'); g.beginPath(); g.roundRect(bx, y - bh / 2, bw, bh, 10); g.fill(); g.stroke(); g.fillStyle = col; g.fillText(text, bx + bw / 2, y + 1); };
      const loop = (u, col = clay) => { const l = I.even(I.loop(bx, y - bh / 2, bw, bh, 3, 8), 120); if (u > .02) I.stroke(g, l.slice(0, Math.max(3, Math.round(120 * u))), col, v => I.press(v) * 1.2); };
      const head = p => { const e = p[p.length - 1]; g.fillStyle = clay; g.beginPath(); g.arc(e[0], e[1], 5.5, 0, 7); g.fill(); };
      if (kind === 'pay') { button(words.pay); const u = I.inout(s / .9), p = path(way(gate - 16)), post = I.out((s - .75) / .3); lit(p, 0, u); head(cut(p, 0, u)); if (post > 0) I.stroke(g, path([[gate + 2, y - 58 * post], [gate - 1, y], [gate + 3, y + 58 * post]]), ink, v => 3 + 1.6 * Math.sin(v * 3)); if (s > 1.1) { g.fillStyle = ink; g.font = `500 ${small ? 24 : 30}px ui-serif, "New York", Georgia, serif`; g.fillText('?', gate + 2, y - 78); } }
      if (kind === 'send') { button(words.send); const u = I.inout(s / .9), p = path(way(bx - 9)); lit(p, 0, u); loop(I.inout((s - .85) / .6)); }
      if (kind === 'secret') { button('••••••••', edge); const r = gate - 20, p = path([...way(r - 50).slice(0, 78), ...I.quad([r - 50, y], [r + 16, y], [r + 4, y - 44]), ...I.quad([r + 4, y - 44], [r - 14, y - 84], [r - 120, y - 74])]); lit(p, 0, I.inout(s / 1.4)); g.setLineDash([3, 7]); g.strokeStyle = edge; g.beginPath(); g.roundRect(bx - 14, y - bh / 2 - 14, bw + 28, bh + 28, 18); g.stroke(); g.setLineDash([]); }
      if (kind === 'page') { button(words.page); const u = I.out(s / .5), a = I.inout((s - .6) / .35), b = I.inout((s - .95) / .35); g.strokeStyle = edge; g.lineWidth = 1.5; g.beginPath(); for (let i = 0; i <= 60 * u; i++) { const x = bx - 10 - i / 60 * (bx - gate - 10), v = y + Math.sin(i * .5) * 8; i ? g.lineTo(x, v) : g.moveTo(x, v); } g.stroke(); if (a > 0) lit(path([[bx - 6, y - bh / 2 - 10], [bx + bw / 2, y + 2], [bx + bw + 8, y + bh / 2 + 10]]), 0, a); if (b > 0) lit(path([[bx + bw + 6, y - bh / 2 - 8], [bx + bw / 2, y - 1], [bx - 8, y + bh / 2 + 9]]), 0, b); I.stroke(g, path(way(gate * .55).map(q => [q[0], y])), ink, () => 2.2); }
      if (kind === 'undo') { const back = I.inout((s - 1.9) / 1), p = path(way(bx - 9)); button(words.undo); if (I.still.matches) lit(p, 0, .5); else { lit(p, 0, Math.max(.02, I.inout(s / .8) * (1 - back))); loop(I.inout((s - .7) / .5) * (1 - I.inout((s - 1.6) / .45))); } if (s > 1.5) { const k = I.out((s - 1.5) / .5), m = bx - 70; I.stroke(g, cut(path(I.quad([m, y - 26], [m - (small ? 50 : 110), y - 86], [m - (small ? 90 : 210), y - 30])), 0, k), ink, () => 2.4); if (k > .95) { const ax = m - (small ? 90 : 210), ay = y - 30; I.stroke(g, [[ax + 3, ay - 16], [ax, ay], [ax + 17, ay - 4]], ink, () => 2.4); } } }
      if (near && !I.still.matches && s < 3.2) id = requestAnimationFrame(draw);
    }
    const ask = () => { id = id || requestAnimationFrame(draw); }, pick = b => { kind = b.dataset.gate; t0 = now(); press1(all, b); cap.forEach(p => p.classList.toggle('on', p.dataset.about === kind)); ask(); };
    all.forEach(b => b.addEventListener('click', () => pick(b))); pick(all[0]); let first = true; new IntersectionObserver(x => { near = x[0].isIntersecting; if (near && first) { first = false; t0 = now(); } ask(); }, { threshold: .3 }).observe(box); addEventListener('inkchange', ask); new ResizeObserver(ask).observe(box);
  })();

  // ---- the curve ----
  (() => {
    const s = $('.plot'), r = $('#ratio'), out = $('[data-out]'), eff = x => 1 - Math.pow(x, -.4 / 1.4), small = innerWidth < 600, VW = small ? 380 : 640, VH = small ? 290 : 320, RX = VW - 32, SPAN = RX - 48, BY = VH - 50, X = x => 48 + (x - 1) / 59 * SPAN, Y = e => BY - e / .75 * (BY - 30); s.setAttribute('viewBox', `0 0 ${VW} ${VH}`); let grown = 0, seen = false;
    for (const e of [0, .25, .5, .75]) { I.svg('line', { class: 'ax', x1: 48, x2: RX, y1: Y(e), y2: Y(e) }, s); I.svg('text', { x: 40, y: Y(e) + 5, 'text-anchor': 'end' }, s).textContent = Math.round(e * 100) + (e ? (fr ? ' %' : '%') : ''); } for (const x of [1, 20, 40, 60]) I.svg('text', { x: X(x), y: BY + 24, 'text-anchor': 'middle' }, s).textContent = x;
    I.svg('text', { x: 48, y: 16 }, s).textContent = s.dataset.y; I.svg('text', { x: RX, y: BY + 44, 'text-anchor': 'end' }, s).textContent = s.dataset.x;
    const line = I.svg('path', { fill: I.color('accent') }, s), drop = I.svg('line', { stroke: I.color('ink'), 'stroke-width': 1, 'stroke-dasharray': '2 5' }, s), dot = I.svg('circle', { r: 8, 'stroke-width': 3 }, s), word = I.svg('text', { class: 'now' }, s), pts = I.even(Array.from({ length: 200 }, (_, i) => { const x = 1 + 59 * Math.pow(i / 199, 2); return [X(x), Y(eff(x))]; }), 160);
    function set() {
      const x = +r.value, e = eff(x), tip = pts[Math.round(grown * (pts.length - 1))], px = Math.min(X(x), tip[0]), v = px < X(x) ? 1 + (px - 48) / SPAN * 59 : x, py = Y(eff(v)); line.setAttribute('d', grown ? I.outline(pts, u => 2.4 + 1.4 * u, grown) : ''); line.setAttribute('fill', I.color('accent'));
      drop.setAttribute('stroke', I.color('ink')); for (const [k, q] of [['x1', px], ['x2', px], ['y1', py + 9], ['y2', BY]]) drop.setAttribute(k, q); dot.setAttribute('cx', px); dot.setAttribute('cy', py); dot.setAttribute('fill', I.color('paper')); dot.setAttribute('stroke', I.color('ink'));
      const p = Math.round(e * 100); word.textContent = p + (fr ? ' %' : '%'); word.setAttribute('x', px); word.setAttribute('y', py + (py < 60 ? 38 : -18)); word.setAttribute('text-anchor', px > RX - 40 ? 'end' : 'middle');
      const [a, b, c, d, f] = out.dataset.tpl.replace('%r', x).replace('%e', p).split(/<\/?b>/); out.textContent = ''; const b1 = document.createElement('b'), b2 = document.createElement('b'); b1.textContent = b; b2.textContent = d; out.append(a, b1, c, b2, f); r.setAttribute('aria-valuetext', `${x}, ${p}%`);
    }
    r.addEventListener('input', set); addEventListener('inkchange', set); set(); new IntersectionObserver((x, o) => { if (x[0].isIntersecting && !seen) { seen = true; o.disconnect(); animate(1.1, u => { grown = I.inout(u); set(); }); } }, { threshold: .35 }).observe(s);
    let hold = false; const move = e => { const b = s.getBoundingClientRect(); r.value = Math.round(1 + ((e.clientX - b.left) / b.width * VW - 48) / SPAN * 59); set(); }; s.addEventListener('pointerdown', e => { hold = true; s.setPointerCapture(e.pointerId); move(e); }); s.addEventListener('pointermove', e => hold && move(e)); ['pointerup', 'pointercancel'].forEach(k => s.addEventListener(k, () => { hold = false; }));
  })();

  // ---- the card at the till ----
  (() => { const p = $('[data-till]'), out = $('[data-till-say]'); $$('[data-a]', p).forEach(b => b.addEventListener('click', () => { out.textContent = b.dataset.a; p.classList.add('said'); })); })();

  // ---- escape twice ----
  (() => {
    const sec = $('.stop'), c = $('canvas', sec), keys = $('.escs', sec), caps = $$('span', keys), msg = $('.stop-row p', sec), again = $('[data-again]', sec); let seen = false, halt = 0, t0 = now(), once = -9, id = 0, frozen = 0;
    function draw() {
      id = 0; const w = sec.clientWidth, g = I.fit(c, w, 160), s = halt ? frozen : I.still.matches ? 2 : now() - t0, n = Math.max(120, Math.min(300, Math.round(w / 5))), q = halt ? I.out((now() - halt) / .55) : 0, k = i => i / (n - 1), far = I.clamp(s / 1.2), stopAt = .62;
      const p = Array.from({ length: n }, (_, i) => { const x = k(i) * w * far, z = x / 74; return [x, 80 - (Math.sin(z - s * 3.4) * .6 + Math.sin(z * .43 - s * 2.1 + 1) * .4) * 44 * (.6 + .4 * Math.sin(z * .17 + s)) * (1 - q)]; });
      const col = I.mix(I.color('night-accent'), I.color('night-ink'), q); I.stroke(g, p, col, u => 2 + 2.4 * u, 0.045 * q);
      if (!halt || q < 1) { const e = p[n - 1]; if (far < 1) { g.fillStyle = col; g.beginPath(); g.arc(e[0], e[1], 6, 0, 7); g.fill(); } }
      if (seen && (halt ? q < 1 : !I.still.matches)) id = requestAnimationFrame(draw);
    }
    const ask = () => { id = id || requestAnimationFrame(draw); };
    function stop() { if (halt) return; frozen = I.still.matches ? 2 : now() - t0; halt = now(); sec.dataset.stopped = 'true'; caps.forEach(x => x.classList.add('down')); msg.textContent = msg.dataset.halt; again.hidden = false; ask(); }
    function press() { if (halt) return; if (now() - once < .8) { once = -9; stop(); return; } once = now(); caps[0].classList.add('down'); setTimeout(() => { if (!halt) caps[0].classList.remove('down'); }, 800); }
    addEventListener('keydown', e => { if (e.key === 'Escape' && !e.repeat && seen && !(window.Desk && Desk.busy())) press(); });
    keys.addEventListener('click', e => { if (e.detail === 0) { once = now(); caps[0].classList.add('down'); setTimeout(press, 160); } else press(); });
    again.addEventListener('click', () => { halt = 0; t0 = now(); sec.dataset.stopped = 'false'; caps.forEach(x => x.classList.remove('down')); msg.textContent = msg.dataset.run; again.hidden = true; keys.focus({ preventScroll: true }); ask(); });
    new IntersectionObserver(x => { const was = seen; seen = x[0].isIntersecting; if (seen && !was && !halt) t0 = Math.max(t0, now() - 60); ask(); }).observe(sec); new ResizeObserver(ask).observe(sec);
    let first = true; new IntersectionObserver((x, o) => { if (x[0].isIntersecting && first) { first = false; if (!halt) t0 = now(); o.disconnect(); ask(); } }, { threshold: .3 }).observe(sec);
  })();

  // ---- will it run ----
  (() => { const f = $('.ready'), out = $('p[role=status]', f), all = $$('input', f); f.addEventListener('change', () => { out.textContent = all.every(x => x.checked) ? f.dataset.yes : f.dataset.left; }); })();
})();
