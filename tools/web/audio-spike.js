// S0 browser spike driver: runs the audio spike game (tools/spikes/audiopage, built by tools/spikes/build_audiopage.sh)
// in headless Chromium and taps the Web Audio graph. FEASIBILITY EVIDENCE ONLY (headless Chromium, SwiftShader,
// no real audio device): never real-hardware browser acceptance.
//
//   NODE_PATH=<dir with playwright-core> node tools/web/audio-spike.js [options]
//     --build=DIR        directory served (default build/spikes/web = compat build; build/spikes/web-threads = threaded)
//     --out=DIR          output directory (default build/spikes/run)
//     --mode=audio       (default) full audio timeline; summary table per timeline phase
//     --mode=persist     persistence round trips (reload, restart with/without beforeunload, storage denied)
//     --gesture=key|mouse|untrusted|none     what the harness does at GESTURE_MARK (default key)
//     --autoplay         launch Chromium with --autoplay-policy=no-user-gesture-required
//     --policy=NAME      launch Chromium with --autoplay-policy=NAME (document-user-activation-required enforces the real
//                        browser behaviour: headless Chromium WITHOUT this flag starts the AudioContext 'running')
//     --args="--danger=stopall"   extra LÖVE command-line arguments (the served index.html is rewritten on the fly)
//     --suspend-at=PHASE  at that timeline phase call AudioContext.suspend() from the page for 3 s, then resume() (recovery test)
//     --seconds=N        wall limit after the page loaded (default 125)
//     --port=N           (default 8123)
// The tap: AudioContext constructors are wrapped (state log, resume() calls with navigator.userActivation), and
// everything connected to a destination node is also routed to a ScriptProcessor that records per-block peak / RMS /
// largest sample step / longest run of zeros per channel, with Date.now() stamps (callback gaps = scheduling glitches).
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
let chromium;
try { ({ chromium } = require('playwright-core')); } catch (e) {
  console.error('playwright-core not found: set NODE_PATH to a directory containing it'); process.exit(2);
}

const opt = {};
process.argv.slice(2).forEach((a) => { const m = a.match(/^--([\w-]+)(?:=(.*))?$/); if (m) opt[m[1]] = m[2] === undefined ? true : m[2]; });
const buildDir = path.resolve(opt.build || 'build/spikes/web');
const outDir = path.resolve(opt.out || 'build/spikes/run');
const mode = opt.mode || 'audio';
const gesture = opt.gesture || 'key';
const limit = Number(opt.seconds || 125);
const port = Number(opt.port || 8123);
const arch = process.arch === 'arm64' ? 'arm64' : 'x64';
const chrome = process.env.CHROMIUM || (fs.existsSync('/opt/sbx-dev/browsers') ? fs.readdirSync('/opt/sbx-dev/browsers')
  .filter((d) => d.startsWith('chromium-')).map((d) => `/opt/sbx-dev/browsers/${d}/chrome-linux-${arch}/chrome`)
  .find((p) => fs.existsSync(p)) : null) || '/usr/bin/chromium';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ------------------------------------------------------------------ in-page tap (installed before any page script)
