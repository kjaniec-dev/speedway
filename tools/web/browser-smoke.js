// Browser smoke test of the love.js build in headless Chromium (software GL).
//   make web && node tools/web/browser-smoke.js [seconds=40] [outdir=build/web-smoke]
// Needs playwright-core (npm i playwright-core somewhere on NODE_PATH) and a Chromium binary:
// set CHROMIUM=/path/to/chrome (default: the sandbox's /opt/sbx-dev/browsers build).
// Serves build/web, drives player 1 (Z = A, X = B, arrows) through the start, collects the game's
// "[web]" heartbeat lines (fps / tick / particles), page errors and a screenshot every few seconds.
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright-core');

const seconds = Number(process.argv[2] || 40);
const outdir = path.resolve(process.argv[3] || 'build/web-smoke');
const chrome = process.env.CHROMIUM || fs.readdirSync('/opt/sbx-dev/browsers')
  .filter((d) => d.startsWith('chromium-')).map((d) => `/opt/sbx-dev/browsers/${d}/chrome-linux-arm64/chrome`)
  .concat(['/usr/bin/chromium']).find((p) => fs.existsSync(p));

(async () => {
  fs.mkdirSync(outdir, { recursive: true });
  const server = spawn('node', ['tools/web/serve.js', 'build/web', '8099'], { stdio: 'ignore' });
  await new Promise((r) => setTimeout(r, 800));
  const browser = await chromium.launch({
    executablePath: chrome, headless: true,
    args: ['--no-sandbox', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'],
  });
  const page = await browser.newPage({ viewport: { width: 1024, height: 820 } });
  const beats = [];
  const errors = [];
  page.on('console', (m) => {
    const t = m.text();
    if (t.startsWith('[web]')) beats.push(t);
    if (m.type() === 'error' || /error|fail/i.test(t) && !t.startsWith('[web]')) errors.push(t);
  });
  page.on('pageerror', (e) => errors.push('pageerror: ' + e.message));
  await page.goto('http://localhost:8099/', { waitUntil: 'load' });
  await page.waitForTimeout(6000); // wasm + 6 MB data
  await page.mouse.click(300, 300);
  const shots = [];
  const shot = async (name) => { const f = path.join(outdir, name + '.png'); await page.screenshot({ path: f }); shots.push(f); };
  await shot('00-load');
  // clutch + throttle on the grid, release B when the tape rises, then hold the throttle
  await page.keyboard.down('KeyX');
  await page.keyboard.down('KeyZ');
  const t0 = Date.now();
  let released = false;
  let n = 1;
  while ((Date.now() - t0) / 1000 < seconds) {
    await page.waitForTimeout(1000);
    if (!released && (Date.now() - t0) > 9000) { await page.keyboard.up('KeyX'); released = true; }
    if ((Date.now() - t0) / 1000 > n * 6) { await shot(String(n).padStart(2, '0') + '-t' + Math.round((Date.now() - t0) / 1000)); n++; }
  }
  await shot('99-end');
  await browser.close();
  server.kill();
  const fps = beats.map((b) => Number((b.match(/fps (\d+)/) || [])[1])).filter((x) => x > 0);
  const avg = fps.length ? fps.reduce((a, b) => a + b, 0) / fps.length : 0;
  console.log(`heartbeats ${beats.length}, fps min ${Math.min(...fps)} avg ${avg.toFixed(1)} max ${Math.max(...fps)}`);
  console.log(beats.slice(0, 3).join('\n'));
  console.log(beats.slice(-3).join('\n'));
  console.log(`errors: ${errors.length}`);
  errors.slice(0, 8).forEach((e) => console.log('  ' + e));
  console.log('screenshots: ' + shots.join(' '));
  process.exit(errors.length && !beats.length ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
