// OWNER: Agent 2. All sound is made in code, there are no audio files.
// Sounds: pistol smg shotgun rifle launcher reload empty hit zombie_die zombie_groan spit explosion
//         player_hurt dash pickup wave_start wave_clear upgrade game_over
// Moods for music(): 'menu' | 'calm' | 'fight' | 'boss' | 'off'
//
// How it works:
// - Every sound effect is computed once into a buffer (with a few variants), so firing the SMG
//   only costs one buffer player per shot.
// - Each sound has a limit on how many copies overlap ("max") and how close together they may
//   start ("gap", seconds), so a big horde stays readable instead of turning into noise.
// - Music is a small step sequencer that schedules notes slightly ahead of time.
(function () {
  'use strict';

  var SR = 44100, TAU = Math.PI * 2;
  var MAX_VOICES = 26;      // all sound effects together
  var MUSIC_LEVEL = 0.42;

  // ---------------------------------------------------------------- synth helpers

  function noise() { return Math.random() * 2 - 1; }
  function rand(a, b) { return a + Math.random() * (b - a); }
  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
  function slide(a, b, t) { return a * Math.pow(b / a, clamp(t, 0, 1)); }   // exponential glide
  function fade(t, speed) { return t < 0 ? 0 : Math.exp(-t * speed); }
  function swell(t, attack, dur) {                                          // up, then down to 0
    if (t < 0 || t > dur) return 0;
    return t < attack ? t / attack : Math.pow(1 - (t - attack) / (dur - attack), 1.5);
  }
  function drive(x, amount) { return Math.tanh(x * amount); }
  function midi(n) { return 440 * Math.pow(2, (n - 69) / 12); }

  // Stable state-variable filter. After run(), read .lp, .bp or .hp.
  function Filter() { this.a = 0; this.b = 0; this.lp = 0; this.bp = 0; this.hp = 0; }
  Filter.prototype.run = function (x, freq, q) {
    var g = Math.tan(Math.PI * clamp(freq, 10, SR * 0.45) / SR), k = 1 / q;
    var a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2;
    var v3 = x - this.b, v1 = a1 * this.a + a2 * v3, v2 = this.b + a2 * this.a + a3 * v3;
    this.a = 2 * v1 - this.a;
    this.b = 2 * v2 - this.b;
    this.bp = v1; this.lp = v2; this.hp = x - k * v1 - v2;
    return this;
  };

  // Oscillator that keeps its phase, so pitch can glide without clicks.
  function Osc() { this.p = 0; }
  Osc.prototype.sin = function (f) { this.p += f / SR; return Math.sin(this.p * TAU); };
  Osc.prototype.saw = function (f) { this.p += f / SR; return 2 * (this.p % 1) - 1; };
  Osc.prototype.sqr = function (f) { this.p += f / SR; return this.p % 1 < 0.5 ? 1 : -1; };

  function click(t, at, f, tone) {   // small mechanical click, used by reload and empty
    var d = t - at;
    if (d < 0 || d > 0.05) return 0;
    f.run(noise(), tone, 3);
    return f.bp * fade(d, 130) * 2 + Math.sin(d * TAU * tone * 0.5) * fade(d, 190) * 0.6;
  }

  function gun(o) {   // shared recipe: crack (bright noise) + body (dark noise) + thump (low sine)
    return function () {
      var crack = new Filter(), body = new Filter(), thump = new Osc(), r = rand(0.95, 1.05);
      return function (t) {
        crack.run(noise(), o.crackHz * r, 0.8);
        body.run(noise(), slide(o.bodyHz, 180, t / o.len) * r, 0.7);
        return drive(
          crack.bp * fade(t, o.crackFade) * o.crack * 1.6 +
          body.lp * fade(t, o.bodyFade) * o.body +
          thump.sin(slide(o.thumpHz, 42, t / 0.12) * r) * fade(t, o.thumpFade) * o.thump, 1.8);
      };
    };
  }

  // ---------------------------------------------------------------- sound effects
  // dur = seconds, level = peak loudness, n = variants, max / gap = see top of file,
  // big = always plays, even if the total voice limit is reached.

  var SFX = {
    pistol: {
      dur: 0.3, level: 0.5, n: 3, max: 4, gap: 0.03,
      make: gun({ len: 0.2, crackHz: 2600, crackFade: 60, crack: 0.9, bodyHz: 3200, bodyFade: 24, body: 1.3, thumpHz: 190, thumpFade: 26, thump: 1 })
    },
    smg: {
      dur: 0.17, level: 0.36, n: 4, max: 4, gap: 0.03,
      make: gun({ len: 0.12, crackHz: 3200, crackFade: 85, crack: 0.8, bodyHz: 3800, bodyFade: 40, body: 1.2, thumpHz: 230, thumpFade: 42, thump: 0.8 })
    },
    shotgun: {
      dur: 0.75, level: 0.78, n: 3, max: 3, gap: 0.05,
      make: function () {
        var shot = gun({ len: 0.4, crackHz: 1800, crackFade: 38, crack: 0.8, bodyHz: 2600, bodyFade: 11, body: 1.9, thumpHz: 135, thumpFade: 13, thump: 1.5 })();
        var f = new Filter();
        return function (t) { return shot(t) + click(t, 0.36, f, 1300) * 0.3 + click(t, 0.48, f, 1900) * 0.36; };
      }
    },
    rifle: {
      dur: 0.85, level: 0.72, n: 3, max: 3, gap: 0.05,
      make: function () {
        var shot = gun({ len: 0.3, crackHz: 2100, crackFade: 34, crack: 1.4, bodyHz: 4200, bodyFade: 16, body: 1.4, thumpHz: 170, thumpFade: 16, thump: 1.3 })();
        var tail = new Filter();
        return function (t) {   // the tail is the shot rolling away between the buildings
          tail.run(noise(), slide(1500, 260, t / 0.8), 0.8);
          return shot(t) + tail.lp * (fade(t - 0.09, 6) * 0.32 + fade(t - 0.21, 6) * 0.2) * (1 - t / 0.85);
        };
      }
    },
    launcher: {   // a hollow "thoomp", the bang comes when it lands
      dur: 0.36, level: 0.6, n: 2, max: 2, gap: 0.05,
      make: function () {
        var o = new Osc(), tube = new Filter(), r = rand(0.95, 1.05);
        return function (t) {
          tube.run(noise(), slide(900, 210, t / 0.12) * r, 4);
          return o.sin(slide(240, 58, t / 0.11) * r) * fade(t, 15) + tube.bp * fade(t, 17) * 1.5;
        };
      }
    },
    reload: {
      dur: 0.5, level: 0.34, n: 2, max: 1, gap: 0.1,
      make: function () {
        var f = new Filter();
        return function (t) {
          return click(t, 0, f, 1500) * 0.7 + click(t, 0.2, f, 900) + click(t, 0.23, f, 1700) * 0.6 +
                 click(t, 0.38, f, 2300) * 0.8 + click(t, 0.42, f, 1400) * 0.8;
        };
      }
    },
    empty: {
      dur: 0.06, level: 0.3, n: 1, max: 1, gap: 0.12,
      make: function () { var f = new Filter(); return function (t) { return click(t, 0, f, 2600); }; }
    },
    hit: {
      dur: 0.12, level: 0.3, n: 4, max: 4, gap: 0.035,
      make: function () {
        var f = new Filter(), o = new Osc(), r = rand(0.8, 1.25);
        return function (t) {
          f.run(noise(), slide(1500, 300, t / 0.1) * r, 2);
          return f.bp * fade(t, 38) * 1.4 + o.sin(slide(210, 70, t / 0.08) * r) * fade(t, 42) * 0.8;
        };
      }
    },
    zombie_die: {
      dur: 0.6, level: 0.42, n: 4, max: 4, gap: 0.06,
      make: function () {
        var o = new Osc(), wob = new Osc(), f1 = new Filter(), f2 = new Filter(), wet = new Filter();
        var base = rand(105, 165), rough = rand(24, 36);
        return function (t) {
          var pitch = slide(base, base * 0.4, t / 0.5);
          var throat = o.saw(pitch) * (0.65 + 0.35 * wob.sin(rough)) + noise() * 0.35;
          f1.run(throat, slide(720, 330, t / 0.45), 4);
          f2.run(throat, slide(1250, 800, t / 0.45), 5);
          wet.run(noise(), slide(900, 240, t / 0.2), 1.5);
          return (f1.bp + f2.bp * 0.5) * swell(t, 0.03, 0.55) + wet.bp * fade(t, 16) * 1.2;
        };
      }
    },
    zombie_groan: {
      dur: 1.2, level: 0.3, n: 5, max: 2, gap: 0.35,
      make: function () {
        var o = new Osc(), wob = new Osc(), sway = new Osc(), f1 = new Filter(), f2 = new Filter();
        var base = rand(66, 112), rough = rand(17, 29), bend = rand(0.7, 1.15), dur = rand(0.8, 1.15), vowel = rand(330, 560);
        return function (t) {
          var pitch = slide(base, base * bend, t / dur) * (1 + 0.05 * sway.sin(4.3));
          var throat = o.saw(pitch) * (0.6 + 0.4 * wob.sin(rough)) + noise() * 0.18;
          f1.run(throat, vowel * (1 + 0.35 * Math.sin(Math.PI * clamp(t / dur, 0, 1))), 5);
          f2.run(throat, vowel * 2.3, 6);
          return (f1.bp + f2.bp * 0.4) * swell(t, dur * 0.3, dur);
        };
      }
    },
    spit: {
      dur: 0.32, level: 0.36, n: 3, max: 3, gap: 0.06,
      make: function () {
        var f = new Filter(), o = new Osc(), r = rand(0.85, 1.2);
        return function (t) {
          f.run(noise(), slide(500, 2600, t / 0.16) * r, 2.5);
          return f.bp * swell(t, 0.035, 0.26) * 1.4 + o.sin(slide(170, 520, t / 0.16) * r) * swell(t, 0.02, 0.17) * 0.45;
        };
      }
    },
    explosion: {
      dur: 1.5, level: 0.9, n: 3, max: 3, gap: 0.07, big: true,
      make: function () {
        var f = new Filter(), rumble = new Filter(), o = new Osc(), r = rand(0.9, 1.1);
        return function (t) {
          f.run(noise(), slide(4200, 120, t / 0.7) * r, 0.7);
          rumble.run(noise(), 95, 1.2);
          return drive(f.lp * fade(t, 4.6) * 1.9 + o.sin(slide(110, 27, t / 0.5) * r) * fade(t, 4.2) * 1.4 +
                       rumble.lp * swell(t, 0.15, 1.45) * 1.3, 1.9);
        };
      }
    },
    player_hurt: {
      dur: 0.32, level: 0.6, n: 3, max: 2, gap: 0.12, big: true,
      make: function () {
        var o = new Osc(), thud = new Osc(), f = new Filter(), base = rand(150, 185);
        return function (t) {
          f.run(o.saw(slide(base, base * 0.62, t / 0.22)) + noise() * 0.3, 640, 2.5);
          return f.bp * swell(t, 0.015, 0.26) * 1.3 + thud.sin(slide(130, 45, t / 0.1)) * fade(t, 22);
        };
      }
    },
    dash: {
      dur: 0.28, level: 0.34, n: 2, max: 1, gap: 0.1,
      make: function () {
        var f = new Filter();
        return function (t) { f.run(noise(), t < 0.09 ? slide(500, 2700, t / 0.09) : slide(2700, 420, (t - 0.09) / 0.18), 1.6); return f.bp * swell(t, 0.06, 0.27); };
      }
    },
    pickup: {
      dur: 0.3, level: 0.32, n: 1, max: 2, gap: 0.05, big: true,
      make: function () {
        var a = new Osc(), b = new Osc();
        return function (t) { return a.sin(midi(74)) * fade(t, 18) + (t > 0.07 ? b.sin(midi(81)) * fade(t - 0.07, 13) : 0); };
      }
    },
    wave_start: {   // a low horn a tritone apart: something is coming
      dur: 1.9, level: 0.6, n: 1, max: 1, gap: 0.5, big: true,
      make: function () {
        var o = [new Osc(), new Osc(), new Osc()], f = new Filter(), sub = new Osc();
        return function (t) {
          var bend = 1 - 0.05 * fade(t, 9);
          var x = o[0].saw(midi(38) * bend) + o[1].saw(midi(38.1) * bend) + (t > 0.5 ? o[2].saw(midi(44) * bend) * 0.8 : 0);
          f.run(x, 240 + 900 * swell(t, 0.6, 1.9), 1.1);
          return drive(f.lp * 0.7, 1.5) * swell(t, 0.07, 1.9) + sub.sin(midi(26)) * fade(t, 3) * 0.7;
        };
      }
    },
    wave_clear: {
      dur: 1.7, level: 0.42, n: 1, max: 1, gap: 0.5, big: true,
      make: function () { return chime([62, 69, 74, 78], 0.11, 3.2); }
    },
    upgrade: {
      dur: 0.9, level: 0.42, n: 1, max: 1, gap: 0.1, big: true,
      make: function () { return chime([69, 74, 81], 0.06, 6); }
    },
    game_over: {   // slow falling minor line over a deep hit
      dur: 3.2, level: 0.62, n: 1, max: 1, gap: 1, big: true,
      make: function () {
        var notes = [57, 53, 50, 45], o = notes.map(function () { return [new Osc(), new Osc()]; }), f = new Filter(), sub = new Osc();
        return function (t) {
          var x = 0, i, d;
          for (i = 0; i < notes.length; i++) {
            d = t - i * 0.42;
            if (d > 0) x += (o[i][0].saw(midi(notes[i])) + o[i][1].saw(midi(notes[i] + 0.12))) * fade(d, i === 3 ? 1.5 : 3.4) * Math.min(1, d * 60);
          }
          f.run(x, slide(1500, 300, t / 2.6), 0.9);
          return f.lp * 0.5 + sub.sin(slide(70, 29, t / 0.6)) * fade(t, 2.4) * 0.9;
        };
      }
    }
  };

  function chime(notes, step, speed) {
    var o = notes.map(function () { return [new Osc(), new Osc()]; });
    return function (t) {
      var x = 0;
      for (var i = 0; i < notes.length; i++) {
        var d = t - i * step;
        if (d > 0) x += (o[i][0].sin(midi(notes[i])) + 0.28 * o[i][1].sin(midi(notes[i]) * 2.76) * fade(d, 14)) * fade(d, speed) * Math.min(1, d * 300);
      }
      return x;
    };
  }

  // Drum hits for the music.
  var DRUMS = {
    kick:  { dur: 0.32, level: 0.95, make: function () { var o = new Osc(); return function (t) { return drive(o.sin(slide(150, 44, t / 0.09)) * fade(t, 11), 1.6) + noise() * fade(t, 400) * 0.2; }; } },
    snare: { dur: 0.24, level: 0.6, make: function () { var o = new Osc(), f = new Filter(); return function (t) { f.run(noise(), 1700, 0.8); return f.hp * fade(t, 21) * 0.9 + o.sin(slide(230, 150, t / 0.05)) * fade(t, 28) * 0.7; }; } },
    hat:   { dur: 0.07, level: 0.24, make: function () { var f = new Filter(); return function (t) { f.run(noise(), 7500, 0.9); return f.hp * fade(t, 75); }; } },
    tom:   { dur: 0.45, level: 0.8, make: function () { var o = new Osc(); return function (t) { return drive(o.sin(slide(105, 52, t / 0.16)) * fade(t, 8), 1.4); }; } },
    heart: { dur: 0.3, level: 0.7, make: function () { var o = new Osc(); return function (t) { return o.sin(slide(72, 38, t / 0.12)) * swell(t, 0.012, 0.28); }; } }
  };

  // Turn a recipe into samples: scaled to its level, with a tiny fade at the end against clicks.
  function render(recipe) {
    var n = Math.floor(recipe.dur * SR), out = new Float32Array(n), f = recipe.make(), max = 1e-6, i, v;
    for (i = 0; i < n; i++) { v = f(i / SR); out[i] = v; if (v < 0) v = -v; if (v > max) max = v; }
    var k = recipe.level / max, tail = Math.min(n, Math.floor(SR * 0.012));
    for (i = 0; i < n; i++) out[i] *= k * (i > n - tail ? (n - i) / tail : 1);
    return out;
  }

  // ---------------------------------------------------------------- playback

  var ctx = null, master = null, sfxBus = null, musicBus = null, echo = null;
  var muted = false, wanted = 'off', buffers = {}, live = [], lastStart = {};

  function toBuffer(recipe) {
    var data = render(recipe), b = ctx.createBuffer(1, data.length, SR);
    b.getChannelData(0).set(data);
    return b;
  }
  function getBuffers(name) {
    var r = SFX[name] || DRUMS[name];
    if (!buffers[name]) buffers[name] = [];
    if (!buffers[name].length) buffers[name].push(toBuffer(r));
    return buffers[name];
  }
  // Build everything in small steps after the first click, so the game doesn't stutter.
  function warmUp() {
    var jobs = [];
    Object.keys(DRUMS).forEach(function (k) { jobs.push(k); });
    Object.keys(SFX).forEach(function (k) { for (var i = 0; i < SFX[k].n; i++) jobs.push(k); });
    (function next() {
      var k = jobs.shift();
      if (!k) return;
      var have = buffers[k] || (buffers[k] = []);
      if (have.length < ((SFX[k] && SFX[k].n) || 1)) have.push(toBuffer(SFX[k] || DRUMS[k]));
      setTimeout(next, 4);
    })();
  }

  function init() {
    if (ctx) { if (ctx.state === 'suspended' && !document.hidden) ctx.resume(); return; }
    var AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    try { ctx = new AC(); } catch (e) { ctx = null; return; }

    var squash = ctx.createDynamicsCompressor();   // keeps ten explosions from clipping
    squash.threshold.value = -14; squash.ratio.value = 8; squash.attack.value = 0.002; squash.release.value = 0.16;
    master = ctx.createGain(); master.gain.value = muted ? 0 : 0.8;
    sfxBus = ctx.createGain(); sfxBus.gain.value = 0.9;
    musicBus = ctx.createGain(); musicBus.gain.value = MUSIC_LEVEL;
    // Soft ceiling: quiet sound passes unchanged, very loud peaks are rounded off below 1.0.
    // The curve covers inputs up to 4, so the signal is divided by 4 on the way in.
    var pre = ctx.createGain(), ceiling = ctx.createWaveShaper(), curve = new Float32Array(4097);
    for (var i = 0; i < curve.length; i++) {
      var x = (i / 2048 - 1) * 4, a = Math.abs(x);
      curve[i] = (x < 0 ? -1 : 1) * (a < 0.6 ? a : 0.6 + 0.36 * Math.tanh((a - 0.6) / 0.36));
    }
    pre.gain.value = 0.25; ceiling.curve = curve;
    sfxBus.connect(squash); musicBus.connect(squash);
    squash.connect(pre); pre.connect(ceiling); ceiling.connect(master); master.connect(ctx.destination);

    echo = ctx.createDelay(1); echo.delayTime.value = 0.42;
    var back = ctx.createGain(), dark = ctx.createBiquadFilter();
    back.gain.value = 0.42; dark.type = 'lowpass'; dark.frequency.value = 1500;
    echo.connect(dark); dark.connect(back); back.connect(echo); dark.connect(musicBus);

    if (ctx.state === 'suspended') ctx.resume();
    document.addEventListener('visibilitychange', function () {   // silence in background tabs
      if (document.hidden) ctx.suspend(); else ctx.resume();
    });
    warmUp();
    setInterval(tick, 60);
    if (wanted !== 'off') startMood(wanted);
  }

  function stopVoice(v) {   // quick fade instead of a hard cut
    v.gain.gain.setTargetAtTime(0, ctx.currentTime, 0.012);
    try { v.src.stop(ctx.currentTime + 0.06); } catch (e) { /* already stopped */ }
    live.splice(live.indexOf(v), 1);
  }

  // pan is optional: -1 = left, 0 = middle, 1 = right.
  function play(name, volume, pan) {
    var r = SFX[name];
    if (!ctx || !r || muted || ctx.state !== 'running') return;
    var vol = volume === undefined ? 1 : clamp(+volume || 0, 0, 1), now = ctx.currentTime;
    if (vol < 0.02 || now - (lastStart[name] || -9) < r.gap) return;

    var same = live.filter(function (v) { return v.name === name; });
    if (same.length >= r.max) {
      var quietest = same.reduce(function (a, b) { return b.vol < a.vol ? b : a; });
      if (quietest.vol > vol * 1.2) return;   // a far-away sound never cuts off a close one
      stopVoice(quietest.vol < vol * 0.8 ? quietest : same[0]);
    } else if (live.length >= MAX_VOICES && !r.big) return;

    var list = getBuffers(name), src = ctx.createBufferSource(), gain = ctx.createGain(), out = gain;
    src.buffer = list[Math.floor(Math.random() * list.length)];
    if (r.n > 1) src.playbackRate.value = rand(0.94, 1.06);
    gain.gain.value = vol;
    src.connect(gain);
    if (pan && ctx.createStereoPanner) {
      out = ctx.createStereoPanner(); out.pan.value = clamp(+pan || 0, -1, 1) * 0.8;
      gain.connect(out);
    }
    out.connect(sfxBus);
    var voice = { name: name, vol: vol, src: src, gain: gain };
    src.onended = function () { var i = live.indexOf(voice); if (i >= 0) live.splice(i, 1); out.disconnect(); };
    src.start();
    live.push(voice);
    lastStart[name] = now;
  }

  // ---------------------------------------------------------------- music
  // A mood is a tempo and a loudness plus a function that plays one 16th step. bar counts up forever.

  function tone(m, t, o) {   // one note with a soft filter
    var osc = ctx.createOscillator(), g = ctx.createGain(), f = ctx.createBiquadFilter();
    osc.type = o.type || 'sawtooth'; osc.frequency.value = midi(o.note); osc.detune.value = o.detune || 0;
    f.type = 'lowpass'; f.Q.value = o.q || 1;
    f.frequency.setValueAtTime(o.cut || 900, t);
    if (o.cutTo) f.frequency.exponentialRampToValueAtTime(o.cutTo, t + o.dur);
    var a = o.attack || 0.006;
    g.gain.setValueAtTime(0.0001, t);
    g.gain.linearRampToValueAtTime(o.vol, t + a);
    g.gain.setValueAtTime(o.vol, t + Math.max(a, o.dur * (o.hold || 0.3)));
    g.gain.exponentialRampToValueAtTime(0.0001, t + o.dur);
    osc.connect(f); f.connect(g); g.connect(m.out);
    if (o.echo) { var s = ctx.createGain(); s.gain.value = o.echo; g.connect(s); s.connect(m.send); }
    osc.start(t); osc.stop(t + o.dur + 0.02);
  }
  function drum(m, name, t, vol) {
    var s = ctx.createBufferSource(), g = ctx.createGain();
    s.buffer = getBuffers(name)[0]; g.gain.value = vol;
    s.connect(g); g.connect(m.out); s.start(t);
  }
  function pad(m, notes, t, dur, vol) {
    notes.forEach(function (n) {
      tone(m, t, { note: n, detune: -7, dur: dur, attack: dur * 0.35, hold: 0.6, vol: vol, cut: 520 });
      tone(m, t, { note: n, detune: 7, dur: dur, attack: dur * 0.35, hold: 0.6, vol: vol, cut: 520 });
    });
  }
  function hits(pattern, step) { return pattern.charAt(step) === 'x'; }

  var MOODS = {
    menu: {   // creepy music box over slow chords
      bpm: 62, level: 2,
      step: function (m, s, bar, t, len) {
        var chords = [[38, 45, 53], [34, 46, 53], [31, 43, 58], [33, 45, 52]];
        var tunes = [[74, 0, 77, 0, 76, 0, 74, 0], [70, 0, 74, 0, 77, 0, 0, 0], [79, 0, 77, 0, 74, 0, 70, 0], [73, 0, 76, 0, 69, 0, 0, 0]];
        if (s === 0) pad(m, chords[bar % 4], t, len * 17, 0.055);
        var n = s % 2 === 0 ? tunes[bar % 4][s / 2] : 0;
        if (n && bar % 8 !== 7) tone(m, t, { note: n, type: 'triangle', dur: 1.3, hold: 0.02, vol: 0.13, cut: 3200, echo: 0.5 });
      }
    },
    calm: {   // between waves: heartbeat, drone and a few lonely notes
      bpm: 72, level: 1.3,
      step: function (m, s, bar, t, len) {
        if (s === 0 && bar % 2 === 0) pad(m, bar % 4 ? [36, 43] : [38, 45], t, len * 33, 0.075);
        if (s === 0 || s === 8) drum(m, 'heart', t, 0.75);
        if (s === 2 || s === 10) drum(m, 'heart', t, 0.45);
        if (s % 4 === 2 && Math.random() < 0.3) {
          var scale = [62, 65, 67, 69, 72, 74];
          tone(m, t, { note: scale[Math.floor(Math.random() * scale.length)], type: 'triangle', dur: 1.6, hold: 0.02, vol: 0.1, cut: 2200, echo: 0.6 });
        }
      }
    },
    fight: {   // builds up over 16 bars, then repeats
      bpm: 126, level: 1,
      step: function (m, s, bar, t, len) {
        var root = [38, 38, 34, 36][bar % 4], part = Math.floor(bar / 4) % 4;
        if (hits('x...x...x...x...', s) || (bar % 4 === 3 && s === 14)) drum(m, 'kick', t, 0.8);
        if (part > 0 && hits('....x.......x...', s)) drum(m, 'snare', t, 0.6);
        if (hits('..x...x...x...x.', s) || (part > 1 && s % 2 === 1)) drum(m, 'hat', t, s % 2 ? 0.35 : 0.7);
        if (hits('x.xx..x.x.xx..x.', s)) tone(m, t, { note: root + (s === 6 || s === 14 ? 12 : 0), dur: len * 1.7, vol: 0.3, cut: 900, cutTo: 160, q: 5 });
        if (part >= 2) {
          var arp = [12, 15, 19, 24, 19, 15, 12, 19];
          if (s % 2 === 0) tone(m, t, { note: root + 12 + (bar % 4 < 2 ? arp[s / 2] : [12, 16, 19, 24, 19, 16, 12, 19][s / 2]), type: 'square', dur: len * 1.5, vol: 0.05, cut: 1700, echo: 0.3 });
        }
        if (part === 3 && s === 0 && bar % 2 === 0) pad(m, [root + 12, root + 19], t, len * 30, 0.05);
      }
    },
    boss: {   // faster, heavier, with an alarm-like half-step
      bpm: 146, level: 0.85,
      step: function (m, s, bar, t, len) {
        var root = [38, 38, 39, 37][bar % 4], part = Math.floor(bar / 4) % 2;
        if (hits('x..x..x.x..x..x.', s)) drum(m, 'kick', t, 0.85);
        if (hits('....x.......x...', s)) drum(m, 'snare', t, 0.7);
        if (hits('..x..x....x..x.x', s)) drum(m, 'tom', t, 0.4);
        if (s % 2 === 0) drum(m, 'hat', t, 0.6);
        tone(m, t, { note: root - (s % 4 === 0 ? 12 : 0), dur: len * 0.95, vol: s % 4 === 0 ? 0.34 : 0.22, cut: 1300, cutTo: 220, q: 6 });
        if (s % 8 === 0) {
          tone(m, t, { note: root + 24, type: 'square', dur: len * 5, vol: 0.055, cut: 1500, echo: 0.35 });
          tone(m, t, { note: root + 30, type: 'square', dur: len * 5, vol: 0.05, cut: 1500, echo: 0.35 });
        }
        if (part && s % 4 === 2) tone(m, t, { note: root + 36 + (s % 8 === 2 ? 0 : 1), dur: len * 1.8, vol: 0.05, cut: 2600, echo: 0.3 });
      }
    }
  };

  var current = null;   // { mood, out, send, step, bar, next }

  function startMood(name) {
    if (current) {
      var old = current;
      old.out.gain.setTargetAtTime(0, ctx.currentTime, 0.3);
      old.send.gain.setTargetAtTime(0, ctx.currentTime, 0.3);
      setTimeout(function () { old.out.disconnect(); old.send.disconnect(); }, 4000);
      current = null;
    }
    if (!MOODS[name]) return;
    var out = ctx.createGain(), send = ctx.createGain(), now = ctx.currentTime;
    out.gain.setValueAtTime(0, now);
    out.gain.linearRampToValueAtTime(MOODS[name].level, now + (name === 'boss' || name === 'fight' ? 0.4 : 1.5));
    out.connect(musicBus); send.connect(echo);
    current = { mood: MOODS[name], out: out, send: send, step: 0, bar: 0, next: now + 0.12 };
  }

  function tick() {
    if (!current || ctx.state !== 'running') return;
    var len = 60 / current.mood.bpm / 4;
    if (current.next < ctx.currentTime - 0.2) current.next = ctx.currentTime + 0.05;   // after a long freeze
    while (current.next < ctx.currentTime + 0.22) {
      current.mood.step(current, current.step, current.bar, current.next, len);
      current.next += len;
      if (++current.step === 16) { current.step = 0; current.bar++; }
    }
  }

  window.AUDIO = {
    init: init,               // call on the first click or key press, calling it again is fine
    play: play,               // play(name, volume 0..1, optional pan -1..1)
    music: function (mood) {  // safe to call every frame
      if (mood === wanted) return;
      wanted = mood;
      if (ctx) startMood(mood);
    },
    setMuted: function (m) {
      muted = !!m;
      if (master) master.gain.setTargetAtTime(muted ? 0 : 0.8, ctx.currentTime, 0.03);
    }
  };
})();
