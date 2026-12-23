// OWNER: Agent 2. Weapons, zombies, waves, upgrades and the map.
// Keep the field names, because js/main.js reads them.
(function () {
  'use strict';

  function box(kind, x, y, w, h) { return { x: x, y: y, w: w, h: h, kind: kind }; }

  // fireRate = shots per second, spread = radians, reload = seconds, speed/range = pixels.
  // ammo = spare bullets when you first get it (Infinity = never runs out).
  // unlockWave = the weapon is given to the player when this wave starts.
  // blast = the bullet explodes with this radius instead of hitting one zombie. len = drawn length.
  var weapons = {
    pistol:   { name: 'Pistol',   damage: 24,  fireRate: 5,   speed: 1000, spread: 0.03, pellets: 1, pierce: 0, mag: 12, reload: 0.9, range: 700,  ammo: Infinity, unlockWave: 1, knock: 90,  shake: 2, sound: 'pistol' },
    smg:      { name: 'SMG',      damage: 14,  fireRate: 13,  speed: 1050, spread: 0.10, pellets: 1, pierce: 0, mag: 32, reload: 1.3, range: 620,  ammo: 160, unlockWave: 2, knock: 50,  shake: 2, sound: 'smg' },
    shotgun:  { name: 'Shotgun',  damage: 16,  fireRate: 1.5, speed: 950,  spread: 0.30, pellets: 8, pierce: 0, mag: 6,  reload: 1.6, range: 420,  ammo: 36,  unlockWave: 4, knock: 150, shake: 7, sound: 'shotgun' },
    rifle:    { name: 'Rifle',    damage: 85,  fireRate: 2.2, speed: 1600, spread: 0.01, pellets: 1, pierce: 3, mag: 8,  reload: 1.7, range: 1100, ammo: 40,  unlockWave: 6, knock: 180, shake: 6, sound: 'rifle' },
    launcher: { name: 'Launcher', damage: 135, fireRate: 1.2, speed: 640,  spread: 0.02, pellets: 1, pierce: 0, mag: 4,  reload: 2.1, range: 620,  ammo: 14,  unlockWave: 8, knock: 260, shake: 5, sound: 'launcher', blast: 110, len: 28 }
  };

  // special: null | 'spit' (shoots acid) | 'explode' (blows up near you) | 'boss' (charges, health bar)
  //          | 'split' (leaves splitInto = [type, how many] behind when it dies)
  var zombies = {
    walker:   { name: 'Walker',   hp: 45,   speed: 62,  damage: 9,  radius: 16, skin: '#7f9b62', shirt: '#4a5568', score: 10,  special: null },
    runner:   { name: 'Runner',   hp: 28,   speed: 138, damage: 7,  radius: 13, skin: '#a3ad6b', shirt: '#8c3b3b', score: 15,  special: null },
    crawler:  { name: 'Crawler',  hp: 16,   speed: 112, damage: 5,  radius: 10, skin: '#b9a98c', shirt: '#6b4a4a', score: 5,   special: null },
    spitter:  { name: 'Spitter',  hp: 55,   speed: 58,  damage: 11, radius: 16, skin: '#6fbf5a', shirt: '#3c5a34', score: 25,  special: 'spit' },
    exploder: { name: 'Exploder', hp: 55,   speed: 84,  damage: 30, radius: 19, skin: '#c78d4e', shirt: '#7a3e1d', score: 25,  special: 'explode' },
    stitched: { name: 'Stitched', hp: 120,  speed: 54,  damage: 14, radius: 21, skin: '#b08fa0', shirt: '#54425f', score: 35,  special: 'split', splitInto: ['crawler', 3] },
    brute:    { name: 'Brute',    hp: 260,  speed: 46,  damage: 24, radius: 27, skin: '#5d7a55', shirt: '#2f3542', score: 60,  special: null },
    boss:     { name: 'The Butcher', hp: 900, speed: 58, damage: 24, radius: 42, skin: '#8a5a5a', shirt: '#e0d6c8', score: 500, special: 'boss' }
  };

  // Called at the start of each wave. groups = [type, how many], interval = seconds between spawns.
  // Waves 1 to 5 teach one new thing each. From wave 6 on, every wave has a theme that repeats
  // every 5 waves: normal, runners, exploders, brutes, boss.
  function wave(n) {
    var hpScale = n <= 5 ? 1 + (n - 1) * 0.05 : 1.2 + (n - 5) * 0.18, interval = Math.max(0.2, 0.9 - n * 0.06), title = '', g;
    function f(x) { return Math.floor(x); }

    if (n === 1) g = [['walker', 8]];
    else if (n === 2) g = [['walker', 10], ['runner', 3]];
    else if (n === 3) g = [['walker', 12], ['runner', 4], ['spitter', 2]];
    else if (n === 4) g = [['walker', 13], ['runner', 6], ['spitter', 2], ['exploder', 2]];
    else if (n === 5) { title = 'The Butcher'; g = [['walker', 10], ['runner', 3], ['spitter', 1], ['boss', 1]]; }
    else {
      var theme = n % 5;
      if (theme === 1) {          // everything at once
        g = [['walker', 6 + n * 2], ['runner', f(n * 1.2)], ['spitter', f(n / 2)], ['exploder', f(n / 2.5)], ['stitched', f(n / 3)], ['brute', f(n / 5)]];
      } else if (theme === 2) {   // many weak, fast ones
        title = 'Rush hour'; interval *= 0.65;
        g = [['walker', n + 4], ['runner', f(n * 5)], ['spitter', f(n / 3)]];
      } else if (theme === 3) {   // shoot them early and they clear the crowd for you
        title = 'Handle with care'; interval *= 0.85;
        g = [['walker', f(n * 2.6)], ['runner', n], ['exploder', f(n * 1.3)], ['stitched', f(n / 3)]];
      } else if (theme === 4) {   // slow and tough
        title = 'Heavy lifting'; interval *= 1.2;
        g = [['walker', n + 4], ['spitter', f(n / 2)], ['stitched', f(n / 1.8)], ['brute', f(n / 2.2)]];
      } else {
        title = n >= 20 ? 'Butchers' : 'The Butcher is back';
        g = [['walker', n + 2], ['runner', f(n * 0.7)], ['spitter', f(n / 4)], ['exploder', f(n / 4)], ['stitched', f(n / 6)], ['boss', Math.ceil(n / 14)]];
      }
    }
    return {
      groups: g.filter(function (x) { return x[1] > 0; }),
      interval: Math.max(0.16, interval), hpScale: hpScale, title: title,
      dmgScale: 1 + Math.max(0, n - 10) * 0.07,                       // from wave 11 on, mistakes cost more
      speedScale: 1 + Math.min(0.3, Math.max(0, n - 10) * 0.03)       // capped, so you can always outrun them
    };
  }

  // After each wave the player picks 1 of 3. p = player stats, see newPlayer() in js/main.js.
  var upgrades = [
    { id: 'hp',     name: 'Thick Skin',     desc: '+25 max health, and heal 25',       max: 5, apply: function (p) { p.maxHp += 25; p.hp = Math.min(p.maxHp, p.hp + 25); } },
    { id: 'dmg',    name: 'Hollow Points',  desc: '+18% bullet damage',                max: 6, apply: function (p) { p.damageMul *= 1.18; } },
    { id: 'rate',   name: 'Quick Trigger',  desc: '+15% fire rate',                    max: 5, apply: function (p) { p.fireRateMul *= 1.15; } },
    { id: 'reload', name: 'Fast Hands',     desc: '25% faster reload',                 max: 4, apply: function (p) { p.reloadMul *= 0.75; } },
    { id: 'speed',  name: 'Running Shoes',  desc: '+10% move speed',                   max: 4, apply: function (p) { p.speed *= 1.10; } },
    { id: 'pierce', name: 'Drill Rounds',   desc: 'Bullets go through 1 more zombie',  max: 3, apply: function (p) { p.pierce += 1; } },
    { id: 'crit',   name: 'Headshots',      desc: '+10% chance to deal double damage', max: 4, apply: function (p) { p.crit += 0.10; } },
    { id: 'regen',  name: 'Field Medic',    desc: 'Heal 1 health per second',          max: 3, apply: function (p) { p.regen += 1; } },
    { id: 'dash',   name: 'Adrenaline',     desc: 'Dash recharges 30% faster',         max: 3, apply: function (p) { p.dashCooldown *= 0.7; } },
    { id: 'mag',    name: 'Taped Magazines', desc: '+30% bullets per magazine',        max: 3, apply: function (p) { p.magMul = (p.magMul || 1) * 1.3; } },
    { id: 'ammo',   name: 'Deep Pockets',   desc: '+50% ammo from ammo boxes',         max: 2, apply: function (p) { p.ammoMul = (p.ammoMul || 1) * 1.5; } },
    { id: 'steal',  name: 'Night Hunger',   desc: 'Heal 1 health per kill',            max: 3, apply: function (p) { p.lifesteal = (p.lifesteal || 0) + 1; } },
    { id: 'blast',  name: 'Firecrackers',   desc: '7% chance that a hit explodes',     max: 3, apply: function (p) { p.blastChance = (p.blastChance || 0) + 0.07; } },
    { id: 'supply', name: 'Supply Drop',    desc: 'Heal fully and restock every weapon', max: 20, apply: function (p) {
      p.hp = p.maxHp;
      Object.keys(p.guns).forEach(function (id) { if (weapons[id].ammo !== Infinity) p.guns[id].reserve += Math.ceil(weapons[id].ammo * 0.7); });
    } }
  ];

  // kind: 'crate' | 'car' | 'wall' | 'tree' | 'grave'. Walls at least 30px thick. Things either touch
  // or leave a gap of at least 88px, because the boss is 84px wide.
  // Two roads cross in the middle (x 1075 to 1325 and y 775 to 1025) and split the map in four.
  // Car colours come from (x + y) % 4 in js/main.js, that's why some positions look odd.
  var map = {
    w: 2400, h: 1800, start: { x: 1200, y: 900 },
    obstacles: [
      // North-west: the cemetery, with a ruined chapel that is open to the south
      box('grave', 200, 230, 44, 30), box('grave', 340, 230, 44, 30), box('grave', 480, 230, 44, 30), box('grave', 620, 230, 44, 30),
      box('grave', 200, 360, 44, 30), box('grave', 480, 360, 44, 30), box('grave', 620, 360, 44, 30),
      box('grave', 200, 490, 44, 30), box('grave', 340, 490, 44, 30), box('grave', 620, 490, 44, 30),
      box('wall', 790, 170, 220, 36), box('wall', 790, 206, 36, 90), box('wall', 974, 206, 36, 200),
      box('tree', 440, 600, 60, 60), box('tree', 800, 560, 60, 60), box('tree', 130, 620, 60, 60),

      // North-east: the car park. The cars stand in the painted bays, except one that crashed.
      box('car', 1425, 172, 66, 130), box('car', 1607, 171, 66, 130), box('car', 1975, 172, 66, 130), box('car', 2159, 173, 66, 130),
      box('car', 1515, 508, 66, 130), box('car', 1800, 489, 130, 66), box('car', 2067, 507, 66, 130),
      box('crate', 1800, 250, 54, 54), box('crate', 1800, 304, 54, 54),

      // South-west: a house without a roof. Two rooms, a door on every side.
      box('wall', 240, 1160, 220, 36), box('wall', 590, 1160, 250, 36),
      box('wall', 240, 1196, 36, 150), box('wall', 240, 1470, 36, 130),
      box('wall', 804, 1196, 36, 120), box('wall', 804, 1440, 36, 160),
      box('wall', 240, 1600, 260, 36), box('wall', 640, 1600, 200, 36),
      box('wall', 520, 1310, 36, 180), box('crate', 650, 1360, 54, 54),
      box('crate', 935, 1230, 54, 54), box('tree', 940, 1500, 60, 60),

      // South-east: the park, with a broken monument in the middle
      box('wall', 1770, 1330, 150, 36), box('wall', 1770, 1366, 36, 100),
      box('tree', 1460, 1160, 60, 60), box('tree', 1700, 1130, 60, 60), box('tree', 2000, 1180, 60, 60), box('tree', 2220, 1130, 60, 60),
      box('tree', 1540, 1380, 60, 60), box('tree', 2110, 1420, 60, 60), box('tree', 1440, 1600, 60, 60), box('tree', 1700, 1610, 60, 60), box('tree', 1990, 1620, 60, 60),

      // On the roads: wrecks and a barricade
      box('car', 840, 802, 130, 66), box('car', 1420, 932, 130, 66), box('car', 400, 921, 130, 66), box('car', 1960, 803, 130, 66),
      box('car', 1100, 441, 66, 130), box('car', 1240, 1302, 66, 130),
      box('crate', 1240, 270, 54, 54), box('crate', 1100, 1540, 54, 54), box('crate', 1154, 1540, 54, 54)
    ],
    // Painted on the ground, no collision. Roads are drawn on top.
    areas: [
      { x: 1390, y: 110, w: 890, h: 540, kind: 'asphalt', bays: true },                                          // car park
      { x: 276, y: 1196, w: 528, h: 404, kind: 'floor' }, { x: 826, y: 206, w: 148, h: 200, kind: 'floor' },     // house, chapel
      { x: 270, y: 300, w: 44, h: 470, kind: 'path' }, { x: 270, y: 446, w: 600, h: 36, kind: 'path' },          // between the graves
      { x: 870, y: 406, w: 60, h: 370, kind: 'path' },                                                           // road to chapel
      { x: 1330, y: 1270, w: 1000, h: 46, kind: 'path' }, { x: 1950, y: 1316, w: 46, h: 424, kind: 'path' }      // park
    ],
    lights: [
      { x: 1200, y: 900,  r: 330, color: '#ffcf87' },                                                  // crossroads
      { x: 900,  y: 300,  r: 230, color: '#ff9d5c' }, { x: 410,  y: 425,  r: 210, color: '#8fd6b0' },  // chapel, graves
      { x: 1740, y: 400,  r: 270, color: '#9cc8ff' }, { x: 2200, y: 400,  r: 190, color: '#9cc8ff' },  // car park
      { x: 400,  y: 1330, r: 220, color: '#ffb066' }, { x: 690,  y: 1500, r: 210, color: '#ff8f5a' },  // house
      { x: 1880, y: 1440, r: 250, color: '#c4d8a0' },                                                  // park
      { x: 300,  y: 860,  r: 220, color: '#ffcf87' }, { x: 2130, y: 940,  r: 220, color: '#ffcf87' }   // road ends
    ]
  };

  window.CONTENT = { weapons: weapons, zombies: zombies, wave: wave, upgrades: upgrades, map: map };
})();
