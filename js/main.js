// OWNER: Agent 1. Game loop, physics, zombie AI, waves, lighting and drawing.
(function () {
'use strict';
const C = window.CONTENT, A = window.AUDIO, MAP = C.map;
const $ = id => document.getElementById(id);
const cv = $('game'), cx = cv.getContext('2d');
const TAU = Math.PI * 2;
const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (v, a, b) => v < a ? a : v > b ? b : v;
const pick = a => a[Math.floor(Math.random() * a.length)];
const angDiff = (a, b) => { let d = (b - a) % TAU; if (d > Math.PI) d -= TAU; if (d < -Math.PI) d += TAU; return d; };
const calm = window.matchMedia && matchMedia('(prefers-reduced-motion:reduce)').matches;

/* ---------- screen ---------- */
let W = 0, H = 0, dpr = 1, zoom = 1;
const light = document.createElement('canvas'), lx = light.getContext('2d');
function resize() {
  dpr = Math.min(window.devicePixelRatio || 1, 2);
  W = innerWidth; H = innerHeight;
  cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr);
  zoom = clamp(Math.max(W / 1500, H / 850), 0.6, 2.5);
  light.width = Math.ceil(W / 2); light.height = Math.ceil(H / 2);
}
addEventListener('resize', resize); resize();

/* ---------- state ---------- */
let state = 'menu', P, zombies, bullets, acids, parts, floats, drops, flashes, queue, spawnT, spawnGap, hpScale = 1, dmgScale = 1, speedScale = 1;
let wave = 0, score = 0, kills = 0, combo = 0, comboT = 0, time = 0, shake = 0, hurt = 0, clearT = -1, groanT = 2, runTime = 0;
const cam = { x: 0, y: 0 };
let best = 0, muted = false;
try { best = +localStorage.getItem('gs_best') || 0; muted = localStorage.getItem('gs_muted') === '1'; } catch (e) {}

function newPlayer() {
  const p = { x: MAP.start.x, y: MAP.start.y, r: 15, angle: 0, vx: 0, vy: 0, hp: 100, maxHp: 100, speed: 215,
    damageMul: 1, fireRateMul: 1, reloadMul: 1, pierce: 0, crit: 0.05, regen: 0, dashCooldown: 2.2,
    magMul: 1, ammoMul: 1, lifesteal: 0, blastChance: 0,
    dashT: 0, dashCd: 0, dx: 0, dy: 0, inv: 0, fireT: 0, reloadT: 0, reloadLen: 1, recoil: 0, step: 0, rage: 0,
    weapon: Object.keys(C.weapons)[0], guns: {}, taken: {} };
  return p;
}
function setState(s) { state = s; document.body.dataset.state = s; if (s !== 'playing') input.fire = false; }
function sfx(name, x, y, vol) {
  let v = vol === undefined ? 1 : vol;
  if (x !== undefined && P) v *= clamp(1 - Math.hypot(x - P.x, y - P.y) / 1000, 0, 1);
  if (v > 0.02) A.play(name, v, x === undefined || !P ? 0 : clamp((x - P.x) / 600, -1, 1));
}

/* ---------- collision and paths ---------- */
const OBS = MAP.obstacles;
function pushOut(e, r) {
  for (const o of OBS) {
    const nx = clamp(e.x, o.x, o.x + o.w), ny = clamp(e.y, o.y, o.y + o.h);
    let dx = e.x - nx, dy = e.y - ny; const d2 = dx * dx + dy * dy;
    if (d2 >= r * r) continue;
    if (d2 > 0.0001) { const d = Math.sqrt(d2); e.x = nx + dx / d * r; e.y = ny + dy / d * r; }
    else {
      const l = e.x - o.x, ri = o.x + o.w - e.x, t = e.y - o.y, b = o.y + o.h - e.y, m = Math.min(l, ri, t, b);
      if (m === l) e.x = o.x - r; else if (m === ri) e.x = o.x + o.w + r; else if (m === t) e.y = o.y - r; else e.y = o.y + o.h + r;
    }
  }
  e.x = clamp(e.x, r, MAP.w - r); e.y = clamp(e.y, r, MAP.h - r);
}
// Distance along a ray (0..1 of dx,dy) where it enters a box, or 2 if it misses.
function rayBox(x, y, dx, dy, o, pad) {
  const x0 = o.x - pad, x1 = o.x + o.w + pad, y0 = o.y - pad, y1 = o.y + o.h + pad;
  let t0 = 0, t1 = 1;
  if (Math.abs(dx) < 1e-9) { if (x < x0 || x > x1) return 2; }
  else { let a = (x0 - x) / dx, b = (x1 - x) / dx; if (a > b) { const t = a; a = b; b = t; } t0 = Math.max(t0, a); t1 = Math.min(t1, b); if (t0 > t1) return 2; }
  if (Math.abs(dy) < 1e-9) { if (y < y0 || y > y1) return 2; }
  else { let a = (y0 - y) / dy, b = (y1 - y) / dy; if (a > b) { const t = a; a = b; b = t; } t0 = Math.max(t0, a); t1 = Math.min(t1, b); if (t0 > t1) return 2; }
  return t0;
}
function rayWorld(x, y, dx, dy, pad) { let t = 1; for (const o of OBS) { const h = rayBox(x, y, dx, dy, o, pad); if (h < t) t = h; } return t; }
const sees = (ax, ay, bx, by, pad) => rayWorld(ax, ay, bx - ax, by - ay, pad) >= 1;

// Flow field: every open cell knows how many steps it is from the player, so any zombie can find a way round.
const CELL = 40, COLS = Math.ceil(MAP.w / CELL), ROWS = Math.ceil(MAP.h / CELL);
const blocked = new Uint8Array(COLS * ROWS), dist = new Int32Array(COLS * ROWS), fifo = new Int32Array(COLS * ROWS);
for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) {
  const x = (c + 0.5) * CELL, y = (r + 0.5) * CELL;
  blocked[r * COLS + c] = OBS.some(o => x > o.x - 18 && x < o.x + o.w + 18 && y > o.y - 18 && y < o.y + o.h + 18) ? 1 : 0;
}
let flowCell = -1;
function updateFlow() {
  const pc = clamp(Math.floor(P.x / CELL), 0, COLS - 1), pr = clamp(Math.floor(P.y / CELL), 0, ROWS - 1), id = pr * COLS + pc;
  if (id === flowCell) return; flowCell = id;
  dist.fill(-1); let head = 0, tail = 0;
  const seed = i => { if (dist[i] < 0) { dist[i] = 0; fifo[tail++] = i; } };
  if (!blocked[id]) seed(id);
  else {
    for (let r = Math.max(0, pr - 1); r <= Math.min(ROWS - 1, pr + 1); r++) for (let c = Math.max(0, pc - 1); c <= Math.min(COLS - 1, pc + 1); c++)
      if (!blocked[r * COLS + c] && sees((c + 0.5) * CELL, (r + 0.5) * CELL, P.x, P.y, 0)) seed(r * COLS + c);
    if (!tail) seed(id);
  }
  while (head < tail) {
    const i = fifo[head++], c = i % COLS, r = (i / COLS) | 0, d = dist[i] + 1;
    if (c > 0 && !blocked[i - 1] && dist[i - 1] < 0) { dist[i - 1] = d; fifo[tail++] = i - 1; }
    if (c < COLS - 1 && !blocked[i + 1] && dist[i + 1] < 0) { dist[i + 1] = d; fifo[tail++] = i + 1; }
    if (r > 0 && !blocked[i - COLS] && dist[i - COLS] < 0) { dist[i - COLS] = d; fifo[tail++] = i - COLS; }
    if (r < ROWS - 1 && !blocked[i + COLS] && dist[i + COLS] < 0) { dist[i + COLS] = d; fifo[tail++] = i + COLS; }
  }
}
function flowDir(z) {
  const c = clamp(Math.floor(z.x / CELL), 0, COLS - 1), r = clamp(Math.floor(z.y / CELL), 0, ROWS - 1);
  let bi = -1, bd = 1e9;
  for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
    const nc = c + dc, nr = r + dr; if ((!dc && !dr) || nc < 0 || nr < 0 || nc >= COLS || nr >= ROWS) continue;
    const i = nr * COLS + nc; if (dist[i] < 0) continue;
    if (dc && dr && (blocked[r * COLS + nc] || blocked[nr * COLS + c])) continue;
    const d = dist[i] + (dc && dr ? 0.4 : 0); if (d < bd) { bd = d; bi = i; }
  }
  if (bi < 0) return Math.atan2(P.y - z.y, P.x - z.x);
  return Math.atan2(((bi / COLS | 0) + 0.5) * CELL - z.y, (bi % COLS + 0.5) * CELL - z.x);
}