function tapInit(denyStorage) {
  const S = window.__spike = { ctxs: [], blocks: [], clicks: [], resumes: [], idb: [], poll: [], t0: Date.now() };
  // Page-side polling (the harness must NOT call page.evaluate before the gesture: Playwright evaluates with
  // userGesture:true, which would grant user activation and unlock the AudioContext by itself).
  setInterval(() => {
    const ua = navigator.userActivation;
    S.poll.push([Date.now(), S.ctxs.length ? window.__ctxStates() : [], ua ? (ua.isActive ? 1 : 0) + (ua.hasBeenActive ? 2 : 0) : -1]);
  }, 250);
  window.__ctxStates = () => (window.__ctxList || []).map((c) => c.state);
  if (denyStorage) {
    const fail = () => { S.idb.push({ t: Date.now(), what: 'denied open()' }); throw new DOMException('denied by spike', 'SecurityError'); };
    try { Object.defineProperty(window, 'indexedDB', { get() { return { open: fail, deleteDatabase: fail }; }, configurable: true }); } catch (e) { S.idb.push({ err: String(e) }); }
  }
  const proto = AudioNode.prototype;
  const origConnect = proto.connect;
  const origDisconnect = proto.disconnect;
  function tapFor(ctx) {
    if (ctx.__tap) return ctx.__tap;
    const gain = ctx.createGain();
    const sp = ctx.createScriptProcessor(2048, 2, 2);
    gain.__isTap = sp.__isTap = true;
    const st = { lastL: 0, zeroL: 0 };
    sp.onaudioprocess = (ev) => {
      const L = ev.inputBuffer.getChannelData(0);
      const R = ev.inputBuffer.numberOfChannels > 1 ? ev.inputBuffer.getChannelData(1) : L;
      let pL = 0, pR = 0, sL = 0, sR = 0, step = 0, zr = st.zeroL, maxZr = 0, last = st.lastL, nBig = 0;
      for (let i = 0; i < L.length; i++) {
        const l = L[i], r = R[i];
        const al = l < 0 ? -l : l, ar = r < 0 ? -r : r;
        if (al > pL) pL = al; if (ar > pR) pR = ar;
        sL += l * l; sR += r * r;
        const d = l - last; const ad = d < 0 ? -d : d; if (ad > step) step = ad; last = l;
        if (ad > 0.06) { nBig++; if (S.clicks.length < 2000 && ad > 0.06 && pL < 0.4) S.clicks.push([Date.now(), ctx.__id, +(ev.playbackTime + i / ctx.sampleRate).toFixed(5), +ad.toFixed(3)]); }
        if (al < 1e-4) { zr++; if (zr > maxZr) maxZr = zr; } else zr = 0;
      }
      st.lastL = last; st.zeroL = zr;
      S.blocks.push([Date.now(), ctx.__id, +ctx.currentTime.toFixed(4), pL, pR, sL / L.length, sR / L.length, step, maxZr, L.length, nBig]);
    };
    gain.connect(sp);
    origConnect.call(sp, ctx.destination); // output is zeros (we never write outputBuffer): the tap stays inaudible
    ctx.__tap = gain;
    return gain;
  }
  proto.connect = function (dest, ...rest) {
    const res = origConnect.call(this, dest, ...rest);
    try {
      if (!this.__isTap && dest instanceof AudioDestinationNode) origConnect.call(this, tapFor(dest.context));
    } catch (e) { S.tapError = String(e); }
    return res;
  };
  proto.disconnect = function (dest, ...rest) {
    const res = origDisconnect.call(this, dest, ...rest);
    try {
      if (!this.__isTap && dest instanceof AudioDestinationNode && dest.context.__tap) origDisconnect.call(this, dest.context.__tap);
    } catch (e) { /* not connected to the tap */ }
    return res;
  };
  function wrap(name) {
    const Orig = window[name];
    if (!Orig) return;
    const W = function (...args) {
      const c = new Orig(...args);
      (window.__ctxList = window.__ctxList || []).push(c);
      c.__id = S.ctxs.length;
      const rec = { id: c.__id, kind: name, created: Date.now(), sampleRate: c.sampleRate, baseLatency: c.baseLatency,
        states: [[Date.now(), c.state]], args: JSON.stringify(args) };
      S.ctxs.push(rec);
      c.addEventListener('statechange', () => rec.states.push([Date.now(), c.state]));
      const res = c.resume;
      c.resume = function () {
        const ua = navigator.userActivation;
        const entry = { t: Date.now(), ctx: c.__id, stateBefore: c.state, isActive: ua && ua.isActive, hasBeenActive: ua && ua.hasBeenActive };
        S.resumes.push(entry);
        const p = res.call(this);
        p.then(() => { entry.resolved = Date.now(); entry.stateAfter = c.state; }, (e) => { entry.rejected = String(e); });
        return p;
      };
      tapFor(c);
      return c;
    };
    W.prototype = Orig.prototype;
    Object.setPrototypeOf(W, Orig);
    window[name] = W;
  }
  wrap('AudioContext');
  if (window.webkitAudioContext && window.webkitAudioContext !== window.AudioContext) wrap('webkitAudioContext');
}

