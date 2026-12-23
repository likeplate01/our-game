// node shot.mjs scene.json out.png x y z tx ty tz [fov]
import { createRequire } from 'module'; const require = createRequire('/tmp/pw/'); const { chromium } = require('playwright');
import fs from 'fs'; import http from 'http';
const [,, scene, ...shots] = process.argv;
const srv = http.createServer((q, r) => { const f = q.url === '/' ? null : '/tmp/view' + q.url; if (!f) { r.setHeader('content-type', 'text/html'); return r.end('<body style="margin:0"></body>'); }
  r.setHeader('content-type', 'text/javascript'); r.end(q.url === '/scene.json' ? fs.readFileSync(scene) : fs.readFileSync(f)); }).listen(0);
const port = srv.address().port;
const b = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-webgl', '--ignore-gpu-blocklist'] });
const p = await b.newPage({ viewport: { width: 1280, height: 720 } });
p.on('console', m => console.log(m.text())); p.on('pageerror', e => console.log('ERR', e.message));
await p.goto(`http://localhost:${port}/`);
await p.addScriptTag({ type: 'module', content: `
import * as T from '/three.module.js';
const parts = await (await fetch('/scene.json')).json();
const r = new T.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true }); r.setSize(1280, 720); r.shadowMap.enabled = true; r.toneMapping = T.ACESFilmicToneMapping; r.toneMappingExposure = 1.15;
document.body.appendChild(r.domElement);
const s = new T.Scene(); s.background = new T.Color('#e9a27d'); s.fog = new T.Fog('#d99a80', 200, 900);
s.add(new T.HemisphereLight('#cdb8e0', '#8a6470', 1.7)); const sun = new T.DirectionalLight('#ffd2a0', 2.6); sun.position.set(-160, 120, 90); sun.castShadow = true; sun.shadow.mapSize.set(4096, 4096);
Object.assign(sun.shadow.camera, { left: -160, right: 160, top: 160, bottom: -160, far: 500 }); s.add(sun); const l = new T.PointLight('#ff7a2e', 6000, 160); l.position.set(0, 14, 0); s.add(l);
const box = new T.BoxGeometry(1, 1, 1), ball = new T.SphereGeometry(.5, 24, 16), cyl = new T.CylinderGeometry(.5, .5, 1, 28); cyl.rotateZ(Math.PI / 2);
const wedge = new T.BufferGeometry(); { const a=[-.5,-.5,-.5],b=[.5,-.5,-.5],c=[.5,-.5,.5],d=[-.5,-.5,.5],e=[-.5,.5,.5],f=[.5,.5,.5]; const t=[a,b,c,a,c,d, d,c,f,d,f,e, a,e,f,a,f,b, a,d,e, b,f,c]; wedge.setAttribute('position', new T.Float32BufferAttribute(t.flat(), 3)); wedge.computeVertexNormals(); }
const G = { block: box, ball, cylinder: cyl, wedge };
for (const q of parts) {
  const neon = q.m === 'Neon'; const col = new T.Color('#' + q.k);
  const m = neon ? new T.MeshBasicMaterial({ color: col }) : new T.MeshStandardMaterial({ color: col, roughness: q.m === 'Metal' ? .4 : .8, side: q.h === 'wedge' ? 2 : 0 });
  if (q.t > 0) { m.transparent = true; m.opacity = 1 - q.t; }
  const o = new T.Mesh(G[q.h] || box, m); const c = q.c; const M = new T.Matrix4().set(c[3], c[4], c[5], c[0], c[6], c[7], c[8], c[1], c[9], c[10], c[11], c[2], 0, 0, 0, 1);
  M.scale(new T.Vector3(...q.s)); o.matrixAutoUpdate = false; o.matrix.copy(M); o.castShadow = !neon && q.n !== 'Sea'; o.receiveShadow = !neon; s.add(o);
}
window.shot = (a) => { const cam = new T.PerspectiveCamera(a[6] || 60, 1280 / 720, .5, 3000); cam.position.set(a[0], a[1], a[2]); cam.lookAt(a[3], a[4], a[5]); r.render(s, cam); };
window.ready = true;` });
await p.waitForFunction('window.ready', null, { timeout: 60000 });
for (const x of shots) { const [out, ...a] = x.split(','); await p.evaluate(v => window.shot(v), a.map(Number)); await p.screenshot({ path: out }); }
await b.close(); srv.close();