/* ---------- waves ---------- */
function startGame() {
  P = newPlayer(); zombies = []; bullets = []; acids = []; parts = []; floats = []; drops = []; flashes = []; queue = [];
  wave = 0; score = 0; kills = 0; combo = 0; comboT = 0; hurt = 0; shake = 0; clearT = -1; flowCell = -1; runTime = 0;
  gx.globalAlpha = 1; gx.drawImage(base, 0, 0);
  cam.x = P.x - W / zoom / 2; cam.y = P.y - H / zoom / 2;
  setState('playing'); nextWave();
}
function nextWave() {
  wave++; clearT = -1;
  const w = C.wave(wave); queue = []; hpScale = w.hpScale || 1; dmgScale = w.dmgScale || 1; speedScale = w.speedScale || 1;
  const bosses = [];
  for (const [type, n] of w.groups) for (let i = 0; i < n; i++) (C.zombies[type].special === 'boss' ? bosses : queue).push(type);
  for (let i = queue.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); const t = queue[i]; queue[i] = queue[j]; queue[j] = t; }
  bosses.forEach(b => queue.splice(Math.floor(queue.length * 0.3), 0, b));
  spawnGap = w.interval; spawnT = 1.6;
  let got = '';
  for (const id in C.weapons) {
    const g = C.weapons[id];
    if (g.unlockWave <= wave && !P.guns[id]) { P.guns[id] = { mag: magSize(id), reserve: g.ammo }; if (wave > 1) { got = g.name; P.weapon = id; P.reloadT = 0; } }
    else if (P.guns[id] && g.ammo !== Infinity) P.guns[id].reserve += Math.ceil(g.ammo * 0.4);
  }
  gx.globalAlpha = 0.3; gx.drawImage(base, 0, 0); gx.globalAlpha = 1;
  banner(w.title || 'Wave ' + wave, got ? 'New weapon: ' + got : w.title ? 'Wave ' + wave : '');
  sfx('wave_start'); A.music(bosses.length ? 'boss' : 'fight');
}
function spawn(type, x, y) {
  const d = C.zombies[type];
  if (x === undefined) {
    for (let i = 0; i < 60; i++) {
      const s = Math.floor(rand(0, 4)), m = d.radius + 12;
      x = s === 0 ? m : s === 1 ? MAP.w - m : rand(m, MAP.w - m); y = s === 2 ? m : s === 3 ? MAP.h - m : rand(m, MAP.h - m);
      const cell = Math.floor(y / CELL) * COLS + Math.floor(x / CELL);
      const seen = x > cam.x - 50 && x < cam.x + W / zoom + 50 && y > cam.y - 50 && y < cam.y + H / zoom + 50;
      if (dist[cell] >= 0 && Math.hypot(x - P.x, y - P.y) > 420 && (!seen || i > 40)) break;
    }
  }
  const hp = d.hp * hpScale;
  const z = { type, d, x, y, r: d.radius, hp, maxHp: hp, speed: d.speed * speedScale * rand(0.88, 1.12), damage: d.damage * dmgScale, angle: rand(0, TAU), dir: 0, kx: 0, ky: 0,
    phase: rand(0, TAU), hit: 0, atk: 0, wind: 0, cd: rand(0.5, 2), think: rand(0, 0.2), direct: false, fuse: -1,
    mode: 'walk', modeT: rand(3, 5), called: false, sx: x, sy: y, stuckT: 1, side: 0, sideT: 0, tone: rand(-10, 10) };
  zombies.push(z); return z;
}
function waveDone() {
  setState('upgrade'); A.music('calm');
  $('upgrade-title').textContent = 'Wave ' + wave + ' cleared';
  const pool = C.upgrades.filter(u => (P.taken[u.id] || 0) < u.max), box = $('upgrade-cards'); box.textContent = '';
  const three = []; while (three.length < 3 && pool.length) three.push(pool.splice(Math.floor(Math.random() * pool.length), 1)[0]);
  if (!three.length) { setState('playing'); nextWave(); return; }
  three.forEach((u, i) => {
    const b = document.createElement('button'); b.type = 'button'; b.className = 'card'; b.dataset.id = u.id;
    const n = document.createElement('b'), t = document.createElement('span'), s = document.createElement('small');
    n.textContent = u.name; t.textContent = u.desc; s.textContent = (input.touch ? '' : 'Press ' + (i + 1) + '. ') + 'Level ' + (P.taken[u.id] || 0) + ' of ' + u.max;
    b.append(n, t, s); b.onclick = () => choose(u); box.append(b);
  });
  shownAt = performance.now();
}
let shownAt = 0;
function choose(u) {
  if (state !== 'upgrade' || performance.now() - shownAt < 250) return; // stops a held mouse button from picking by accident
  P.taken[u.id] = (P.taken[u.id] || 0) + 1; u.apply(P); sfx('upgrade'); setState('playing'); nextWave();
}
function gameOver() {
  setState('over'); sfx('game_over'); A.music('off');
  const record = score > best; if (record) { best = score; try { localStorage.setItem('gs_best', best); } catch (e) {} }
  $('over-line').textContent = record ? 'New best score.' : 'Best score: ' + best.toLocaleString('en');
  const m = Math.floor(runTime / 60), s = Math.floor(runTime % 60), dl = $('over-stats'); dl.textContent = '';
  [['Score', score.toLocaleString('en')], ['Wave', wave], ['Kills', kills], ['Time', m + ':' + String(s).padStart(2, '0')]].forEach(([k, v]) => {
    const d = document.createElement('div'), t = document.createElement('dt'), n = document.createElement('dd'); t.textContent = k; n.textContent = v; d.append(t, n); dl.append(d); });
}
let bannerT = 0;
function banner(t, s) { $('banner-title').textContent = t; $('banner-sub').textContent = s || ''; $('banner').classList.add('on'); bannerT = 2.2; }

/* ---------- combat ---------- */
const magSize = id => Math.round(C.weapons[id].mag * P.magMul);
function startReload() {
  const g = C.weapons[P.weapon], s = P.guns[P.weapon];
  if (P.reloadT > 0 || s.mag >= magSize(P.weapon) || s.reserve <= 0) return;
  P.reloadLen = P.reloadT = g.reload * P.reloadMul; sfx('reload');
}
function switchTo(id) { if (id && P.guns[id] && id !== P.weapon) { P.weapon = id; P.reloadT = 0; P.fireT = Math.max(P.fireT, 0.15); } }
function cycle(n) { const l = Object.keys(C.weapons).filter(k => P.guns[k]); switchTo(l[(l.indexOf(P.weapon) + n + l.length) % l.length]); }
function shoot() {
  if (P.fireT > 0 || P.reloadT > 0) return;
  const g = C.weapons[P.weapon], s = P.guns[P.weapon];
  if (s.mag <= 0) { if (s.reserve > 0) startReload(); else { sfx('empty'); P.fireT = 0.3; switchTo(Object.keys(C.weapons)[0]); } return; }
  s.mag--; P.fireT = 1 / (g.fireRate * P.fireRateMul); P.recoil = 1;
  for (let i = 0; i < g.pellets; i++) {
    const a = P.angle + rand(-g.spread, g.spread);
    bullets.push({ x: P.x, y: P.y, vx: Math.cos(a) * g.speed, vy: Math.sin(a) * g.speed, life: g.range / g.speed, gone: 0,
      dmg: g.damage * P.damageMul * (P.rage > 0 ? 2 : 1), pierce: g.pierce + P.pierce, knock: g.knock, blast: g.blast || 0, hit: [] });
  }
  const mx = P.x + Math.cos(P.angle) * 34, my = P.y + Math.sin(P.angle) * 34;
  flashes.push({ x: mx, y: my, r: 230, t: 0.06, max: 0.06, color: '#ffd68a' });
  if (parts.length < 500) parts.push({ x: P.x, y: P.y, vx: Math.cos(P.angle + 1.7) * rand(70, 130), vy: Math.sin(P.angle + 1.7) * rand(70, 130), t: 0.5, max: 0.5, s: 2.5, c: '#d8a93f', drag: 4 });
  shake = Math.min(18, shake + g.shake); sfx(g.sound);
  if (s.mag <= 0 && s.reserve > 0) startReload();
}
function burst(x, y, n, c, sp, size, a, w) {
  for (let i = 0; i < n && parts.length < 500; i++) { const an = a === undefined ? rand(0, TAU) : a + rand(-w, w), v = rand(sp * 0.25, sp);
    const t = rand(0.2, 0.55); parts.push({ x, y, vx: Math.cos(an) * v, vy: Math.sin(an) * v, t, max: t, s: rand(size * 0.5, size), c, drag: 5 }); }
}
function splat(x, y, r, c) {
  gx.fillStyle = c || 'rgba(74,14,12,.55)';
  for (let i = 0; i < 6; i++) { gx.beginPath(); gx.arc(x + rand(-r, r), y + rand(-r, r), rand(r * 0.12, r * 0.5), 0, TAU); gx.fill(); }
}
function hurtZombie(z, dmg, a, knock, crit) {
  if (z.dead) return;
  z.hp -= dmg; z.hit = 0.1; const k = knock * (16 / z.r) * (16 / z.r); z.kx += Math.cos(a) * k; z.ky += Math.sin(a) * k;
  burst(z.x, z.y, crit ? 9 : 5, '#8f1d17', 230, 4, a, 0.7);
  if (floats.length < 60) floats.push({ x: z.x + rand(-8, 8), y: z.y - z.r, t: 0.6, s: Math.round(dmg), c: crit ? '#ffd257' : '#f2ecdc', b: crit });
  if (z.hp <= 0) killZombie(z, a);
}
function killZombie(z, a) {
  z.dead = true; kills++; combo++; comboT = 2.6;
  if (P.lifesteal && P.hp > 0) P.hp = Math.min(P.maxHp, P.hp + P.lifesteal);
  const mult = Math.min(5, 1 + Math.floor(combo / 8)); score += z.d.score * mult;
  burst(z.x, z.y, 14, '#7a1612', 260, 5); splat(z.x, z.y, z.r * 1.3); sfx('zombie_die', z.x, z.y, 0.8);
  gx.save(); gx.globalAlpha = 0.85; gx.translate(z.x + Math.cos(a) * 8, z.y + Math.sin(a) * 8); gx.rotate(a + Math.PI); drawBody(gx, z, 0, true); gx.restore();
  if (z.d.special === 'split' && z.d.splitInto) { const [kid, n] = z.d.splitInto; for (let i = 0; i < n; i++) { const q = a + TAU * i / n, k = spawn(kid, z.x + Math.cos(q) * z.r * 0.7, z.y + Math.sin(q) * z.r * 0.7); pushOut(k, k.r); k.kx = Math.cos(q) * 190; k.ky = Math.sin(q) * 190; k.angle = q; k.cd = 0.6; k.atk = 0.5; } }
  if (z.d.special === 'explode') explode(z.x, z.y, 115, 90, z.damage);
  if (z.d.special === 'boss') { shake = 18; for (let i = 0; i < 5; i++) drop(z.x + rand(-50, 50), z.y + rand(-50, 50), i < 2 ? 'health' : i < 4 ? 'ammo' : 'rage'); return; }
  const r = Math.random(), need = P.hp < P.maxHp * 0.4 ? 0.11 : 0.055;
  if (r < need) drop(z.x, z.y, 'health'); else if (r < need + 0.12) drop(z.x, z.y, wave > 1 ? 'ammo' : 'health'); else if (r < need + 0.135) drop(z.x, z.y, 'rage');
}
function drop(x, y, kind) { const d = { x, y, kind, t: 18, r: 12 }; pushOut(d, 14); drops.push(d); }
// dz = damage to zombies, dp = damage to the player (0 = safe for the player)
function explode(x, y, r, dz, dp) {
  sfx('explosion', x, y, clamp(r / 110, 0.4, 1)); shake = Math.min(18, shake + r * 0.09); flashes.push({ x, y, r: r * 3, t: 0.3, max: 0.3, color: '#ff9a45', ring: r });
  burst(x, y, Math.round(r * 0.23), '#ff9a3d', r * 3.6, 6); burst(x, y, Math.round(r * 0.12), '#4a4540', r * 1.7, 9); splat(x, y, r * 0.55, 'rgba(10,9,8,.4)');
  for (const z of zombies.slice()) { const d = Math.hypot(z.x - x, z.y - y); if (!z.dead && d < r + z.r) hurtZombie(z, dz * (1 - d / (r + z.r) * 0.5), Math.atan2(z.y - y, z.x - x), 260); }
  const d = Math.hypot(P.x - x, P.y - y); if (dp && d < r + P.r) hurtPlayer(dp * (1 - d / (r + P.r) * 0.6));
}
function hurtPlayer(n) {
  if (P.inv > 0 || P.hp <= 0 || state !== 'playing') return;
  P.hp -= n; hurt = 1; P.inv = 0.25; shake = Math.min(18, shake + 6); sfx('player_hurt'); burst(P.x, P.y, 8, '#c2352b', 200, 4);
  if (P.hp <= 0) { P.hp = 0; splat(P.x, P.y, 26); gameOver(); }
}