// ------------------------------------------------------------------ helpers
function startServer() {
  const server = spawn('node', [path.join(__dirname, 'serve.js'), buildDir, String(port)], { stdio: 'ignore' });
  return server;
}

function launchArgs() {
  const a = ['--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'];
  if (opt.autoplay) a.push('--autoplay-policy=no-user-gesture-required');
  else if (opt.policy) a.push('--autoplay-policy=' + opt.policy);
  return a;
}

function attachConsole(page, log, tag) {
  page.on('console', (m) => log.push({ t: Date.now(), type: m.type(), text: m.text() }));
  page.on('pageerror', (e) => log.push({ t: Date.now(), type: 'pageerror', text: String(e.message || e) }));
}

async function doGesture(page, kind) {
  if (kind === 'key') { await page.keyboard.press('KeyA'); }
  else if (kind === 'mouse') { await page.mouse.click(200, 200); }
  else if (kind === 'untrusted') {
    // synthetic events dispatched with Runtime.evaluate userGesture:false (page.evaluate would grant activation):
    // stands in for "input that is not a user gesture", e.g. a gamepad button read by polling
    const cdp = await page.context().newCDPSession(page);
    await cdp.send('Runtime.evaluate', { userGesture: false, expression: `(() => {
      const ev = () => new KeyboardEvent('keydown', { key: 'a', code: 'KeyA', keyCode: 65, bubbles: true });
      document.dispatchEvent(ev()); window.dispatchEvent(ev());
      const c = document.getElementById('canvas'); if (c) { c.dispatchEvent(ev()); c.dispatchEvent(new MouseEvent('mousedown', { bubbles: true })); }
      document.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
    })()` });
  }
}

function pct(a, p) { const s = a.slice().sort((x, y) => x - y); return s.length ? s[Math.min(s.length - 1, Math.floor(p * s.length))] : NaN; }
const db = (x) => (x > 0 ? (20 * Math.log10(x)).toFixed(1) : '-inf');

// ------------------------------------------------------------------ audio mode
async function runAudio() {
  fs.mkdirSync(outDir, { recursive: true });
  const server = startServer(); await sleep(800);
  const browser = await chromium.launch({ executablePath: chrome, headless: true, args: launchArgs() });
  const ctxB = await browser.newContext({ viewport: { width: 640, height: 400 } });
  await ctxB.addInitScript(tapInit, false);
  if (opt.args) {
    const extra = String(opt.args).split(/\s+/).filter(Boolean);
    await ctxB.route(/\/(index\.html)?$/, async (route) => {
      const resp = await route.fetch();
      let body = await resp.text();
      body = body.replace('arguments: ["./game.love"]', 'arguments: ["./game.love"' + extra.map((a) => ', ' + JSON.stringify(a)).join('') + ']');
      await route.fulfill({ response: resp, body });
    });
  }
  const page = await ctxB.newPage();
  const log = [];
  attachConsole(page, log);
  const cdpEval = async (expression) => {
    const cdp = await ctxB.newCDPSession(page);
    const r = await cdp.send('Runtime.evaluate', { expression, userGesture: false, awaitPromise: true, returnByValue: true });
    await cdp.detach();
    return r.result && r.result.value;
  };
  const phases = []; // {name, t}
  let gestured = false, done = false, gestureAt = null;
  page.on('console', async (m) => {
    const x = m.text();
    const pm = x.match(/\[spike\] T=[\d.]+ PHASE (\w+) start/);
    if (pm) phases.push({ name: pm[1], t: Date.now() });
    if (pm && opt['suspend-at'] === pm[1]) {
      (async () => {
        await sleep(1500);
        log.push({ t: Date.now(), type: 'harness', text: 'ctx.suspend(): ' + await cdpEval('window.__ctxList.map(c => { c.suspend(); return c.state; }).join()') });
        await sleep(3000);
        log.push({ t: Date.now(), type: 'harness', text: 'ctx.resume() requested; states ' + await cdpEval('Promise.all(window.__ctxList.map(c => c.resume())).then(() => window.__ctxList.map(c => c.state).join())') });
      })().catch((e) => log.push({ t: Date.now(), type: 'harness', text: 'suspend test failed ' + e }));
    }
    if (x.includes('GESTURE_MARK') && !gestured) {
      gestured = true;
      await sleep(400);
      gestureAt = Date.now();
      try { await doGesture(page, gesture); } catch (e) { log.push({ t: Date.now(), type: 'harness', text: 'gesture failed ' + e }); }
    }
    if (x.includes('[spike]') && x.includes(' DONE')) done = true;
  });
  const t0 = Date.now();
  await page.goto('http://localhost:' + port + '/', { waitUntil: 'load' });
  while ((Date.now() - t0) / 1000 < limit && !done) await sleep(500);
  await sleep(1500);
  const data = await page.evaluate(() => window.__spike);
  await page.screenshot({ path: path.join(outDir, 'end.png') }).catch(() => {});
  await browser.close(); server.kill();
  fs.writeFileSync(path.join(outDir, 'console.log'), log.map((l) => `${l.t} ${l.type} ${l.text}`).join('\n') + '\n');
  fs.writeFileSync(path.join(outDir, 'tap.json'), JSON.stringify({ ctxs: data.ctxs, resumes: data.resumes, tapError: data.tapError, nblocks: data.blocks.length }, null, 1));
  summarise(data, log, phases, data.poll, gestureAt);
}

