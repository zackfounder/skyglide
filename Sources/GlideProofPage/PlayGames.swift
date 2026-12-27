/// Four small games of our own. The rules live in plain JavaScript without a page, so that a test can play them too:
/// `tick`, `down` and `key` change a game, `shapes` says what to draw, `result` grades it. Time is in milliseconds, the field is 720 by 420.
enum PlayGames {
    static let names = ["light", "drift", "canal", "echo"]
    /// Not games to win: a count of hits in a minute, our own copy of a test shown in a clip, and a check that sound is heard.
    static let checks = ["squares", "bell"]
    static let titles = ["light": "Lamp", "drift": "Drift", "canal": "Canal", "echo": "Echo", "squares": "Squares", "bell": "Bell"]
    static let how = [
        "light": "A dark square turns green at random times. Click it as soon as it is green. Do not click while it is dark. It lights up 12 times.",
        "drift": "Discs drift across the field. Click every orange disc before it leaves. Never click a blue one. There are 12 orange discs.",
        "canal": "Your purple boat floats in a canal with four lanes. Red logs come down. Move with the left and right arrow keys and do not touch a log for 25 seconds.",
        "squares": "One of the squares is green. Click it, and the next one turns green at once. Click as many as you can in 60 seconds, and only green ones.",
        "bell": "Nothing is to be seen here. A short sound comes at random times. Press the space bar as soon as you hear it, and never without it. It sounds 12 times.",
        "echo": "The large tile at the top shows a colour. Click the small tile below that has the same colour. The colours change after each click. There are 12 rounds of at most 3 seconds.",
    ]
    static let script = """
    'use strict';
    function dice(seed) { let a = seed >>> 0; return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
    const W = 720, H = 420;
    const games = {
      light(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 12, times: [], n: 0, on: null, next: null, at: null };
        const plan = (t) => { g.on = null; g.next = t + 700 + rnd() * 1800; };
        g.tick = (t) => { if (g.next === null && g.on === null) plan(t);
          if (g.on === null && t >= g.next) { if (g.n >= g.rounds) return; g.n++; g.on = t; g.at = [60 + rnd() * 500, 40 + rnd() * 240]; g.next = null; }
          if (g.on !== null && t - g.on > 1500) { g.missed++; plan(t); } };
        g.at = [310, 160];
        g.down = (x, y, t) => { const inside = x >= g.at[0] && x <= g.at[0] + 100 && y >= g.at[1] && y <= g.at[1] + 100;
          if (g.on !== null && inside) { g.good++; g.times.push(t - g.on); plan(t); } else g.bad++; };
        g.key = () => {}; g.over = () => g.good + g.missed >= g.rounds;
        g.shapes = () => [{ k: 'rect', x: g.at[0], y: g.at[1], w: 100, h: 100, c: g.on !== null ? '#22a55b' : '#4a4640' }];
        g.pass = () => g.good >= 11 && g.bad === 0; return g;
      },
      drift(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 12, times: [], all: [], n: 0, sent: 0, next: 0, last: null };
        g.tick = (t) => { if (g.last === null) { g.last = t; g.next = t + 400; } const s = (t - g.last) / 1000; g.last = t;
          for (const d of g.all) { d.x += d.vx * s; d.y += d.vy * s; if (d.y < 26 || d.y > H - 26) d.vy = -d.vy; }
          g.all = g.all.filter(d => { const gone = d.x < -30 || d.x > W + 30; if (gone && d.c === 1) g.missed++; return !gone; });
          if (t >= g.next && g.sent < g.rounds) { const target = g.n % 3 !== 2, left = rnd() < 0.5, v = 110 + rnd() * 130; g.n++; if (target) g.sent++;
            g.all.push({ x: left ? -28 : W + 28, y: 50 + rnd() * (H - 100), vx: left ? v : -v, vy: (rnd() - 0.5) * 90, c: target ? 1 : 0, at: t }); g.next = t + 750 + rnd() * 700; } };
        g.down = (x, y, t) => { const i = g.all.findIndex(d => Math.hypot(d.x - x, d.y - y) <= 26); if (i < 0 || g.all[i].c === 0) { g.bad++; return; } g.good++; g.times.push(t - g.all[i].at); g.all.splice(i, 1); };
        g.key = () => {}; g.over = () => g.good + g.missed >= g.rounds;
        g.shapes = () => g.all.map(d => ({ k: 'circle', x: d.x, y: d.y, r: 26, c: d.c ? '#f08a24' : '#2f6fde' }));
        g.pass = () => g.good >= 10 && g.bad === 0; return g;
      },
      canal(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 1, times: [], lane: 1, logs: [], next: 0, last: null, from: null, end: false }, wide = W / 4;
        g.tick = (t) => { if (g.last === null) { g.last = t; g.from = t; g.next = t + 600; } const s = (t - g.last) / 1000; g.last = t; if (g.end) return;
          for (const l of g.logs) l.y += 190 * s; g.logs = g.logs.filter(l => { if (l.y > H) { g.good++; return false; } return true; });
          if (g.logs.some(l => l.lane === g.lane && l.y + 26 > 340 && l.y < 390)) { g.bad++; g.end = true; }
          if (t - g.from >= 25000) g.end = true;
          if (t >= g.next && t - g.from < 23000) { const a = Math.floor(rnd() * 4); g.logs.push({ lane: a, y: -26 }); if (rnd() < 0.5) g.logs.push({ lane: (a + 1 + Math.floor(rnd() * 3)) % 4, y: -26 }); g.next = t + 1050 + rnd() * 450; } };
        g.down = () => {}; g.key = (k) => { if (k === 'left') g.lane = Math.max(0, g.lane - 1); if (k === 'right') g.lane = Math.min(3, g.lane + 1); };
        g.over = () => g.end;
        g.shapes = () => [...[1, 2, 3].map(i => ({ k: 'rect', x: i * wide - 1, y: 0, w: 2, h: H, c: '#ddd6c8' })), ...g.logs.map(l => ({ k: 'rect', x: l.lane * wide + 30, y: l.y, w: 120, h: 26, c: '#c93a34' })), { k: 'rect', x: g.lane * wide + 62, y: 340, w: 56, h: 50, c: '#7d4fd0' }];
        g.pass = () => g.end && g.bad === 0; return g;
      },
      echo(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 12, times: [], since: null, tiles: [], want: 0 }, colours = ['#c93a34', '#22a55b', '#2f6fde', '#f08a24', '#7d4fd0', '#17a2b8'];
        const deal = (t) => { const c = colours.slice(); for (let i = c.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [c[i], c[j]] = [c[j], c[i]]; } g.tiles = c.slice(0, 4); let w; do { w = Math.floor(rnd() * 4); } while (g.tiles[w] === g.shown); g.want = w; g.shown = g.tiles[w]; g.since = t; };
        const count = () => g.good + g.bad + g.missed;
        g.tick = (t) => { if (g.since === null) deal(t); if (count() < g.rounds && t - g.since > 3000) { g.missed++; deal(t); } };
        g.down = (x, y, t) => { if (g.since === null || count() >= g.rounds) return; const i = [0, 1, 2, 3].find(i => x >= 60 + i * 160 && x <= 180 + i * 160 && y >= 270 && y <= 370); if (i === undefined) return;
          if (i === g.want) { g.good++; g.times.push(t - g.since); } else g.bad++; deal(t); };
        g.key = () => {}; g.over = () => count() >= g.rounds;
        g.shapes = () => g.since === null ? [] : [{ k: 'rect', x: 270, y: 30, w: 180, h: 140, c: g.tiles[g.want] }, ...g.tiles.map((c, i) => ({ k: 'rect', x: 60 + i * 160, y: 270, w: 120, h: 100, c }))];
        g.pass = () => g.good >= 11; return g;
      },
      squares(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 1, times: [], lit: null, at: null, from: null, end: false }, spot = (i) => [55 + (i % 4) * 170, 25 + Math.floor(i / 4) * 130];
        const next = (t) => { let i; do { i = Math.floor(rnd() * 12); } while (i === g.lit); g.lit = i; g.at = t; };
        g.tick = (t) => { if (g.from === null) { g.from = t; next(t); } if (t - g.from >= 60000) g.end = true; };
        g.down = (x, y, t) => { if (g.lit === null || g.end) return; const p = spot(g.lit); if (x >= p[0] && x <= p[0] + 100 && y >= p[1] && y <= p[1] + 100) { g.good++; g.times.push(t - g.at); next(t); } else g.bad++; };
        g.key = () => {}; g.over = () => g.end;
        g.shapes = () => Array.from({ length: 12 }, (_, i) => ({ k: 'rect', x: spot(i)[0], y: spot(i)[1], w: 100, h: 100, c: i === g.lit ? '#22a55b' : '#e9e3d6' }));
        g.pass = () => g.good > 0 && g.bad === 0; return g;
      },
      bell(rnd) {
        const g = { good: 0, bad: 0, missed: 0, rounds: 12, times: [], n: 0, on: null, next: null, rings: false };
        const plan = (t) => { g.on = null; g.next = t + 900 + rnd() * 1800; };
        g.tick = (t) => { if (g.next === null && g.on === null) { plan(t); g.next += 1000; } if (g.on === null && t >= g.next && g.n < g.rounds) { g.n++; g.on = t; g.next = null; g.rings = true; } if (g.on !== null && t - g.on > 1500) { g.missed++; plan(t); } };
        g.sound = () => { const r = g.rings; g.rings = false; return r; };
        g.down = () => {}; g.key = (k, t) => { if (k !== 'space') return; if (g.on !== null) { g.good++; g.times.push(t - g.on); plan(t); } else g.bad++; };
        g.over = () => g.good + g.missed >= g.rounds; g.shapes = () => []; g.pass = () => g.good >= 11 && g.bad === 0; return g;
      },
    };
    function make(name, seed) { const g = games[name](dice(seed)); g.result = () => ({ done: g.over(), reward: g.over() && g.pass() ? 1 : 0, good: g.good, bad: g.bad, missed: g.missed, rounds: g.rounds, reactions: g.times }); return g; }
    """