/* ---------- update ---------- */
function update(dt) {
  time += dt; runTime += dt;
  let mx = (input.right ? 1 : 0) - (input.left ? 1 : 0) + input.tx, my = (input.down ? 1 : 0) - (input.up ? 1 : 0) + input.ty;
  const ml = Math.hypot(mx, my); if (ml > 1) { mx /= ml; my /= ml; }
  if (!input.touch) { input.wx = cam.x + input.mx / zoom; input.wy = cam.y + input.my / zoom; P.angle = Math.atan2(input.wy - P.y, input.wx - P.x); }
  else if (input.ax || input.ay) P.angle = Math.atan2(input.ay, input.ax); else if (ml > 0.2) P.angle += angDiff(P.angle, Math.atan2(my, mx)) * Math.min(1, dt * 9);
  P.dashCd -= dt; P.dashT -= dt; P.inv -= dt; P.fireT -= dt; P.rage -= dt; P.recoil = Math.max(0, P.recoil - dt * 9);
  if (input.dash) { input.dash = false; if (P.dashCd <= 0) { P.dashCd = P.dashCooldown; P.dashT = 0.17; P.inv = Math.max(P.inv, 0.24);
    const a = ml > 0.1 ? Math.atan2(my, mx) : P.angle; P.dx = Math.cos(a) * 720; P.dy = Math.sin(a) * 720; sfx('dash'); } }
  if (P.dashT > 0) { P.vx = P.dx; P.vy = P.dy; parts.push({ x: P.x, y: P.y, vx: 0, vy: 0, t: 0.22, max: 0.22, s: 11, c: 'rgba(150,170,190,.5)', drag: 0 }); }
  else { const k = Math.min(1, dt * 13); P.vx += (mx * P.speed - P.vx) * k; P.vy += (my * P.speed - P.vy) * k; }
  P.x += P.vx * dt; P.y += P.vy * dt; pushOut(P, P.r); P.step += Math.hypot(P.vx, P.vy) * dt * 0.055;
  if (P.regen) P.hp = Math.min(P.maxHp, P.hp + P.regen * dt);
  if (P.reloadT > 0) { P.reloadT -= dt; if (P.reloadT <= 0) { const s = P.guns[P.weapon], n = Math.min(Math.max(0, magSize(P.weapon) - s.mag), s.reserve); s.mag += n; s.reserve -= n; } }
  if (input.reload) { input.reload = false; startReload(); }
  if (input.fire) shoot();
  updateFlow();

  if (queue.length) { spawnT -= dt; if (spawnT <= 0 && zombies.length < 90) { spawn(queue.shift()); spawnT = spawnGap * rand(0.6, 1.4); } }
  comboT -= dt; if (comboT <= 0) combo = 0;
  groanT -= dt; if (groanT <= 0 && zombies.length) { const z = pick(zombies); sfx('zombie_groan', z.x, z.y, 0.6); groanT = rand(1.2, 3.5); }

  updateZombies(dt); if (state !== 'playing') return;
  updateBullets(dt); if (state !== 'playing') return;

  for (const a of acids) {
    a.t -= dt; const h = rayWorld(a.x, a.y, a.vx * dt, a.vy * dt, 4); a.x += a.vx * dt; a.y += a.vy * dt;
    if (Math.hypot(a.x - P.x, a.y - P.y) < P.r + 7 && P.inv <= 0) { hurtPlayer(a.dmg); a.t = 0; if (state !== 'playing') return; }
    if (h < 1) a.t = 0; if (a.t <= 0) { burst(a.x, a.y, 8, '#9be05a', 150, 4); splat(a.x, a.y, 13, 'rgba(110,170,50,.3)'); }
  }
  acids = acids.filter(a => a.t > 0);
  for (const d of drops) {
    d.t -= dt; const q = Math.hypot(d.x - P.x, d.y - P.y), pull = clearT > 0 ? 2000 : 95;
    if (q < pull && q > 1) { const v = clearT > 0 ? 900 : 260; d.x += (P.x - d.x) / q * v * dt; d.y += (P.y - d.y) / q * v * dt; }
    if (q < P.r + 16) { take(d); d.t = 0; }
  }
  drops = drops.filter(d => d.t > 0);
  stepEffects(dt);
  if (clearT < 0 && !queue.length && !zombies.length) { clearT = 1.5; banner('Wave cleared'); sfx('wave_clear'); score += wave * 50; }
  else if (clearT > 0) { clearT -= dt; if (clearT <= 0) { clearT = 0; waveDone(); } }
}
function take(d) {
  sfx('pickup'); let s = '';
  if (d.kind === 'health') { const n = Math.min(25, P.maxHp - P.hp); P.hp += n; s = '+' + Math.round(n) + ' health'; }
  else if (d.kind === 'rage') { P.rage = 8; s = 'Double damage'; }
  else { let id = P.weapon; if (C.weapons[id].ammo === Infinity) id = pick(Object.keys(P.guns).filter(k => C.weapons[k].ammo !== Infinity)) || id;
    const g = C.weapons[id]; if (g.ammo !== Infinity) { const n = Math.ceil(g.ammo * 0.3 * P.ammoMul); P.guns[id].reserve += n; s = '+' + n + ' ' + g.name; } }
  floats.push({ x: P.x, y: P.y - 26, t: 1.1, s, c: '#e8b23a', b: true });
}
function stepEffects(dt) {
  shake = Math.max(0, shake - dt * 34); hurt = Math.max(0, hurt - dt * 2.6);
  for (const p of parts) { p.t -= dt; p.x += p.vx * dt; p.y += p.vy * dt; const k = Math.max(0, 1 - p.drag * dt); p.vx *= k; p.vy *= k; } parts = parts.filter(p => p.t > 0);
  for (const f of floats) { f.t -= dt; f.y -= 42 * dt; } floats = floats.filter(f => f.t > 0);
  for (const f of flashes) f.t -= dt; flashes = flashes.filter(f => f.t > 0);
}
const buckets = new Map();
function updateZombies(dt) {
  buckets.clear();
  for (const z of zombies) { const k = (z.x / 64 | 0) + (z.y / 64 | 0) * 1000; const b = buckets.get(k); if (b) b.push(z); else buckets.set(k, [z]); }
  const few = !queue.length && zombies.length <= 4;
  for (const z of zombies.slice()) {
    if (z.dead) continue;
    const dx = P.x - z.x, dy = P.y - z.y, d = Math.hypot(dx, dy), toP = Math.atan2(dy, dx);
    z.hit -= dt; z.cd -= dt; z.think -= dt; z.phase += dt * z.speed * 0.07;
    if (z.think <= 0) { z.think = rand(0.15, 0.25); z.direct = sees(z.x, z.y, P.x, P.y, z.r * 0.7); z.dir = z.direct ? toP : flowDir(z); }
    else if (z.direct) z.dir = toP;
    let sp = z.speed * (few ? 1.35 : 1), face = z.dir;
    // Special moves
    if (z.d.special === 'spit' && z.direct && d < 390) {
      face = toP; if (d < 330) sp = 0;
      if (z.cd <= 0) { z.cd = rand(1.9, 2.7); const v = 330; acids.push({ x: z.x + Math.cos(toP) * z.r, y: z.y + Math.sin(toP) * z.r, vx: Math.cos(toP) * v, vy: Math.sin(toP) * v, t: 1.6, dmg: z.damage }); sfx('spit', z.x, z.y); }
    } else if (z.d.special === 'explode') {
      if (z.fuse < 0 && d < 78 && z.direct) z.fuse = 0.6;
      if (z.fuse >= 0) { z.fuse -= dt; sp *= 0.45; if (z.fuse < 0) { killZombie(z, toP); if (state !== 'playing') return; continue; } }
    } else if (z.d.special === 'boss') {
      z.modeT -= dt;
      if (z.mode === 'walk' && z.modeT <= 0 && z.direct && d < 650) { z.mode = 'aim'; z.modeT = 0.75; }
      else if (z.mode === 'aim') { sp = 0; face = z.dir = toP; if (z.modeT <= 0) { z.mode = 'charge'; z.modeT = 0.85; z.cdir = toP; sfx('zombie_groan', z.x, z.y); } }
      else if (z.mode === 'charge') { sp = 520; face = z.dir = z.cdir; if (z.modeT <= 0) { z.mode = 'walk'; z.modeT = rand(3, 5); } }
      if (!z.called && z.hp < z.maxHp * 0.5) { z.called = true; banner('It calls for help'); for (let i = 0; i < 6; i++) queue.push(i % 2 ? 'runner' : 'walker'); }
    }
    // Bite: a short wind-up, so you can back away in time
    const reach = z.r + P.r + 7;
    if (z.d.special !== 'explode') {
      if (z.wind > 0) { z.wind -= dt; sp *= 0.35; if (z.wind <= 0 && d < reach + 8) { hurtPlayer(z.damage); if (state !== 'playing') return; } }
      else if (z.atk > 0) z.atk -= dt; else if (d < reach) { z.wind = z.mode === 'charge' ? 0.01 : 0.28; z.atk = 0.75; }
    }
    if (d < z.r + P.r) sp = 0;
    // Stuck on a corner: sidestep for a moment
    z.stuckT -= dt; if (z.stuckT <= 0) { if (sp > 20 && d > 90 && Math.hypot(z.x - z.sx, z.y - z.sy) < 9) { z.side = Math.random() < 0.5 ? 1.35 : -1.35; z.sideT = 0.45; } z.sx = z.x; z.sy = z.y; z.stuckT = 0.9; }
    let mv = z.dir; if (z.sideT > 0) { z.sideT -= dt; mv += z.side; }
    let vx = Math.cos(mv) * sp, vy = Math.sin(mv) * sp;
    const bx = z.x / 64 | 0, by = z.y / 64 | 0;
    for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) { const b = buckets.get(bx + i + (by + j) * 1000); if (!b) continue;
      for (const o of b) { if (o === z) continue; const ox = z.x - o.x, oy = z.y - o.y, q = ox * ox + oy * oy, m = (z.r + o.r) * 0.92; if (q < m * m && q > 0.01) { const l = Math.sqrt(q), f = (m - l) * 7 * (o.r / z.r); vx += ox / l * f; vy += oy / l * f; } } }
    z.x += (vx + z.kx) * dt; z.y += (vy + z.ky) * dt; const k = Math.max(0, 1 - dt * 8); z.kx *= k; z.ky *= k;
    if (d < z.r + P.r - 2 && d > 0.1) { z.x -= dx / d * (z.r + P.r - 2 - d); z.y -= dy / d * (z.r + P.r - 2 - d); }
    pushOut(z, z.r); z.angle += angDiff(z.angle, face) * Math.min(1, dt * 8);
  }
  zombies = zombies.filter(z => !z.dead);
}
function updateBullets(dt) {
  for (const b of bullets) {
    const dt2 = Math.min(dt, b.life), dx = b.vx * dt2, dy = b.vy * dt2, len = Math.hypot(dx, dy), a = Math.atan2(dy, dx); b.life -= dt;
    let stop = rayWorld(b.x, b.y, dx, dy, 0); const wall = stop < 1; const hits = [];
    for (const z of zombies) { if (z.dead || b.hit.includes(z)) continue;
      const t = clamp(((z.x - b.x) * dx + (z.y - b.y) * dy) / (len * len || 1), 0, stop), qx = b.x + dx * t - z.x, qy = b.y + dy * t - z.y;
      if (qx * qx + qy * qy < (z.r + 3) * (z.r + 3)) hits.push([t, z]); }
    hits.sort((p, q) => p[0] - q[0]);
    for (const [t, z] of hits) { if (z.dead) continue; if (b.blast) { stop = t; b.life = 0; break; } const crit = Math.random() < P.crit; hurtZombie(z, b.dmg * (crit ? 2 : 1), a, b.knock, crit); sfx('hit', z.x, z.y, 0.5); b.hit.push(z);
      if (P.blastChance && Math.random() < P.blastChance) explode(b.x + dx * t, b.y + dy * t, 70, b.dmg, 0);
      if (state !== 'playing') return; if (b.pierce-- <= 0) { stop = t; b.life = 0; break; } }
    b.x += dx * stop; b.y += dy * stop; b.gone += len * stop;
    if (wall && b.life > 0) { burst(b.x, b.y, 4, '#e6cf9a', 200, 3, a + Math.PI, 0.9); b.life = 0; }
    if (b.x < 0 || b.y < 0 || b.x > MAP.w || b.y > MAP.h) b.life = 0;
    if (b.blast && b.life <= 0) { explode(b.x, b.y, b.blast, b.dmg, 0); if (state !== 'playing') return; }
  }
  bullets = bullets.filter(b => b.life > 0); zombies = zombies.filter(z => !z.dead);
}

