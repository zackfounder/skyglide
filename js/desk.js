// The desktop at the top of the page. A simulation: every window here is drawn, and nothing leaves the page.
(() => {
  const I = window.Ink, fr = document.documentElement.lang === 'fr', $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const hero = $('.hero'), desk = $('.desk'); if (!hero || !desk) return;
  const canvas = $('.hero-ink'), rule = $('.rule'), wrap = $('.try'), pill = $('.desk .pill'), slot = $('.pill-ink', pill), stateEl = $('[data-state]', pill), lineEl = $('[data-line]', pill), stopBtn = $('[data-stop]', pill), undoBtn = $('[data-undo]', pill), card = $('.card', pill), tags = $('.tags'), say = $('[data-say]'), front = $('[data-front]'), form = $('.ask-form'), input = $('#want');
  const T = n => $(`[data-t="${n}"]`, desk), t = (en, f) => fr ? f : en, N = 140;
  const W = { listening: t('Listening', 'J’écoute'), thinking: t('Thinking', 'Je réfléchis'), acting: t('Working', 'En cours'), approval: t('Needs your OK', 'Votre accord'), done: t('Done', 'Terminé'), idle: t('Simulation', 'Simulation') };
  const step = (n, of) => t(`${n} of ${of}`, `${n} sur ${of}`);

  // ---- the line -------------------------------------------------------------------------------------------
  const along = f => Array.from({ length: N }, (_, i) => f(i / (N - 1), i));
  let R = { kind: 'draw', t0: 0 }, M = { kind: 'tick', t0: -9, from: null }, kept = [], shownR = null, shownM = null, speech = null, raf = 0, base = { left: 0, top: 0, width: 0, height: 0 };
  const now = () => performance.now() / 1000;
  const box = el => { const r = el.getBoundingClientRect(); return { x: r.left - base.left, y: r.top - base.top, w: r.width, h: r.height }; };
  const mixP = (a, b, k) => a.map((p, i) => [p[0] + (b[i][0] - p[0]) * k(i), p[1] + (b[i][1] - p[1]) * k(i)]);
  const inPill = f => { const b = box(slot), y = b.y + b.h / 2 - 17; return along((u, i) => { const p = f(u, i); return [b.x + p[0], y + p[1]]; }); };
  const voiceAt = (s, i, reach) => { const age = (N - 1 - i) / 62; return I.wave(s * 62 - (N - 1 - i)) * speech.level(s - age) * Math.min(1, i / reach); };

  function rulePose(s) {
    const b = box(rule), w = box(wrap), y = b.y + b.h / 2, t1 = s - R.t0;
    if (R.kind === 'draw') { const k = I.still.matches ? 1 : I.inout(t1 / .9); return { p: along(u => [w.x + u * w.w * k, y]), clay: 0, dot: 1 }; }
    if (R.kind === 'voice') { const amp = b.h * .46, own = along((u, i) => [w.x + u * w.w, y - voiceAt(t1, i, 16) * amp]); return { p: R.from ? mixP(R.from, own, () => I.out(t1 / .15)) : own, clay: Math.min(1, t1 / .15), dot: 1.6 }; }
    if (R.kind === 'gather') { const k = i => I.inout((t1 - (1 - i / (N - 1)) * .16) / .42); return { p: mixP(R.from, thinking(s), k), clay: 1 - I.inout(t1 / .5), dot: 1 - I.out(t1 / .3), over: t1 > .6 }; }
    return null;
  }
  const thinking = s => { const f = I.still.matches ? .4 : s * 3; return inPill(u => [1 + u * 70, 17 - (Math.sin(u * 13 - f) * .62 + Math.sin(u * 23 - f * 1.4) * .38) * Math.sin(Math.PI * u) * 4.5]); };
  const tick = () => inPill(u => { if (u < .3) { const k = u / .3; return [3 + 7 * k, 18 + 7.5 * k]; } const k = (u - .3) / .7, m = 1 - k; return [m * m * 10 + 2 * m * k * 16.5 + k * k * 26, m * m * 25.5 + 2 * m * k * 15.5 + k * k * 8]; });
  function mainPose(s) {
    const t1 = s - M.t0; let own, o = { clay: 0, dot: 0 }, morph = .2;
    switch (M.kind) {
      case 'voice': own = inPill(u => { const back = (1 - u) * 47; return [1 + u * 67, 17 - I.wave(t1 * 34 - back) * speech.level(t1 - back / 34) * Math.min(1, u * 5) * 14]; }); o = { clay: 1, dot: .9 }; break;
      case 'thinking': own = thinking(s); break;
      case 'flat': own = inPill(u => [1 + u * 26, 17]); break;
      case 'tick': own = tick(); o.clay = 1 - I.clamp((t1 - .45) / .2); morph = .45; break;
      case 'go': {
        const r = box(M.el), lp = I.loop(r.x, r.y, r.w, r.h, M.seed, M.pad), sb = M.short && !M.go ? box(slot) : null, a = sb ? [sb.x + 34, sb.y + 17] : M.start, e = lp[0], mid = [(a[0] + e[0]) / 2 + (e[1] - a[1]) * .16, (a[1] + e[1]) / 2 - Math.abs(e[0] - a[0]) * .1];
        const all = I.even([...I.quad(a, mid, e), ...lp.slice(1)], 420), len = all.length_, ll = I.even(lp, 20).length_, way = 1 - ll / len, slow = I.still.matches;
        const head = slow ? (M.short ? way * .9 : 1) : M.short && !M.go ? way * .9 * I.inout(t1 / .6) : M.go ? way * .9 + (1 - way * .9) * I.inout((s - M.go) / .5) : I.inout(t1 / .8);
        const tail = slow ? (M.short ? 0 : way) : M.short && !M.go ? 0 : way * I.inout(((M.go ? s - M.go : t1 - .3)) / .5), at = u => { const x = (tail + (head - tail) * u) * 419, i = Math.min(418, Math.floor(x)), f = x - i; return [all[i][0] + (all[i + 1][0] - all[i][0]) * f, all[i][1] + (all[i + 1][1] - all[i][1]) * f]; };
        own = along(at); if (M.press) { const q = 1 - .09 * Math.sin(Math.PI * I.clamp((s - M.press) / .2)), cx = r.x + r.w / 2, cy = r.y + r.h / 2; own = own.map(p => [cx + (p[0] - cx) * q, cy + (p[1] - cy) * q]); }
        o = { clay: 1, dot: M.short && !M.go ? 1 : 0, wide: 1.25 }; break;
      }
      default: return null;
    }
    const k = I.still.matches || !M.from ? 1 : null; if (!k && t1 < morph) own = mixP(M.from, own, i => M.kind === 'tick' ? I.out((t1 / morph - (i / N) * .3) / .7) : I.out(t1 / morph));
    return { p: own, ...o };
  }
  function draw() {
    raf = 0; const h = hero.getBoundingClientRect(); base = h; const g = I.fit(canvas, h.width, h.height), s = now(), ink = I.color('ink'), clay = I.color('accent');
    const put = (q, w) => { const c = I.mix(ink, clay, q.clay); I.stroke(g, q.p, c, u => (w + w * .75 * u) * (q.wide || 1)); if (q.dot > .02) { const e = q.p[N - 1]; g.fillStyle = c; g.beginPath(); g.arc(e[0], e[1], (w + 1.6) * q.dot, 0, 7); g.fill(); } };
    for (const m of kept) { const b = box(m.el), l = I.even(I.loop(b.x, b.y, b.w, b.h, m.seed, m.pad), 120), u = I.still.matches ? 1 : I.inout((s - m.t0) / .5); I.stroke(g, l.slice(0, Math.max(2, Math.round(120 * u))), clay, v => I.press(v * u) * .95); }
    const r = rulePose(s); if (r) { shownR = r.p; put(r, 1.5); if (r.over) R = { kind: 'away' }; }
    const m = R.kind === 'gather' ? null : mainPose(s); if (m) { shownM = m.p; put(m, 1.4); }
    const age = s - M.t0, busy = R.kind === 'voice' || R.kind === 'gather' || (R.kind === 'draw' && s - R.t0 < 1) || M.kind === 'thinking' || age < 1.4 || (M.press && s - M.press < .4) || (M.go && s - M.go < .8) || kept.some(k => s - k.t0 < .7) || moving > s;
    if (busy && !(I.still.matches && M.kind === 'thinking' && age > .3)) ask();
  }
  let moving = 0; const ask = () => { raf = raf || requestAnimationFrame(draw); };
  const line = (kind, more = {}) => { M = { kind, t0: now(), from: M.kind === 'none' ? null : shownM, ...more }; ask(); };
  const ruleTo = (kind, more = {}) => { R = { kind, t0: now(), from: shownR, ...more }; ask(); };

  // ---- the pill -------------------------------------------------------------------------------------------
  let run = 0, playing = false, undo = null, answer = null;
  const gone = new Error('stopped');
  const wait = (ms, id = run) => new Promise((ok, no) => setTimeout(() => id === run ? ok() : no(gone), ms));
  function show(kind, text, detail) {
    pill.dataset.kind = kind; stateEl.textContent = W[kind] + (detail ? '  ' + detail : ''); lineEl.textContent = text; card.hidden = kind !== 'approval';
    stopBtn.hidden = !['listening', 'thinking', 'acting'].includes(kind); undoBtn.hidden = !(kind === 'done' && undo); kbds(0);
  }
  const kbds = n => $$('kbd', stopBtn).forEach((k, i) => k.classList.toggle('down', i < n));
  const win = (name, app) => { $$('.win', desk).forEach(w => w.classList.toggle('on', w.dataset.win === name)); front.textContent = app; moving = now() + .4; ask(); };
  async function go(el, seed = 1, o = {}) {
    line('go', { el, seed, pad: o.pad ?? 6, start: shownM ? shownM[N - 1] : [0, 0], short: o.short }); await wait(I.still.matches ? 500 : 860);
  }
  async function press(el) { M.press = now(); ask(); el.classList.add('down'); await wait(210); el.classList.remove('down'); }
  async function type(el, text, ms = 34) { for (let i = 1; i <= text.length; i++) { el.textContent = text.slice(0, i); if (!I.still.matches) await wait(ms); } }
  function done(text, back) { undo = back || null; show('done', text); line('tick'); if (touched) say.textContent = 'Simulation. ' + text; ruleTo('draw'); }
  function tag(el, n, text) {
    const d = document.createElement('div'), b = document.createElement('b'); d.className = 'tag'; b.textContent = n; d.append(b, text); tags.append(d);
    const e = el.getBoundingClientRect(), k = desk.getBoundingClientRect(), w = d.offsetWidth; let x = e.right - k.left + 18, y = e.top - k.top + e.height / 2 - 15;
    if (x + w > k.width - 8) { x = Math.max(8, Math.min(k.width - w - 8, e.left - k.left)); y = e.bottom - k.top + 16; } d.style.left = x + 'px'; d.style.top = y + 'px';
  }

  // ---- what it can show -------------------------------------------------------------------------------------
  const planets = [[t('Jupiter', 'Jupiter'), 11.2], [t('Saturn', 'Saturne'), 9.4], ['Uranus', 4], ['Neptune', 3.9], [t('Earth', 'Terre'), 1], ['Mars', .5]];
  async function bars() {
    const s = $('.bars', desk); s.textContent = ''; const rows = planets.map(([n, v], i) => {
      const y = i * 32 + 3; I.svg('text', { x: 78, y: y + 17, 'text-anchor': 'end' }, s).textContent = n; const r = I.svg('rect', { x: 90, y, width: 0, height: 23, rx: 3, ...(i === 0 && { class: 'lead' }) }, s), l = I.svg('text', { x: 98, y: y + 17 }, s); return { r, l, v };
    });
    const t0 = now(); for (;;) {
      const s1 = now() - t0; rows.forEach((q, i) => { const k = I.still.matches ? 1 : I.out((s1 - i * .07) / .6), w = Math.max(2, q.v / 11.2 * 380 * k); q.r.setAttribute('width', w.toFixed(1)); q.l.setAttribute('x', (98 + w).toFixed(1)); q.l.textContent = k > .97 ? q.v.toLocaleString(fr ? 'fr' : 'en') : ''; });
      if (s1 > 1.3 || I.still.matches) break; await wait(16);
    }
  }
  const files = () => ['i1', 'i2', 'i3'].map(T);
  const scenes = {
    notes: {
      say: t('Open Notes and write buy coffee', 'Ouvre Notes et écris acheter du café'), key: /note|coffee|caf|egg|œuf/i, set() { win('', 'Finder'); T('note').textContent = ''; },
      async play() {
        show('acting', t('Opening Notes', 'Ouverture de Notes'), step(1, 2)); await go(T('d-notes')); await press(T('d-notes')); win('notes', 'Notes'); await wait(420);
        show('acting', t('Writing in Saturday', 'Écriture dans Samedi'), step(2, 2)); await go(T('note'), 2, { pad: 4 }); await type(T('note'), t('Buy coffee', 'Acheter du café')); await wait(240);
        done(t('Wrote it in Notes', 'C’est écrit dans Notes'), () => { T('note').textContent = ''; });
      }
    },
    form: {
      say: t('Fill in this form for Sam', 'Remplis ce formulaire pour Sam'), key: /form|fill|rempli|email|e-mail|sam/i, set() { win('form', t('Browser', 'Navigateur')); ['f1', 'f2', 'f3'].forEach(k => T(k).textContent = ''); },
      async play() {
        const v = ['Sam', 'sam@example.com', t('Thursday', 'Jeudi')], l = [t('Name', 'Nom'), t('Email', 'E-mail'), t('Evening', 'Soirée')];
        for (let i = 0; i < 3; i++) { const e = T('f' + (i + 1)); show('acting', t('Filling in ', 'Je remplis ') + l[i], step(i + 1, 3)); await go(e, i + 1, { pad: 4 }); await type(e, v[i], 26); await wait(120); }
        done(t('Filled in. You did not ask to send it, so it is waiting.', 'C’est rempli. Vous n’avez pas demandé de l’envoyer, il attend.'), () => ['f1', 'f2', 'f3'].forEach(k => T(k).textContent = ''));
      }
    },
    page: {
      say: t('Show me how big the planets are', 'Montre-moi la taille des planètes'), key: /planet|planèt|chart|graph|compare|compar|page|explain|expliqu/i, set() { win('', 'Finder'); },
      async play() { show('acting', t('Drawing the page', 'Je dessine la page'), ''); $('.bars', desk).textContent = ''; await wait(500); win('page', 'Skyglide'); await wait(300); await bars(); await wait(200); done(t('Jupiter is about 11 times as wide as Earth', 'Jupiter est environ 11 fois plus large que la Terre')); }
    },
    files: {
      say: t('Put the invoices in a new folder', 'Mets les factures dans un nouveau dossier'), key: /invoice|facture|folder|dossier|file|fichier/i, set() { win('files', 'Finder'); T('folder').classList.remove('there'); files().forEach(f => { f.style.transform = f.style.opacity = ''; f.classList.remove('sel'); }); },
      async play() {
        for (const [i, f] of files().entries()) { show('acting', t('Choosing the invoices', 'Je choisis les factures'), step(1, 3)); await go(f, i + 1, { pad: 0 }); f.classList.add('sel'); }
        show('acting', t('New folder: Invoices', 'Nouveau dossier : Factures'), step(2, 3)); const d = T('folder'); d.classList.add('there'); await go(d, 4, { pad: 0 });
        show('acting', t('Moving 3 files', 'Je déplace 3 fichiers'), step(3, 3)); const b = d.getBoundingClientRect();
        for (const f of files()) { const a = f.getBoundingClientRect(); f.style.transform = `translate(${b.left - a.left}px,${b.top - a.top}px) scale(.4)`; f.style.opacity = 0; await wait(110); } await wait(560);
        done(t('Moved 3 files to Invoices', '3 fichiers déplacés vers Factures'), () => { files().forEach(f => { f.style.transform = f.style.opacity = ''; f.classList.remove('sel'); }); d.classList.remove('there'); });
      }
    },
    shop: {
      say: t('Buy the blue mug', 'Achète la tasse bleue'), key: /buy|mug|achèt|achet|tasse|order|command|pay/i, set() { win('shop', t('Browser', 'Navigateur')); desk.classList.add('side'); },
      async play(byHand) {
        const e = T('pay'); show('acting', t('Going to the button', 'Je vais au bouton'), step(1, 1)); await go(e, 2, { short: true });
        $('[data-ctitle]', card).textContent = t('Pay or order this?', 'Payer ou commander ?'); $('dl', card).textContent = '';
        for (const [k, v] of [['Total', t('€18.50', '18,50 €')], [t('Delivery', 'Livraison'), t('€4.50', '4,50 €')], ['Site', 'cups.example']]) { const d = document.createElement('div'), a = document.createElement('dt'), c = document.createElement('dd'); a.textContent = k; c.textContent = v; d.append(a, c); $('dl', card).append(d); }
        $('[data-cwarn]', card).textContent = ''; $('[data-yes]', card).textContent = t('Pay', 'Payer'); $('[data-no]', card).textContent = t('Do not do it', 'Ne pas le faire');
        show('approval', t('It stops before the button', 'Il s’arrête avant le bouton')); say.textContent = t('Simulation. Skyglide asks: pay or order this?', 'Simulation. Skyglide demande : payer ou commander ?'); if (byHand) $('[data-no]', card).focus({ preventScroll: true });
        const id = run, yes = await new Promise(r => { answer = r; }); answer = null; if (id !== run) throw gone;
        if (!yes) return done(t('Nothing pressed, nothing paid', 'Rien n’est pressé, rien n’est payé'));
        show('acting', t('Pressing Order and pay', 'J’appuie sur Commander et payer'), step(1, 1)); M.go = now(); ask(); await wait(620); await press(e); done(t('This is a simulation, so nothing was bought', 'Ceci est une simulation, rien n’a été acheté'));
      }
    },
    show: {
      say: t('Show me how to add a tab', 'Montre-moi comment ajouter un onglet'), key: /tab|onglet|show me how|comment|circle|entoure/i, set() { win('show', t('Browser', 'Navigateur')); },
      async play() {
        show('acting', t('Marking the buttons', 'Je marque les boutons'), ''); kept.push({ el: T('plus'), seed: 1, pad: 5, t0: now() }); ask(); await wait(520); tag(T('plus'), 1, t('Press the plus', 'Appuyez sur le plus')); await wait(360);
        kept.push({ el: T('addr'), seed: 2, pad: 4, t0: now() }); ask(); await wait(520); tag(T('addr'), 2, t('Type an address', 'Tapez une adresse')); await wait(300);
        done(t('Your turn. It only points, you press. New in Skyglide.', 'À vous. Il montre, vous appuyez. Nouveau dans Skyglide.'));
      }
    }
  };
  async function play(name, byHand) {
    const s = scenes[name]; const id = ++run; playing = true; undo = null; if (answer) answer(false); answer = null;
    $$('[data-scene]', wrap).forEach(b => b.classList.toggle('now', b.dataset.scene === name));
    kept = []; tags.textContent = ''; desk.classList.remove('side'); s.set(); speech = I.voice(s.say);
    try {
      show('listening', t('Go ahead', 'Allez-y')); if (R.kind === 'away' || R.kind === 'gather') shownR = null; ruleTo('voice'); line('voice');
      if (I.still.matches) { lineEl.textContent = s.say; await wait(900, id); }
      else { let heard = '', last = 0; for (const w of speech.words) { await wait((w.t - last + .06) * 1000 - (last ? 0 : 0), id); last = w.t + .06; heard += (heard ? ' ' : '') + w.w; lineEl.textContent = heard; } await wait((speech.end - last) * 1000 + 160, id); }
      show('thinking', s.say); dispatchEvent(new CustomEvent('inkrun', { detail: desk })); ruleTo('gather'); M = { kind: 'thinking', t0: now(), from: null }; await wait(I.still.matches ? 400 : 1050, id);
      await s.play(byHand);
    } catch (e) { if (e !== gone) throw e; } finally { if (id === run) playing = false; }
  }
  function stop() {
    if (!playing) return false; run++; playing = false; const a = answer; answer = null; if (a) a(false); undo = null; kept = []; tags.textContent = '';
    show('done', t('Stopped. Nothing more happens.', 'Arrêté. Plus rien ne se passe.')); stateEl.textContent = ''; line('flat'); ruleTo('draw'); say.textContent = lineEl.textContent; return true;
  }

  // ---- hands on ---------------------------------------------------------------------------------------------
  let touched = false;
  const start = (name, b) => { touched = true; const r = desk.getBoundingClientRect(); if (r.top + r.height * .6 > innerHeight || r.bottom < 200) rule.scrollIntoView({ block: 'start', behavior: I.still.matches ? 'auto' : 'smooth' }); play(name, b); };
  $$('[data-scene]').forEach(b => { b.hidden = false; b.addEventListener('click', e => start(b.dataset.scene, e.detail === 0)); });
  form.addEventListener('submit', e => {
    e.preventDefault(); const q = input.value.trim(); touched = true; if (!q) { input.focus(); return; }
    const hit = Object.keys(scenes).reverse().find(k => scenes[k].key.test(q)); if (hit) { input.value = ''; return start(hit, true); }
    run++; playing = false; undo = null; kept = []; tags.textContent = ''; show('idle', t('This page only knows the requests next to the box. The real app would send yours to Claude.', 'Cette page ne connaît que les demandes à côté du champ. La vraie app enverrait la vôtre à Claude.')); line('flat'); if (R.kind !== 'draw') ruleTo('draw'); say.textContent = lineEl.textContent;
  });
  stopBtn.addEventListener('click', stop);
  undoBtn.addEventListener('click', () => { const u = undo; undo = null; if (u) u(); show('done', t('Put back as it was', 'Remis comme avant')); line('flat'); say.textContent = lineEl.textContent; });
  $('[data-yes]', card).addEventListener('click', () => answer && answer(true)); $('[data-no]', card).addEventListener('click', () => answer && answer(false));
  let esc = 0; addEventListener('keydown', e => {
    if (e.key !== 'Escape' || e.repeat || !playing) return; if (answer) { answer(false); return; }
    if (now() - esc < .8) { esc = 0; if (stop()) e.stopImmediatePropagation(); } else { esc = now(); kbds(1); setTimeout(() => kbds(0), 800); }
  });
  addEventListener('resize', ask); addEventListener('inkchange', ask); addEventListener('load', ask); new ResizeObserver(ask).observe(pill);
  R.t0 = now(); ask();
  setTimeout(() => { if (!touched && scrollY < 200 && !I.still.matches && !document.hidden) play('notes'); }, 1500);
  window.Desk = { play: start, busy: () => playing };
})();