    /// The page itself: words, a button and a drawing, like any page. What is on the drawing is told to nobody.
    static func page(_ name: String, seed: Int) -> String { """
    <!doctype html><html lang="en"><head><meta charset="utf-8"><title>\(titles[name]!)</title><style>
    body { margin: 0; padding: 20px 20px; background: #f7f4ec; color: #24211d; font: 15px -apple-system, sans-serif; } h1 { font: 500 24px ui-serif, serif; margin: 0 0 6px; } p { margin: 0 0 12px; max-width: 700px; line-height: 1.45; }
    canvas { display: block; width: 720px; height: 420px; background: #fffdf8; outline: 1px solid #ddd6c8; } button { font: inherit; padding: 6px 18px; margin-bottom: 12px; } #says { display: inline-block; margin-left: 14px; }
    </style></head><body><h1>\(titles[name]!)</h1><p>\(how[name]!) When the round is over, the page says Finished.</p><button id="go">Start</button><span id="says"></span><canvas id="field"></canvas><script>
    \(script)
    const c = document.getElementById('field'), x = c.getContext('2d'), says = document.getElementById('says'), z = window.devicePixelRatio || 1; c.width = W * z; c.height = H * z; x.scale(z, z);
    let g = null; window.__state = () => JSON.stringify(Object.assign({ started: g !== null }, g ? g.result() : {}));
    let ears = null;
    function ring() { const t = ears.currentTime, o = ears.createOscillator(), v = ears.createGain(); o.frequency.value = 880; v.gain.setValueAtTime(0.2, t); v.gain.exponentialRampToValueAtTime(0.001, t + 0.15); o.connect(v); v.connect(ears.destination); o.start(t); o.stop(t + 0.16); }
    function draw() { x.clearRect(0, 0, W, H); for (const s of g.shapes()) { x.fillStyle = s.c; if (s.k === 'circle') { x.beginPath(); x.arc(s.x, s.y, s.r, 0, 7); x.fill(); } else x.fillRect(s.x, s.y, s.w, s.h); } }
    function frame() { if (g.over()) { x.clearRect(0, 0, W, H); says.textContent = 'Finished'; return; } g.tick(performance.now()); if (g.sound && g.sound()) ring(); draw(); requestAnimationFrame(frame); }
    document.getElementById('go').addEventListener('click', e => { if (g) return; e.target.blur(); e.target.disabled = true; g = make('\(name)', \(seed)); if (g.sound) ears = new AudioContext(); requestAnimationFrame(frame); });
    c.addEventListener('mousedown', e => { if (g && !g.over()) { const r = c.getBoundingClientRect(); g.down(e.clientX - r.left, e.clientY - r.top, performance.now()); } });
    document.addEventListener('keydown', e => { const k = { ArrowLeft: 'left', ArrowRight: 'right', ' ': 'space' }[e.key]; if (g && k && !e.repeat) { e.preventDefault(); g.key(k, performance.now()); } });
    </script></body></html>
    """ }
}