/* ---------- drawing: ground and props ---------- */
const base = document.createElement('canvas'), ground = document.createElement('canvas');
base.width = ground.width = MAP.w; base.height = ground.height = MAP.h;
const bx2 = base.getContext('2d'), gx = ground.getContext('2d');
let seed = 7; const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
(function paintGround() {
  const g = bx2, w = MAP.w, h = MAP.h, rw = 250;
  g.fillStyle = '#3a4433'; g.fillRect(0, 0, w, h);
  for (let i = 0; i < 2600; i++) { g.fillStyle = ['#434e39', '#333c2d', '#4b563c', '#2e3629'][rnd() * 4 | 0]; g.globalAlpha = 0.5; const s = 4 + rnd() * 26; g.beginPath(); g.ellipse(rnd() * w, rnd() * h, s, s * 0.6, rnd() * 3, 0, TAU); g.fill(); }
  g.globalAlpha = 1; g.strokeStyle = '#56633f'; g.lineWidth = 1.5;
  for (let i = 0; i < 2600; i++) { const x = rnd() * w, y = rnd() * h; g.beginPath(); g.moveTo(x, y); g.lineTo(x + rnd() * 6 - 3, y - 5 - rnd() * 5); g.stroke(); }
  for (const a of MAP.areas || []) area(g, a);
  g.fillStyle = '#6b6a62'; g.fillRect(0, h / 2 - rw / 2 - 22, w, rw + 44); g.fillRect(w / 2 - rw / 2 - 22, 0, rw + 44, h);
  g.strokeStyle = 'rgba(0,0,0,.22)'; g.lineWidth = 2;
  for (let x = 0; x < w; x += 46) { g.beginPath(); g.moveTo(x, h / 2 - rw / 2 - 22); g.lineTo(x, h / 2 + rw / 2 + 22); g.stroke(); }
  for (let y = 0; y < h; y += 46) { g.beginPath(); g.moveTo(w / 2 - rw / 2 - 22, y); g.lineTo(w / 2 + rw / 2 + 22, y); g.stroke(); }
  g.fillStyle = '#3b3d40'; g.fillRect(0, h / 2 - rw / 2, w, rw); g.fillRect(w / 2 - rw / 2, 0, rw, h);
  for (let i = 0; i < 7000; i++) { const x = rnd() * w, y = rnd() * h; if (Math.abs(x - w / 2) > rw / 2 && Math.abs(y - h / 2) > rw / 2) continue; g.fillStyle = rnd() < 0.5 ? 'rgba(255,255,255,.05)' : 'rgba(0,0,0,.16)'; g.fillRect(x, y, 2 + rnd() * 2, 2 + rnd() * 2); }
  g.fillStyle = '#b79b4c'; for (let x = 0; x < w; x += 90) if (Math.abs(x + 25 - w / 2) > rw / 2 + 60) g.fillRect(x, h / 2 - 4, 50, 8);
  for (let y = 0; y < h; y += 90) if (Math.abs(y + 25 - h / 2) > rw / 2 + 60) g.fillRect(w / 2 - 4, y, 8, 50);
  g.fillStyle = 'rgba(214,210,196,.55)'; for (let i = 0; i < 7; i++) { const o = -rw / 2 + 14 + i * 34;
    g.fillRect(w / 2 + o, h / 2 - rw / 2 - 50, 18, 42); g.fillRect(w / 2 + o, h / 2 + rw / 2 + 8, 18, 42); g.fillRect(w / 2 - rw / 2 - 50, h / 2 + o, 42, 18); g.fillRect(w / 2 + rw / 2 + 8, h / 2 + o, 42, 18); }
  g.strokeStyle = 'rgba(0,0,0,.35)'; g.lineWidth = 2; for (let i = 0; i < 46; i++) { let x = rnd() * w, y = h / 2 + (rnd() - 0.5) * rw; if (i % 2) { x = w / 2 + (rnd() - 0.5) * rw; y = rnd() * h; } g.beginPath(); g.moveTo(x, y); for (let k = 0; k < 5; k++) g.lineTo(x += rnd() * 30 - 15, y += rnd() * 30 - 15); g.stroke(); }
  // Fence around the edge
  g.strokeStyle = '#1d211c'; g.lineWidth = 14; g.strokeRect(0, 0, w, h); g.strokeStyle = '#777b70'; g.lineWidth = 2; g.strokeRect(6, 6, w - 12, h - 12);
  for (const o of OBS) { g.fillStyle = 'rgba(0,0,0,.35)'; if (o.kind === 'tree') { g.beginPath(); g.arc(o.x + o.w / 2 + 12, o.y + o.h / 2 + 14, o.w * 0.85, 0, TAU); g.fill(); } else g.fillRect(o.x + 7, o.y + 9, o.w, o.h); prop(g, o); }
  gx.drawImage(base, 0, 0);
})();
// Optional MAP.areas: { x, y, w, h, kind: 'asphalt' | 'floor' | 'path' }. Asphalt can also take bays: true for parking lines.
function area(g, a) {
  g.save(); g.beginPath(); g.rect(a.x, a.y, a.w, a.h); g.clip(); const n = a.w * a.h / 260;
  if (a.kind === 'asphalt') {
    g.fillStyle = '#44464a'; g.fillRect(a.x, a.y, a.w, a.h);
    for (let i = 0; i < n; i++) { g.fillStyle = rnd() < 0.5 ? 'rgba(255,255,255,.05)' : 'rgba(0,0,0,.17)'; g.fillRect(a.x + rnd() * a.w, a.y + rnd() * a.h, 2 + rnd() * 2, 2 + rnd() * 2); }
    if (a.bays) { g.fillStyle = 'rgba(222,218,202,.4)'; for (let x = a.x + 20; x < a.x + a.w - 10; x += 92) { g.fillRect(x, a.y + 10, 4, 120); g.fillRect(x, a.y + a.h - 130, 4, 120); } }
    for (let i = 0; i < 5; i++) { g.fillStyle = 'rgba(0,0,0,.18)'; g.beginPath(); g.ellipse(a.x + rnd() * a.w, a.y + rnd() * a.h, 14 + rnd() * 24, 9 + rnd() * 14, rnd() * 3, 0, TAU); g.fill(); }
  } else if (a.kind === 'floor') {
    g.fillStyle = '#6a5138'; g.fillRect(a.x, a.y, a.w, a.h);
    for (let y = a.y, r = 0; y < a.y + a.h; y += 15, r++) { for (let x = a.x - rnd() * 90; x < a.x + a.w; x += 104) { g.fillStyle = ['#6d543a', '#614a33', '#745b40', '#59432e'][rnd() * 4 | 0]; g.fillRect(x, y, 103, 14); } g.fillStyle = 'rgba(0,0,0,.35)'; g.fillRect(a.x, y + 14, a.w, 1); }
    for (let i = 0; i < n / 14; i++) { g.fillStyle = 'rgba(0,0,0,.25)'; g.fillRect(a.x + rnd() * a.w, a.y + rnd() * a.h, 3 + rnd() * 9, 2 + rnd() * 5); }
  } else {
    g.fillStyle = '#6b5f49'; g.fillRect(a.x, a.y, a.w, a.h);
    for (let i = 0; i < n * 1.6; i++) { g.fillStyle = ['#7a6d55', '#5d523f', '#84775e', '#51472f'][rnd() * 4 | 0]; g.beginPath(); g.arc(a.x + rnd() * a.w, a.y + rnd() * a.h, 1 + rnd() * 2.6, 0, TAU); g.fill(); }
  }
  g.restore();
}
function prop(g, o) {
  g.save(); g.translate(o.x, o.y); const w = o.w, h = o.h;
  if (o.kind === 'crate') {
    g.fillStyle = '#80623a'; g.fillRect(0, 0, w, h); g.strokeStyle = '#4c381f'; g.lineWidth = 2; for (let y = h / 4; y < h - 1; y += h / 4) { g.beginPath(); g.moveTo(0, y); g.lineTo(w, y); g.stroke(); }
    g.strokeStyle = '#9b7a4b'; g.lineWidth = 6; g.strokeRect(3, 3, w - 6, h - 6); g.beginPath(); g.moveTo(6, 6); g.lineTo(w - 6, h - 6); g.stroke();
  } else if (o.kind === 'car') {
    if (h > w) { g.translate(w, 0); g.rotate(Math.PI / 2); } const L = Math.max(w, h), T = Math.min(w, h);
    g.fillStyle = '#111'; [[.14, -3], [.72, -3], [.14, T - 5], [.72, T - 5]].forEach(q => g.fillRect(L * q[0], q[1], L * 0.15, 8));
    g.fillStyle = ['#7c3a2e', '#3e5a6e', '#8d8674', '#4f5f46'][(o.x + o.y) % 4]; g.beginPath(); g.roundRect(0, 0, L, T, 13); g.fill();
    g.fillStyle = 'rgba(0,0,0,.2)'; g.fillRect(L * 0.02, T * 0.12, L * 0.2, T * 0.76); g.fillStyle = '#1c2529'; g.beginPath(); g.roundRect(L * 0.27, T * 0.1, L * 0.5, T * 0.8, 9); g.fill();
    g.fillStyle = 'rgba(255,255,255,.13)'; g.beginPath(); g.roundRect(L * 0.38, T * 0.14, L * 0.28, T * 0.72, 6); g.fill();
    g.fillStyle = '#e3d9a8'; g.fillRect(1, T * 0.12, 5, 11); g.fillRect(1, T * 0.88 - 11, 5, 11); g.fillStyle = '#a02a22'; g.fillRect(L - 6, T * 0.12, 5, 11); g.fillRect(L - 6, T * 0.88 - 11, 5, 11);
  } else if (o.kind === 'grave') {
    g.fillStyle = '#4a3a27'; g.beginPath(); g.roundRect(w * 0.08, h - 2, w * 0.84, 50, 7); g.fill(); g.fillStyle = 'rgba(28,20,12,.55)'; g.beginPath(); g.roundRect(w * 0.18, h + 4, w * 0.64, 38, 6); g.fill();
    for (let i = 0; i < 14; i++) { g.fillStyle = i % 2 ? '#5d4a33' : '#38291a'; g.beginPath(); g.arc(w * (0.12 + rnd() * 0.76), h + rnd() * 46, 1.5 + rnd() * 2.5, 0, TAU); g.fill(); }
    g.fillStyle = '#5b5f60'; g.beginPath(); g.roundRect(0, 0, w, h, [w * 0.32, w * 0.32, 3, 3]); g.fill(); g.fillStyle = '#8b9090'; g.beginPath(); g.roundRect(3, 2, w - 6, h - 9, [w * 0.28, w * 0.28, 2, 2]); g.fill();
    g.fillStyle = 'rgba(40,44,45,.75)'; g.fillRect(w / 2 - 1.5, 5, 3, h * 0.45); g.fillRect(w / 2 - 6, 9, 12, 3); g.strokeStyle = 'rgba(30,34,34,.5)'; g.lineWidth = 1.2; g.beginPath(); g.moveTo(w * 0.78, 5); g.lineTo(w * 0.7, h * 0.35); g.lineTo(w * 0.8, h * 0.6); g.stroke();
    g.fillStyle = 'rgba(82,104,58,.6)'; g.beginPath(); g.ellipse(w * 0.16, h * 0.62, 5, 3, 0, 0, TAU); g.fill();
  } else if (o.kind === 'tree') { g.fillStyle = '#3d2d1d'; g.beginPath(); g.arc(w / 2, h / 2, w * 0.42, 0, TAU); g.fill(); }
  else { g.fillStyle = '#6f6257'; g.fillRect(0, 0, w, h); g.strokeStyle = 'rgba(0,0,0,.3)'; g.lineWidth = 2;
    for (let y = 0, n = 0; y < h; y += 12, n++) { g.beginPath(); g.moveTo(0, y); g.lineTo(w, y); g.stroke(); for (let x = n % 2 ? 12 : 0; x < w; x += 24) { g.beginPath(); g.moveTo(x, y); g.lineTo(x, Math.min(h, y + 12)); g.stroke(); } }
    g.strokeStyle = '#94867a'; g.lineWidth = 3; g.strokeRect(1.5, 1.5, w - 3, h - 3); }
  g.restore();
}
function canopy(o) {
  const x = o.x + o.w / 2, y = o.y + o.h / 2, near = P && Math.hypot(P.x - x, P.y - y) < o.w * 1.5; cx.globalAlpha = near ? 0.55 : 0.96;
  for (let i = 0; i < 9; i++) { const a = i * 2.4 + o.x, q = i < 6 ? o.w * 0.5 : o.w * 0.2, s = Math.sin(time * 0.8 + i) * 1.5; cx.fillStyle = ['#2f4526', '#38522c', '#446135'][i / 3 | 0]; cx.beginPath(); cx.arc(x + Math.cos(a) * q + s, y + Math.sin(a) * q, o.w * (i < 6 ? 0.46 : 0.34), 0, TAU); cx.fill(); } cx.globalAlpha = 1;
}

