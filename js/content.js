// OWNER: Agent 2. Agent 1 wrote this starter version so the game runs. Change anything
// inside, but keep the field names, because js/main.js reads them.
window.CONTENT = {
  // fireRate = shots per second, spread = radians, reload = seconds, speed/range = pixels.
  // ammo = spare bullets when you first get it (Infinity = never runs out).
  // unlockWave = the weapon is given to the player when this wave starts.
  weapons: {
    pistol:  { name: 'Pistol',  damage: 22, fireRate: 5,   speed: 1000, spread: 0.03, pellets: 1, pierce: 0, mag: 12, reload: 0.9, range: 700, ammo: Infinity, unlockWave: 1, knock: 90,  shake: 2, sound: 'pistol' },
    smg:     { name: 'SMG',     damage: 14, fireRate: 13,  speed: 1050, spread: 0.10, pellets: 1, pierce: 0, mag: 32, reload: 1.3, range: 620, ammo: 160, unlockWave: 2, knock: 50,  shake: 2, sound: 'smg' },
    shotgun: { name: 'Shotgun', damage: 15, fireRate: 1.5, speed: 950,  spread: 0.32, pellets: 8, pierce: 0, mag: 6,  reload: 1.6, range: 420, ammo: 36,  unlockWave: 4, knock: 150, shake: 7, sound: 'shotgun' },
    rifle:   { name: 'Rifle',   damage: 80, fireRate: 2.2, speed: 1600, spread: 0.01, pellets: 1, pierce: 3, mag: 8,  reload: 1.7, range: 1100, ammo: 40, unlockWave: 6, knock: 180, shake: 6, sound: 'rifle' }
  },
  // special: null | 'spit' (shoots acid) | 'explode' (blows up near you) | 'boss' (charges, health bar)
  zombies: {
    walker:   { name: 'Walker',   hp: 45,   speed: 62,  damage: 9,  radius: 16, skin: '#7f9b62', shirt: '#4a5568', score: 10,  special: null },
    runner:   { name: 'Runner',   hp: 28,   speed: 138, damage: 7,  radius: 13, skin: '#a3ad6b', shirt: '#8c3b3b', score: 15,  special: null },
    spitter:  { name: 'Spitter',  hp: 55,   speed: 58,  damage: 11, radius: 16, skin: '#6fbf5a', shirt: '#3c5a34', score: 25,  special: 'spit' },
    exploder: { name: 'Exploder', hp: 60,   speed: 92,  damage: 32, radius: 19, skin: '#c78d4e', shirt: '#7a3e1d', score: 25,  special: 'explode' },
    brute:    { name: 'Brute',    hp: 260,  speed: 46,  damage: 24, radius: 27, skin: '#5d7a55', shirt: '#2f3542', score: 60,  special: null },
    boss:     { name: 'The Butcher', hp: 1500, speed: 60, damage: 34, radius: 42, skin: '#8a5a5a', shirt: '#e0d6c8', score: 500, special: 'boss' }
  },
  // Called at the start of each wave. groups = [type, how many], interval = seconds between spawns.
  wave: function (n) {
    var g = [['walker', 6 + n * 2]];
    if (n >= 2) g.push(['runner', Math.floor(n * 1.5)]);
    if (n >= 3) g.push(['spitter', Math.floor(n / 1.5)]);
    if (n >= 4) g.push(['exploder', Math.floor(n / 2)]);
    if (n >= 5) g.push(['brute', Math.floor((n - 2) / 3)]);
    if (n % 5 === 0) g.push(['boss', Math.ceil(n / 10)]);
    return { groups: g, interval: Math.max(0.18, 0.9 - n * 0.06), hpScale: 1 + (n - 1) * 0.08, title: n % 5 === 0 ? 'Boss wave' : '' };
  },
  // After each wave the player picks 1 of 3. p = player stats, see newPlayer() in js/main.js.
  upgrades: [
    { id: 'hp',     name: 'Thick Skin',    desc: '+25 max health, and heal 25',  max: 5, apply: function (p) { p.maxHp += 25; p.hp = Math.min(p.maxHp, p.hp + 25); } },
    { id: 'dmg',    name: 'Hollow Points', desc: '+18% bullet damage',           max: 6, apply: function (p) { p.damageMul *= 1.18; } },
    { id: 'rate',   name: 'Quick Trigger', desc: '+15% fire rate',               max: 5, apply: function (p) { p.fireRateMul *= 1.15; } },
    { id: 'reload', name: 'Fast Hands',    desc: '25% faster reload',            max: 4, apply: function (p) { p.reloadMul *= 0.75; } },
    { id: 'speed',  name: 'Running Shoes', desc: '+10% move speed',              max: 4, apply: function (p) { p.speed *= 1.10; } },
    { id: 'pierce', name: 'Drill Rounds',  desc: 'Bullets go through 1 more zombie', max: 3, apply: function (p) { p.pierce += 1; } },
    { id: 'crit',   name: 'Headshots',     desc: '+10% chance to deal double damage', max: 4, apply: function (p) { p.crit += 0.10; } },
    { id: 'regen',  name: 'Field Medic',   desc: 'Heal 1 health per second',     max: 3, apply: function (p) { p.regen += 1; } },
    { id: 'dash',   name: 'Adrenaline',    desc: 'Dash recharges 30% faster',    max: 3, apply: function (p) { p.dashCooldown *= 0.7; } }
  ],
  // kind: 'crate' | 'car' | 'wall' | 'tree'. Leave gaps of at least 80px so zombies fit through.
  map: {
    w: 2400, h: 1800, start: { x: 1200, y: 900 },
    obstacles: [
      { x: 560, y: 420, w: 300, h: 36, kind: 'wall' }, { x: 560, y: 456, w: 36, h: 200, kind: 'wall' },
      { x: 1560, y: 420, w: 300, h: 36, kind: 'wall' }, { x: 1824, y: 456, w: 36, h: 200, kind: 'wall' },
      { x: 560, y: 1340, w: 300, h: 36, kind: 'wall' }, { x: 560, y: 1140, w: 36, h: 200, kind: 'wall' },
      { x: 1560, y: 1340, w: 300, h: 36, kind: 'wall' }, { x: 1824, y: 1140, w: 36, h: 200, kind: 'wall' },
      { x: 940, y: 640, w: 130, h: 66, kind: 'car' }, { x: 1360, y: 1090, w: 130, h: 66, kind: 'car' },
      { x: 260, y: 860, w: 66, h: 130, kind: 'car' }, { x: 2080, y: 820, w: 66, h: 130, kind: 'car' },
      { x: 1380, y: 640, w: 54, h: 54, kind: 'crate' }, { x: 1434, y: 640, w: 54, h: 54, kind: 'crate' },
      { x: 960, y: 1120, w: 54, h: 54, kind: 'crate' }, { x: 906, y: 1120, w: 54, h: 54, kind: 'crate' },
      { x: 1170, y: 300, w: 54, h: 54, kind: 'crate' }, { x: 1170, y: 1480, w: 54, h: 54, kind: 'crate' },
      { x: 300, y: 260, w: 60, h: 60, kind: 'tree' }, { x: 2060, y: 280, w: 60, h: 60, kind: 'tree' },
      { x: 280, y: 1480, w: 60, h: 60, kind: 'tree' }, { x: 2080, y: 1500, w: 60, h: 60, kind: 'tree' }
    ],
    lights: [ { x: 1200, y: 900, r: 330, color: '#ffcf87' }, { x: 710, y: 540, r: 240, color: '#ff9d5c' }, { x: 1710, y: 1260, r: 240, color: '#ff9d5c' }, { x: 1710, y: 540, r: 220, color: '#9cc8ff' }, { x: 710, y: 1260, r: 220, color: '#9cc8ff' } ]
  }
};