function summarise(data, log, phases, states, gestureAt) {
  const out = [];
  const P = (s) => { out.push(s); console.log(s); };
  P(`# audio-spike ${path.basename(buildDir)} gesture=${gesture} autoplayFlag=${!!opt.autoplay} chrome=${chrome}`);
  P(`contexts: ${data.ctxs.map((c) => `#${c.id} ${c.kind} sr=${c.sampleRate} baseLatency=${c.baseLatency}`).join('; ') || 'NONE'}`);
  data.ctxs.forEach((c) => P(`  ctx#${c.id} created +${c.created - data.t0}ms states: ${c.states.map((s) => `${s[1]}@+${s[0] - data.t0}ms`).join(' -> ')}`));
  P(`resume() calls: ${data.resumes.length}` + data.resumes.slice(0, 6).map((r) => `\n  +${r.t - data.t0}ms ctx${r.ctx} before=${r.stateBefore} userActivation.isActive=${r.isActive} hasBeenActive=${r.hasBeenActive} -> ${r.stateAfter || (r.rejected ? 'rejected ' + r.rejected : 'pending')}${r.resolved ? ' resolved +' + (r.resolved - r.t) + 'ms' : ''}`).join(''));
  if (gestureAt) P(`harness gesture (${gesture}) at +${gestureAt - data.t0}ms`);
  // userActivation bits: 1 = isActive, 2 = hasBeenActive (sticky)
  const firstAct = states.find((s2) => (s2[2] & 2) !== 0);
  P(`navigator.userActivation.hasBeenActive first true at ${firstAct ? '+' + (firstAct[0] - data.t0) + 'ms' : 'never'}; ctx states in the page poll (250 ms): ${[...new Set(states.map((s2) => s2[1].join('/')))].join('  ')}`);
  const lines = log.filter((l) => l.text.startsWith('[spike]'));
  const apiErr = lines.filter((l) => /API_ERROR|UPDATE_ERROR|LOAD_FAIL/.test(l.text));
  P(`API/UPDATE/LOAD errors: ${apiErr.length}` + apiErr.slice(0, 10).map((l) => '\n  ' + l.text).join(''));
  const errs = log.filter((l) => l.type === 'error' || l.type === 'pageerror');
  P(`console errors: ${errs.length}` + errs.slice(0, 6).map((l) => '\n  ' + l.text.slice(0, 200)).join(''));
  // per-phase aggregates
  const blocks = data.blocks;
  P('\nphase table (window = phase start+0.35 s .. end-0.1 s; blocks from the tap; step = max |x[n]-x[n-1]| on L; zr = longest zero run in samples):');
  P('phase           dur  blocks(exp) maxGap  peakL  peakR  rmsL(dB) rmsR(dB)  step   zr  big(blk/smp) | hb fps(min/avg) maxdt');
  const hb = lines.map((l) => { const m = l.text.match(/phase=(\w+) fps=(\d+) avgdt=([\d.]+)ms maxdt=([\d.]+)ms n>25ms=(\d+) n>50ms=(\d+) audio_update_ms avg=([\d.]+) max=([\d.]+) pool=(\d+) playing=(\d+) active=(\d+)/); return m && { t: l.t, ph: m[1], fps: +m[2], avgdt: +m[3], maxdt: +m[4], o25: +m[5], o50: +m[6], aavg: +m[7], amax: +m[8], pool: +m[9], playing: +m[10], active: +m[11] }; }).filter(Boolean);
  const rows = [];
  phases.forEach((p, i) => {
    const end = i + 1 < phases.length ? phases[i + 1].t : p.t + 5000;
    const w = blocks.filter((b) => b[0] >= p.t + 350 && b[0] <= end - 100);
    const dur = (end - p.t) / 1000;
    const sr = (data.ctxs.find((c) => w.length && c.id === w[0][1]) || data.ctxs[0] || { sampleRate: 44100 }).sampleRate;
    const exp = Math.max(0, Math.round(((end - p.t - 450) / 1000) * sr / 2048));
    let gap = 0; for (let k = 1; k < w.length; k++) gap = Math.max(gap, w[k][0] - w[k - 1][0]);
    const pL = Math.max(0, ...w.map((b) => b[3])), pR = Math.max(0, ...w.map((b) => b[4]));
    const rL = w.length ? Math.sqrt(w.reduce((s, b) => s + b[5], 0) / w.length) : 0;
    const rR = w.length ? Math.sqrt(w.reduce((s, b) => s + b[6], 0) / w.length) : 0;
    const step = Math.max(0, ...w.map((b) => b[7])), zr = Math.max(0, ...w.map((b) => b[8]));
    const ck = data.clicks.filter((c) => c[0] >= p.t + 350 && c[0] <= end - 100);
    const clusters = []; ck.forEach((c) => { const l = clusters[clusters.length - 1]; if (l && c[2] - l.t < 0.01) { l.max = Math.max(l.max, c[3]); } else clusters.push({ t: c[2], max: c[3] }); });
    const ivals = clusters.slice(1).map((c, k) => c.t - clusters[k].t);
    const h = hb.filter((x) => x.ph === p.name);
    const bigBlocks = w.filter((b) => b[10] > 0).length, bigSamples = w.reduce((a, b) => a + b[10], 0);
    const fps = h.map((x) => x.fps);
    const row = { name: p.name, dur, bigBlocks, bigSamples, clicks: clusters.length, clickIvalMed: ivals.length ? pct(ivals, 0.5) : null,  blocks: w.length, exp, gap, pL, pR, rL, rR, step, zr,
      fpsMin: fps.length ? Math.min(...fps) : null, fpsAvg: fps.length ? fps.reduce((a, b) => a + b, 0) / fps.length : null,
      maxdt: h.length ? Math.max(...h.map((x) => x.maxdt)) : null, amax: h.length ? Math.max(...h.map((x) => x.amax)) : null,
      aavg: h.length ? h.reduce((a, b) => a + b.aavg, 0) / h.length : null };
    rows.push(row);
    P(`${p.name.padEnd(15)} ${dur.toFixed(1).padStart(4)} ${String(w.length).padStart(4)}(${String(exp).padStart(3)}) ${String(gap).padStart(5)}ms ${pL.toFixed(3).padStart(6)} ${pR.toFixed(3).padStart(6)} ${db(rL).padStart(7)} ${db(rR).padStart(7)} ${step.toFixed(3).padStart(6)} ${String(zr).padStart(5)} ${String(bigBlocks).padStart(4)}/${String(bigSamples).padStart(6)} | ${row.fpsMin === null ? '-' : row.fpsMin + '/' + row.fpsAvg.toFixed(0)} ${row.maxdt === null ? '' : row.maxdt.toFixed(0) + 'ms'}`);
  });
  // xfade rounds: rms of 100 ms windows during crossfades
  const xf = [];
  const xs = log.filter((l) => /PHASE_MARK xfade_(start|end)/.test(l.text));
  for (let i = 0; i + 1 < xs.length; i += 2) {
    const a = xs[i].t + 100, b = xs[i + 1].t - 100;
    const w = blocks.filter((x) => x[0] >= a && x[0] <= b);
    if (w.length) xf.push({ n: w.length, min: Math.sqrt(Math.min(...w.map((x) => x[5]))), max: Math.sqrt(Math.max(...w.map((x) => x[5]))) });
  }
  P('\nsame-phase crossfade (sine, rmsL per 2048-block during the 1 s fade; ideal constant 0.212 = -13.5 dB):');
  xf.forEach((x, i) => P(`  round ${i + 1}: blocks=${x.n} min=${db(x.min)} dB max=${db(x.max)} dB  dip=${(20 * Math.log10(x.min / x.max)).toFixed(1)} dB`));
  log.filter((l) => l.type === 'harness').forEach((l) => P(`harness +${l.t - data.t0}ms ${l.text}`));
  // spike log excerpts
  P('\nspike log (non-heartbeat):');
  lines.filter((l) => !/ hb phase=/.test(l.text) && !/ PHASE /.test(l.text)).forEach((l) => P('  ' + l.text.replace(/^\[spike\] /, '')));
  const fpsAll = hb.map((x) => x.fps);
  P(`\nheartbeats=${hb.length} fps min/avg/max = ${Math.min(...fpsAll)}/${(fpsAll.reduce((a, b) => a + b, 0) / Math.max(1, fpsAll.length)).toFixed(1)}/${Math.max(...fpsAll)}, worst maxdt ${Math.max(...hb.map((x) => x.maxdt)).toFixed(0)} ms, frames>25ms total ${hb.reduce((a, x) => a + x.o25, 0)}, frames>50ms total ${hb.reduce((a, x) => a + x.o50, 0)}`);
  // 0.5 s timeline (all blocks)
  const tl = ['t(s)  phase           blocks peakL  rmsL(dB) step   zr'];
  const base = phases.length ? phases[0].t : data.t0;
  for (let k = 0; k * 500 < (blocks.length ? blocks[blocks.length - 1][0] - base : 0); k++) {
    const a = base + k * 500, b = a + 500;
    const w = blocks.filter((x) => x[0] >= a && x[0] < b);
    const ph = phases.filter((p) => p.t <= a).pop();
    tl.push(`${(k * 0.5).toFixed(1).padStart(5)} ${(ph ? ph.name : '-').padEnd(15)} ${String(w.length).padStart(3)} ${Math.max(0, ...w.map((x) => x[3])).toFixed(3)} ${db(w.length ? Math.sqrt(w.reduce((s2, x) => s2 + x[5], 0) / w.length) : 0).padStart(7)} ${Math.max(0, ...w.map((x) => x[7])).toFixed(3)} ${Math.max(0, ...w.map((x) => x[8]))}`);
  }
  fs.writeFileSync(path.join(outDir, 'timeline.txt'), tl.join('\n') + '\n');
  fs.writeFileSync(path.join(outDir, 'summary.txt'), out.join('\n') + '\n');
  fs.writeFileSync(path.join(outDir, 'phases.json'), JSON.stringify(rows, null, 1));
}

// ------------------------------------------------------------------ persist mode
async function persistRun(label, { userDataDir, denyStorage, reload, closeMode, secondRun, wait = 9000 }) {
  const server = startServer(); await sleep(700);
  const out = { label };
  const launchOpts = { executablePath: chrome, headless: true, args: launchArgs(), viewport: { width: 640, height: 400 } };
  async function open() {
    const ctx = await chromium.launchPersistentContext(userDataDir, launchOpts);
    await ctx.addInitScript(tapInit, !!denyStorage);
    const page = ctx.pages()[0] || await ctx.newPage();
    const log = []; attachConsole(page, log);
    return { ctx, page, log };
  }
  let r = await open();
  const t0 = Date.now();
  await r.page.goto('http://localhost:' + port + '/', { waitUntil: 'load' });
  await sleep(wait);
  out.run1 = r.log.filter((l) => /PERSIST|LOAD|hb phase/.test(l.text)).map((l) => l.text).filter((t) => !/hb phase/.test(t) || true).slice(0, 14);
  out.run1_firstHeartbeatMs = (r.log.find((l) => / hb phase/.test(l.text)) || {}).t - t0 || null;
  out.run1_errors = r.log.filter((l) => l.type === 'error' || l.type === 'pageerror').map((l) => l.text.slice(0, 160)).slice(0, 5);
  // FS handle / flush timing (page side), if the Module exports FS
  out.fsExport = await r.page.evaluate(() => typeof Module !== 'undefined' ? { FS: typeof Module.FS, syncfs: Module.FS && typeof Module.FS.syncfs, keys: Object.keys(Module).filter((k) => /^FS/.test(k)).slice(0, 12) } : 'no Module').catch((e) => String(e));
  out.idbDatabases = await r.page.evaluate(async () => (indexedDB.databases ? (await indexedDB.databases()).map((d) => d.name) : 'n/a')).catch((e) => String(e));
  if (opt.syncprobe) {
    out.syncfsMs = await r.page.evaluate(() => new Promise((res) => { const t = performance.now(); Module.FS.syncfs(false, (e) => res({ ms: performance.now() - t, err: e ? String(e) : null })); })).catch((e) => String(e));
  }
  if (reload) {
    await r.page.reload({ waitUntil: 'load' });
    await sleep(wait);
    out.afterReload = r.log.filter((l) => /PERSIST/.test(l.text)).map((l) => l.text).slice(-6);
  }
  if (closeMode === 'beforeunload') { await r.page.close({ runBeforeUnload: true }); await sleep(800); await r.ctx.close(); }
  else if (closeMode === 'hard') { const pid = r.ctx.browser() ? null : null; await r.ctx.close(); }
  else if (closeMode === 'kill') { await r.ctx.close(); }
  if (secondRun) {
    r = await open();
    await r.page.goto('http://localhost:' + port + '/', { waitUntil: 'load' });
    await sleep(wait);
    out.run2 = r.log.filter((l) => /PERSIST/.test(l.text)).map((l) => l.text).slice(0, 8);
    out.run2_heartbeats = r.log.filter((l) => / hb phase/.test(l.text)).length;
    await r.ctx.close();
  } else { await r.ctx.close().catch(() => {}); }
  server.kill();
  return out;
}

async function runPersist() {
  fs.mkdirSync(outDir, { recursive: true });
  const results = [];
  const tmp = (n) => { const d = path.join(outDir, 'profile-' + n); fs.rmSync(d, { recursive: true, force: true }); return d; };
  let port0 = port;
  // 1. reload in the same profile/context
  results.push(await persistRun('reload same context', { userDataDir: tmp('a'), reload: true, closeMode: 'beforeunload', syncprobe: true }));
  // 2. graceful close (beforeunload runs) then restart with the same profile
  results.push(await persistRun('restart after close with beforeunload', { userDataDir: tmp('b'), closeMode: 'beforeunload', secondRun: true }));
  // 3. context closed without beforeunload (kiosk shutdown / crash): expect data loss
  results.push(await persistRun('restart after close WITHOUT beforeunload', { userDataDir: tmp('c'), closeMode: 'hard', secondRun: true }));
  // 4. storage denied (indexedDB.open throws)
  results.push(await persistRun('storage denied (indexedDB.open throws)', { userDataDir: tmp('d'), denyStorage: true, closeMode: 'none', wait: 12000 }));
  fs.writeFileSync(path.join(outDir, 'persist.json'), JSON.stringify(results, null, 1));
  console.log(JSON.stringify(results, null, 1));
}

(async () => {
  if (mode === 'persist') await runPersist(); else await runAudio();
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(2); });