/* ---------- drawing: people ---------- */
function shade(hex, n) { const v = parseInt(hex.slice(1), 16); return 'rgb(' + clamp((v >> 16) + n, 0, 255) + ',' + clamp((v >> 8 & 255) + n, 0, 255) + ',' + clamp((v & 255) + n, 0, 255) + ')'; }
function drawBody(g, z, swing, dead) {
  const r = z.r, sk = z.hit > 0 && !dead ? '#fff4e6' : shade(z.d.skin, z.tone + (dead ? -45 : 0)), sh = z.hit > 0 && !dead ? '#ffd9c9' : shade(z.d.shirt, z.tone + (dead ? -30 : 0)), s = Math.sin(swing);
  if (!dead) { g.fillStyle = '#20222a'; g.beginPath(); g.ellipse(s * r * 0.5, -r * 0.42, r * 0.42, r * 0.24, 0, 0, TAU); g.ellipse(-s * r * 0.5, r * 0.42, r * 0.42, r * 0.24, 0, 0, TAU); g.fill(); }
  g.strokeStyle = sk; g.lineCap = 'round'; g.lineWidth = r * 0.36; const lunge = z.wind > 0 && !dead ? r * 0.45 : 0;
  g.beginPath(); g.moveTo(r * 0.1, -r * 0.72); g.lineTo(r * (1.05 + s * 0.12) + lunge, -r * (dead ? 1 : 0.5)); g.moveTo(r * 0.1, r * 0.72); g.lineTo(r * (1.05 - s * 0.12) + lunge, r * (dead ? 0.9 : 0.5)); g.stroke();
  g.fillStyle = sh; g.beginPath(); g.ellipse(0, 0, r * 0.56, r * 0.96, 0, 0, TAU); g.fill();
  g.fillStyle = 'rgba(60,8,8,.55)'; g.beginPath(); g.ellipse(r * 0.18, r * 0.3, r * 0.2, r * 0.3, 0.4, 0, TAU); g.fill();
  if (z.d.special === 'explode') { g.fillStyle = z.fuse >= 0 && Math.sin(time * 40) > 0 ? '#fff1b8' : '#e8772e'; [[-0.2, -0.45], [-0.25, 0.4], [0.1, 0]].forEach(q => { g.beginPath(); g.arc(q[0] * r, q[1] * r, r * 0.24, 0, TAU); g.fill(); }); }
  if (z.d.special === 'boss') { g.fillStyle = '#7d1f1a'; g.fillRect(-r * 0.3, -r * 0.35, r * 0.6, r * 0.7); g.fillStyle = '#b9bdc0'; g.fillRect(r * 1.0 + lunge, r * 0.3, r * 0.75, r * 0.42); g.fillStyle = '#4a3421'; g.fillRect(r * 0.72 + lunge, r * 0.43, r * 0.34, r * 0.16); }
  g.fillStyle = sk; g.beginPath(); g.arc(r * 0.2, 0, r * 0.52, 0, TAU); g.fill(); g.fillStyle = 'rgba(24,20,16,.65)'; g.beginPath(); g.arc(r * 0.04, 0, r * 0.46, 1.75, 4.5); g.fill();
  if (z.d.special === 'spit') { g.fillStyle = '#b6f06a'; g.beginPath(); g.arc(r * 0.6, 0, r * 0.18, 0, TAU); g.fill(); }
}
function drawPlayer() {
  const g = cx, s = Math.sin(P.step * 2.4) * Math.min(1, Math.hypot(P.vx, P.vy) / 90);
  g.save(); g.translate(P.x, P.y); g.fillStyle = 'rgba(0,0,0,.35)'; g.beginPath(); g.ellipse(3, 5, 17, 15, 0, 0, TAU); g.fill(); g.rotate(P.angle);
  g.fillStyle = '#23272b'; g.beginPath(); g.ellipse(s * 8, -7, 8, 4.5, 0, 0, TAU); g.ellipse(-s * 8, 7, 8, 4.5, 0, 0, TAU); g.fill();
  const k = -P.recoil * 5, long = { pistol: 15, smg: 22, shotgun: 30, rifle: 35 }[P.weapon] || C.weapons[P.weapon].len || 26; let tilt = 0; if (P.reloadT > 0) tilt = Math.sin((1 - P.reloadT / P.reloadLen) * Math.PI) * 0.7;
  g.save(); g.translate(k, 0); g.rotate(tilt); g.fillStyle = '#15181a'; g.fillRect(15, -3 + 3, long, 5); g.fillStyle = P.weapon === 'shotgun' ? '#6d4a2a' : '#3b4145'; g.fillRect(12, 0, 11, 6);
  g.strokeStyle = '#d6a47c'; g.lineCap = 'round'; g.lineWidth = 6; g.beginPath(); g.moveTo(3, -11); g.lineTo(15 + long * 0.3, 1); g.moveTo(3, 11); g.lineTo(15, 5); g.stroke(); g.restore();
  g.fillStyle = '#c9782c'; g.beginPath(); g.ellipse(0, 0, 9, 15.5, 0, 0, TAU); g.fill(); g.fillStyle = '#e9e3d2'; g.fillRect(-7, -9, 3.5, 18); // hi-vis vest
  g.fillStyle = '#d6a47c'; g.beginPath(); g.arc(3, 0, 8.4, 0, TAU); g.fill(); g.fillStyle = '#2b3a4a'; g.beginPath(); g.arc(1.5, 0, 8.6, 0, TAU); g.fill(); g.beginPath(); g.ellipse(9, 0, 4.5, 7, 0, 0, TAU); g.fill(); g.restore();
}

/* ---------- drawing: light ---------- */
function glow(g, x, y, r, a) { const q = g.createRadialGradient(x, y, 0, x, y, r); q.addColorStop(0, 'rgba(0,0,0,' + a + ')'); q.addColorStop(0.55, 'rgba(0,0,0,' + a * 0.6 + ')'); q.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = q; g.beginPath(); g.arc(x, y, r, 0, TAU); g.fill(); }
function cone(g, half, len, a) {
  const q = g.createRadialGradient(P.x, P.y, 10, P.x, P.y, len); q.addColorStop(0, 'rgba(0,0,0,' + a + ')'); q.addColorStop(0.5, 'rgba(0,0,0,' + a * 0.8 + ')'); q.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = q; g.beginPath(); g.moveTo(P.x, P.y);
  const n = 54; for (let i = 0; i <= n; i++) { const an = P.angle - half + half * 2 * i / n, dx = Math.cos(an) * len, dy = Math.sin(an) * len, t = Math.min(1, rayWorld(P.x, P.y, dx, dy, 0) + 30 / len); g.lineTo(P.x + dx * t, P.y + dy * t); } g.closePath(); g.fill();
}
function drawLight(ox, oy) {
  const g = lx, s = zoom / 2; g.setTransform(1, 0, 0, 1, 0, 0); g.globalCompositeOperation = 'source-over'; g.clearRect(0, 0, light.width, light.height); g.fillStyle = 'rgba(5,8,17,.88)'; g.fillRect(0, 0, light.width, light.height);
  g.setTransform(s, 0, 0, s, -ox * s, -oy * s); g.globalCompositeOperation = 'destination-out';
  for (const l of MAP.lights) glow(g, l.x, l.y, l.r * (1 + Math.sin(time * 7 + l.x) * 0.015), 0.72);
  if (P) { glow(g, P.x, P.y, 200, 0.7); if (state !== 'menu') { cone(g, 0.56, 680, 0.45); cone(g, 0.4, 780, 0.8); } }
  for (const f of flashes) glow(g, f.x, f.y, f.r, 0.85 * f.t / f.max); for (const a of acids) glow(g, a.x, a.y, 60, 0.6);
  cx.setTransform(1, 0, 0, 1, 0, 0); cx.imageSmoothingEnabled = true; cx.drawImage(light, 0, 0, cv.width, cv.height);
}
function tint(x, y, r, c, a) { const q = cx.createRadialGradient(x, y, 0, x, y, r); q.addColorStop(0, c); q.addColorStop(1, 'rgba(0,0,0,0)'); cx.globalAlpha = a; cx.fillStyle = q; cx.beginPath(); cx.arc(x, y, r, 0, TAU); cx.fill(); cx.globalAlpha = 1; }

/* ---------- drawing: frame ---------- */
function draw() {
  const vw = W / zoom, vh = H / zoom, sk = calm ? 0 : shake * 0.55, ox = cam.x + rand(-sk, sk), oy = cam.y + rand(-sk, sk), S = zoom * dpr;
  const world = () => cx.setTransform(S, 0, 0, S, -ox * S, -oy * S), inView = (x, y, m) => x > ox - m && x < ox + vw + m && y > oy - m && y < oy + vh + m;
  cx.setTransform(1, 0, 0, 1, 0, 0); cx.fillStyle = '#0c0f0d'; cx.fillRect(0, 0, cv.width, cv.height); world();
  const sx = clamp(ox, 0, MAP.w), sy = clamp(oy, 0, MAP.h), ex = clamp(ox + vw, 0, MAP.w), ey = clamp(oy + vh, 0, MAP.h); if (ex > sx && ey > sy) cx.drawImage(ground, sx, sy, ex - sx, ey - sy, sx, sy, ex - sx, ey - sy);
  for (const d of drops) { if (d.t < 4 && Math.sin(d.t * 14) > 0.3) continue; const b = Math.sin(time * 4 + d.x) * 2; cx.save(); cx.translate(d.x, d.y + b); cx.fillStyle = 'rgba(0,0,0,.35)'; cx.fillRect(-9, -7 + 4, 22, 18);
    if (d.kind === 'health') { cx.fillStyle = '#ece6d6'; cx.fillRect(-11, -9, 22, 18); cx.fillStyle = '#c2352b'; cx.fillRect(-2.5, -6.5, 5, 13); cx.fillRect(-6.5, -2.5, 13, 5); }
    else if (d.kind === 'ammo') { cx.fillStyle = '#4e5b35'; cx.fillRect(-11, -9, 22, 18); cx.fillStyle = '#e0b34a'; for (let i = -1; i <= 1; i++) cx.fillRect(i * 6 - 1.5, -5, 3.5, 10); }
    else { cx.fillStyle = '#e8b23a'; cx.beginPath(); cx.moveTo(2, -13); cx.lineTo(-8, 3); cx.lineTo(-1, 3); cx.lineTo(-3, 13); cx.lineTo(8, -4); cx.lineTo(1, -4); cx.closePath(); cx.fill(); } cx.restore(); }
  for (const z of zombies) if (z.mode === 'aim') { cx.save(); cx.translate(z.x, z.y); cx.rotate(z.dir); cx.fillStyle = 'rgba(194,53,43,' + (0.18 + 0.12 * Math.sin(time * 30)) + ')'; cx.fillRect(0, -z.r, 460, z.r * 2); cx.restore(); }
  for (const z of zombies) { if (!inView(z.x, z.y, 90)) continue; cx.save(); cx.translate(z.x, z.y); cx.fillStyle = 'rgba(0,0,0,.33)'; cx.beginPath(); cx.ellipse(3, 5, z.r * 1.05, z.r * 0.95, 0, 0, TAU); cx.fill(); cx.rotate(z.angle + Math.sin(z.phase) * 0.09); if (z.fuse >= 0) cx.scale(1 + (0.6 - z.fuse) * 0.35, 1 + (0.6 - z.fuse) * 0.35); drawBody(cx, z, z.phase); cx.restore(); }
  if (P && state !== 'menu' && P.hp > 0) drawPlayer();
  for (const p of parts) { cx.globalAlpha = clamp(p.t / p.max, 0, 1); cx.fillStyle = p.c; cx.beginPath(); cx.arc(p.x, p.y, p.s, 0, TAU); cx.fill(); } cx.globalAlpha = 1;
  for (const o of OBS) if (o.kind === 'tree' && inView(o.x, o.y, 160)) canopy(o);
  drawLight(ox, oy); world();
  cx.globalCompositeOperation = 'lighter';
  for (const l of MAP.lights) if (inView(l.x, l.y, l.r)) tint(l.x, l.y, l.r * 0.8, l.color, 0.15);
  for (const f of flashes) { tint(f.x, f.y, f.r * 0.45, f.color, 0.6 * f.t / f.max); if (f.ring) { cx.strokeStyle = f.color; cx.globalAlpha = f.t / f.max; cx.lineWidth = 7 * f.t / f.max; cx.beginPath(); cx.arc(f.x, f.y, f.ring * (1.1 - f.t / f.max * 0.6), 0, TAU); cx.stroke(); cx.globalAlpha = 1; } }
  cx.lineCap = 'round'; for (const b of bullets) { if (b.blast) { if (b.gone > 26) { tint(b.x, b.y, 26, '#ffb35c', 0.6); cx.fillStyle = '#ffe0a8'; cx.beginPath(); cx.arc(b.x, b.y, 5, 0, TAU); cx.fill(); } continue; } const v = Math.hypot(b.vx, b.vy), l = Math.min(b.gone - 28, 42); if (l <= 0) continue; cx.strokeStyle = 'rgba(255,221,150,.9)'; cx.lineWidth = 2.6; cx.beginPath(); cx.moveTo(b.x, b.y); cx.lineTo(b.x - b.vx / v * l, b.y - b.vy / v * l); cx.stroke(); }
  for (const a of acids) { tint(a.x, a.y, 24, '#9be05a', 0.7); cx.fillStyle = '#c9ff86'; cx.beginPath(); cx.arc(a.x, a.y, 6, 0, TAU); cx.fill(); }
  // Eyes that shine in the dark
  for (const z of zombies) { if (!inView(z.x, z.y, 40)) continue; const c = Math.cos(z.angle), s = Math.sin(z.angle), f = z.r * 0.52, q = z.r * 0.2; cx.fillStyle = z.d.special === 'spit' ? '#b4ff5e' : z.d.special === 'explode' ? '#ffb04a' : '#ff5a48'; for (const e of [-q, q]) { cx.beginPath(); cx.arc(z.x + c * f - s * e, z.y + s * f + c * e, Math.max(1.5, z.r * 0.1), 0, TAU); cx.fill(); } }
  cx.globalCompositeOperation = 'source-over';
  for (const z of zombies) if (z.hp < z.maxHp && z.d.special !== 'boss' && z.r > 20) { cx.fillStyle = 'rgba(0,0,0,.6)'; cx.fillRect(z.x - 22, z.y - z.r - 13, 44, 5); cx.fillStyle = '#c2352b'; cx.fillRect(z.x - 22, z.y - z.r - 13, 44 * z.hp / z.maxHp, 5); }
  cx.textAlign = 'center'; for (const f of floats) { cx.globalAlpha = clamp(f.t * 2.4, 0, 1); cx.font = (f.b ? 'bold 19px' : '14px') + ' sans-serif'; cx.strokeStyle = 'rgba(0,0,0,.75)'; cx.lineWidth = 3; cx.strokeText(f.s, f.x, f.y); cx.fillStyle = f.c; cx.fillText(f.s, f.x, f.y); } cx.globalAlpha = 1;
  if (P && P.reloadT > 0 && state === 'playing') { cx.strokeStyle = 'rgba(0,0,0,.5)'; cx.lineWidth = 5; cx.beginPath(); cx.arc(P.x, P.y, 27, 0, TAU); cx.stroke(); cx.strokeStyle = '#e8b23a'; cx.lineWidth = 3; cx.beginPath(); cx.arc(P.x, P.y, 27, -Math.PI / 2, -Math.PI / 2 + TAU * (1 - P.reloadT / P.reloadLen)); cx.stroke(); }
  // Screen space
  cx.setTransform(dpr, 0, 0, dpr, 0, 0);
  if (state === 'playing') {
    if (!queue.length && zombies.length <= 6) for (const z of zombies) { const x = (z.x - ox) * zoom, y = (z.y - oy) * zoom; if (x > 0 && y > 0 && x < W && y < H) continue; const a = Math.atan2(y - H / 2, x - W / 2), px = clamp(x, 34, W - 34), py = clamp(y, 34, H - 34); cx.save(); cx.translate(px, py); cx.rotate(a); cx.fillStyle = '#e24b3f'; cx.beginPath(); cx.moveTo(13, 0); cx.lineTo(-8, -9); cx.lineTo(-8, 9); cx.closePath(); cx.fill(); cx.restore(); }
    if (!input.touch) { const g = C.weapons[P.weapon], q = 9 + g.spread * 55 + P.recoil * 6; cx.strokeStyle = '#000'; for (const pass of [4, 2]) { cx.lineWidth = pass; if (pass === 2) cx.strokeStyle = '#f2ecdc'; cx.beginPath(); for (const [i, j] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) { cx.moveTo(input.mx + i * q, input.my + j * q); cx.lineTo(input.mx + i * (q + 8), input.my + j * (q + 8)); } cx.stroke(); } cx.fillStyle = '#f2ecdc'; cx.fillRect(input.mx - 1, input.my - 1, 2, 2); }
  }
  if (P && state !== 'menu') { const low = P.hp / P.maxHp < 0.35 ? (0.35 - P.hp / P.maxHp) * 1.3 * (0.8 + 0.2 * Math.sin(time * 5)) : 0, a = Math.max(hurt * 0.45, low); if (a > 0.01) { const q = cx.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.3, W / 2, H / 2, Math.max(W, H) * 0.65); q.addColorStop(0, 'rgba(150,15,10,0)'); q.addColorStop(1, 'rgba(150,15,10,' + a + ')'); cx.fillStyle = q; cx.fillRect(0, 0, W, H); } }
}

/* ---------- HUD ---------- */
const last = {}; function put(id, v) { if (last[id] !== v) { last[id] = v; $(id).textContent = v; } } function wide(id, f) { const v = (clamp(f, 0, 1) * 100).toFixed(1) + '%'; if (last[id] !== v) { last[id] = v; $(id).style.width = v; } }
function on(id, cls, v) { const k = id + cls; if (last[k] !== v) { last[k] = v; $(id).classList.toggle(cls, v); } }
function hud() {
  if (!P || state === 'menu') return; const g = C.weapons[P.weapon], s = P.guns[P.weapon]; if (!s) return;
  wide('hp-fill', P.hp / P.maxHp); put('hp-text', Math.ceil(P.hp) + ' / ' + Math.round(P.maxHp)); wide('dash-fill', 1 - P.dashCd / P.dashCooldown);
  put('wave', 'Wave ' + wave); put('left', queue.length + zombies.length + ' left'); put('score', score.toLocaleString('en')); const m = Math.min(5, 1 + Math.floor(combo / 8)); put('combo', combo >= 3 ? combo + ' kills' + (m > 1 ? ', score x' + m : '') : '');
  put('weapon-name', P.reloadT > 0 ? g.name + ', reloading' : g.name); put('ammo-mag', String(s.mag)); put('ammo-reserve', s.reserve === Infinity ? '' : '/ ' + s.reserve); on('ammo', 'low', s.mag <= magSize(P.weapon) * 0.25); on('rage', 'on', P.rage > 0);
  const key = Object.keys(P.guns).join() + P.weapon; if (last.slots !== key) { last.slots = key; const box = $('weapon-slots'); box.textContent = ''; Object.keys(C.weapons).forEach((id, i) => { if (!P.guns[id]) return; const e = document.createElement('span'); e.textContent = i + 1 + ' ' + C.weapons[id].name; if (id === P.weapon) e.className = 'on'; box.append(e); }); }
  const b = zombies.find(z => z.d.special === 'boss'); on('boss', 'on', !!b); if (b) { put('boss-name', b.d.name); wide('boss-fill', b.hp / b.maxHp); }
}

/* ---------- input ---------- */
const input = { left: false, right: false, up: false, down: false, fire: false, dash: false, reload: false, mx: W / 2 + 100, my: H / 2, wx: 0, wy: 0, tx: 0, ty: 0, ax: 0, ay: 0, touch: false };
const KEYS = { KeyW: 'up', ArrowUp: 'up', KeyS: 'down', ArrowDown: 'down', KeyA: 'left', ArrowLeft: 'left', KeyD: 'right', ArrowRight: 'right' };
let started = false; function wake() { if (!started) { started = true; A.init(); A.setMuted(muted); A.music('menu'); } }
addEventListener('keydown', e => {
  wake(); if (e.ctrlKey || e.metaKey || e.altKey) return;
  if (KEYS[e.code]) { input[KEYS[e.code]] = true; if (state === 'playing') e.preventDefault(); return; } if (e.repeat) return;
  if (e.code === 'KeyM') { mute(); return; }
  if (state === 'playing') { if (e.code === 'Space' || e.code === 'ShiftLeft' || e.code === 'ShiftRight') { input.dash = true; e.preventDefault(); } else if (e.code === 'KeyR') input.reload = true; else if (e.code === 'Escape' || e.code === 'KeyP') pause(); else if (/^Digit[1-9]$/.test(e.code)) switchTo(Object.keys(C.weapons)[+e.code[5] - 1]); }
  else if (state === 'paused') { if (e.code === 'Escape' || e.code === 'KeyP') resume(); }
  else if (state === 'upgrade' && /^Digit[1-3]$/.test(e.code)) { const b = $('upgrade-cards').children[+e.code[5] - 1]; if (b) b.click(); }
});
addEventListener('keyup', e => { if (KEYS[e.code]) input[KEYS[e.code]] = false; });
addEventListener('mousemove', e => { input.mx = e.clientX; input.my = e.clientY; });
cv.addEventListener('mousedown', e => { if (e.button === 0 && !input.touch) input.fire = true; }); addEventListener('mouseup', () => { if (!input.touch) input.fire = false; });
addEventListener('pointerdown', wake); addEventListener('contextmenu', e => e.preventDefault());
addEventListener('wheel', e => { if (state === 'playing') cycle(e.deltaY > 0 ? 1 : -1); }, { passive: true });
function release() { input.left = input.right = input.up = input.down = input.fire = false; input.tx = input.ty = input.ax = input.ay = 0; }
function pause() { if (state === 'playing') { setState('paused'); release(); A.music('calm'); } }
function resume() { if (state === 'paused') { setState('playing'); A.music(zombies.some(z => z.d.special === 'boss') ? 'boss' : 'fight'); } }
addEventListener('blur', () => { release(); pause(); }); document.addEventListener('visibilitychange', () => { if (document.hidden) pause(); });
function showMute() { $('btn-mute').textContent = muted ? 'Sound off' : 'Sound on'; $('btn-mute').setAttribute('aria-pressed', muted); }
function mute() { muted = !muted; A.setMuted(muted); showMute(); try { localStorage.setItem('gs_muted', muted ? '1' : '0'); } catch (e) {} }
function toMenu() { setState('menu'); $('touch-help').hidden = !input.touch; A.music('menu'); showBest(); zombies = []; bullets = []; acids = []; parts = []; floats = []; drops = []; flashes = []; queue = []; P = null; }
function showBest() { $('best-line').textContent = best ? 'Best score: ' + best.toLocaleString('en') : ''; }
$('btn-start').onclick = $('btn-again').onclick = e => { e.currentTarget.blur(); startGame(); }; $('btn-resume').onclick = resume; $('btn-quit').onclick = $('btn-menu').onclick = toMenu; $('btn-pause').onclick = pause; $('btn-mute').onclick = e => { mute(); e.currentTarget.blur(); };
// Touch: left half of the screen moves, right half aims and fires
const sticks = {};
function moveStick(t) { const s = sticks[t.identifier]; if (!s) return; let dx = t.clientX - s.x, dy = t.clientY - s.y; const l = Math.hypot(dx, dy), m = 46; if (l > m) { dx *= m / l; dy *= m / l; } s.el.firstElementChild.style.transform = 'translate(' + dx + 'px,' + dy + 'px)'; if (s.move) { input.tx = dx / m; input.ty = dy / m; } else { input.ax = dx; input.ay = dy; input.fire = Math.hypot(dx, dy) > 12; } }
cv.addEventListener('touchstart', e => { e.preventDefault(); wake(); if (!input.touch) { input.touch = true; document.body.classList.add('touch'); } for (const t of e.changedTouches) { const move = t.clientX < W / 2, el = $(move ? 'stick-move' : 'stick-aim'); el.style.cssText = 'left:' + (t.clientX - 62) + 'px;top:' + (t.clientY - 62) + 'px;right:auto;bottom:auto'; sticks[t.identifier] = { x: t.clientX, y: t.clientY, move, el }; } }, { passive: false });
cv.addEventListener('touchmove', e => { e.preventDefault(); for (const t of e.changedTouches) moveStick(t); }, { passive: false });
const endStick = e => { for (const t of e.changedTouches) { const s = sticks[t.identifier]; if (!s) continue; s.el.style.cssText = ''; s.el.firstElementChild.style.transform = ''; if (s.move) input.tx = input.ty = 0; else { input.ax = input.ay = 0; input.fire = false; } delete sticks[t.identifier]; } }; cv.addEventListener('touchend', endStick); cv.addEventListener('touchcancel', endStick);
if (window.matchMedia && matchMedia('(pointer:coarse)').matches) { input.touch = true; document.body.classList.add('touch'); }
$('t-dash').onclick = () => { input.dash = true; }; $('t-swap').onclick = () => cycle(1); $('t-reload').onclick = () => { input.reload = true; };

/* ---------- loop ---------- */
function follow(dt) {
  const vw = W / zoom, vh = H / zoom; let tx, ty;
  if (P && state !== 'menu') { const la = input.touch ? 60 : 0; tx = P.x - vw / 2 + (input.touch ? Math.cos(P.angle) * la : (input.mx / W - 0.5) * 190); ty = P.y - vh / 2 + (input.touch ? Math.sin(P.angle) * la : (input.my / H - 0.5) * 150); }
  else { tx = MAP.w / 2 - vw / 2 + Math.sin(time * 0.12) * 380; ty = MAP.h / 2 - vh / 2 + Math.cos(time * 0.09) * 240; }
  const lim = (v, view, size) => view > size ? (size - view) / 2 : clamp(v, -30, size - view + 30); const k = Math.min(1, dt * 7); cam.x += (lim(tx, vw, MAP.w) - cam.x) * k; cam.y += (lim(ty, vh, MAP.h) - cam.y) * k;
}
let prev = 0;
function frame(t) {
  requestAnimationFrame(frame); let dt = Math.min(0.05, (t - prev) / 1000 || 0); prev = t;
  if (state === 'playing') { const n = dt > 0.022 ? Math.ceil(dt / 0.017) : 1; for (let i = 0; i < n && state === 'playing'; i++) update(dt / n); } else if (state === 'menu') time += dt; else if (state === 'over') { time += dt; stepEffects(dt); }
  if (bannerT > 0) { bannerT -= dt; if (bannerT <= 0 || state !== 'playing') { bannerT = 0; $('banner').classList.remove('on'); } }
  if (state !== 'paused') follow(dt); draw(); hud();
}
toMenu(); showMute(); cam.x = MAP.w / 2 - W / zoom / 2; cam.y = MAP.h / 2 - H / zoom / 2; requestAnimationFrame(frame);

// For testing from the browser console or an automated test
window.GAME = { start: startGame, spawn, step: update, input, explode, get state() { return state; }, get player() { return P; }, get zombies() { return zombies; }, get bullets() { return bullets; }, get drops() { return drops; }, get queue() { return queue; }, get wave() { return wave; }, set wave(n) { wave = n; }, get score() { return score; }, get kills() { return kills; }, clear() { queue = []; zombies = []; }, get cam() { return cam; }, get zoom() { return zoom; } };
})();
