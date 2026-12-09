// Builds every Product Hunt asset for MacClean into ../assets, following
// ../product-hunt-media-assets-skill.md (gallery §4.3, launch banners §6).
//
//   cd docs/marketing/phlisting/media && npm install && npm run build
//
// Launch facts come from the environment; anything not set is left off the banners:
//   PH_LAUNCH_DATE=2026-12-15   PH_LAUNCH_TIME="12:01 AM"   (Pacific time)
//   PH_UPCOMING_URL=...         PH_LAUNCH_URL=...           (short links, no https://)
//   PH_VOTES=412                PH_RANK=7  PH_RANK_PERIOD=Day|Week|Month
// The rank banner is only made when PH_RANK is set. PH_HUE_TEST=1 also renders the banners in
// a green and a purple hue into $TMPDIR for the §6.8 side-by-side check.
//
// Inputs:
//   captures/<screen>/{tl,tr,bl,br}.jpg  four 2x tiles of the real MacClean window (960x720 pt),
//                                        from the shipped build running on the fictional home
//                                        made by seed-demo-home.sh
// Re-running overwrites the same filenames.
import { chromium } from 'playwright';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.resolve(HERE, '../assets');
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'macclean-media-'));
fs.mkdirSync(OUT, { recursive: true });
const fileUrl = p => 'file://' + p;

// ---- Product config ----------------------------------------------------------------------------
// The mark is a gradient from teal (0.10,0.78,0.72: H 175) to blue (0.13,0.40,0.92: H 219), see
// scripts/make-icon.swift. Its midpoint, (0.115,0.59,0.82), is H 200; S is capped at 42% (§6.3).
const PRODUCT = {
  name: 'MacClean',
  hue: 200,
  sat: 42,
  promise: 'Free up Mac space, safely',              // 7 words or fewer
};
const env = k => process.env[k] || null;
const LAUNCH = {
  date: env('PH_LAUNCH_DATE'),
  time: env('PH_LAUNCH_TIME'),
  upcomingUrl: env('PH_UPCOMING_URL'),
  launchUrl: env('PH_LAUNCH_URL'),
  votes: env('PH_VOTES'),
  rank: env('PH_RANK'),
  rankPeriod: env('PH_RANK_PERIOD') || 'Day',
};

// ---- Product Hunt colours (§6.2): identical for every product --------------------------------
const PH = { coral: '#FF6154', tint: '#FFF1EF', tintLine: '#F6D9D4', ink: '#0B0F19', label: '#8A90A0' };

// ---- Type (§6.7): Inter, local files so every rebuild uses the same face -----------------------
const INTER = path.join(HERE, 'node_modules/@fontsource/inter/files');
const FONT_CSS = [400, 500, 600, 700, 800].map(w => `@font-face{font-family:Inter;font-style:normal;font-weight:${w};
  font-display:block;src:url('${fileUrl(path.join(INTER, `inter-latin-${w}-normal.woff2`))}') format('woff2')}`).join('\n') + `
  *{box-sizing:border-box;margin:0;padding:0}
  body{font-family:Inter,sans-serif;font-feature-settings:'ss01','cv11';-webkit-font-smoothing:antialiased}`;

// ---- Chromium ----------------------------------------------------------------------------------
function chromiumPath() {
  if (process.env.PW_CHROMIUM) return process.env.PW_CHROMIUM;
  const cache = path.join(os.homedir(), 'Library/Caches/ms-playwright');
  if (!fs.existsSync(cache)) return undefined;
  for (const d of fs.readdirSync(cache).filter(d => d.startsWith('chromium_headless_shell-')).sort().reverse()) {
    for (const sub of fs.readdirSync(path.join(cache, d))) {
      const p = path.join(cache, d, sub, 'chrome-headless-shell');
      if (fs.existsSync(p)) return p;
    }
  }
  return undefined;
}
const browser = await chromium.launch({ executablePath: chromiumPath() });

// ---- Contrast (§6.2): WCAG ratio of a colour against the lightest field pixels behind a text --
const hex = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255);
const lum = ([r, g, b]) => [r, g, b].map(c => c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
  .reduce((a, c, i) => a + c * [0.2126, 0.7152, 0.0722][i], 0);
const ratio = (a, b) => (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);

async function fieldLuminanceBehind(page, sel) {
  // Hide every text element, shoot the box the text occupies, and take the 98th-percentile
  // luminance of what is behind it (grain makes the single brightest pixel meaningless).
  const box = await page.locator(sel).first().boundingBox();
  if (!box) return null;
  await page.addStyleTag({ content: '[data-text]{visibility:hidden!important}' });
  const buf = await page.screenshot({ clip: box });
  const l = await page.evaluate(async (b64) => {
    const img = new Image(); img.src = 'data:image/png;base64,' + b64; await img.decode();
    const c = document.createElement('canvas'); c.width = img.width; c.height = img.height;
    const x = c.getContext('2d'); x.drawImage(img, 0, 0);
    const d = x.getImageData(0, 0, c.width, c.height).data, ls = [];
    const lin = v => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; };
    for (let i = 0; i < d.length; i += 16) ls.push(0.2126 * lin(d[i]) + 0.7152 * lin(d[i + 1]) + 0.0722 * lin(d[i + 2]));
    ls.sort((a, b) => a - b); return ls[Math.floor(ls.length * 0.98)];
  }, buf.toString('base64'));
  await page.addStyleTag({ content: '[data-text]{visibility:visible!important}' });
  return l;
}

const report = [];
let pageNo = 0;
async function shoot(html, w, h, out, { scale = 1, checks = [] } = {}) {
  const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: scale });
  const src = path.join(WORK, `page-${++pageNo}.html`);
  fs.writeFileSync(src, `<!doctype html><meta charset="utf-8"><style>${FONT_CSS}</style>${html}`);
  await page.goto(fileUrl(src), { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  const fontOk = await page.evaluate(() => ['400', '800'].every(w => document.fonts.check(`${w} 40px Inter`)));
  if (!fontOk) throw new Error(`${path.basename(out)}: Inter did not load`);
  const broken = await page.evaluate(() => [...document.images].filter(i => !i.naturalWidth).map(i => i.src));
  if (broken.length) throw new Error(`${path.basename(out)}: image(s) failed to load: ${broken.join(', ')}`);
  await page.locator('#root').screenshot({ path: out });
  for (const c of checks) {
    const bg = await fieldLuminanceBehind(page, c.sel);
    if (bg == null) continue;
    const r = ratio(lum(hex(c.color)), bg);
    report.push({ file: path.basename(out), what: c.what, ratio: r, min: c.min, ok: r >= c.min });
  }
  await page.close();
}

// ---- The field (§6.3) --------------------------------------------------------------------------
// One glow of the product's colour behind the hero, a near-black field breathing the hue, a fine
// grid masked to the glow, and grain. Nothing else ever goes on it.
const GRAIN = `data:image/svg+xml;utf8,${encodeURIComponent(
  `<svg xmlns="http://www.w3.org/2000/svg" width="240" height="240"><filter id="n"><feTurbulence type="fractalNoise" baseFrequency=".85" numOctaves="3" stitchTiles="stitch"/><feColorMatrix type="saturate" values="0"/></filter><rect width="100%" height="100%" filter="url(#n)"/></svg>`)}`;

function field(H, S, glowAt, s = 1) {
  // §6.3 calls it an 860 x 600 glow. CSS ellipse sizes are radii, so they are halved here: at full
  // radii the glow covers the whole square and the headline drops under the §6.2 contrast floor.
  const bg = `radial-gradient(ellipse ${430 * s}px ${300 * s}px at ${glowAt}, hsla(${H} 88% 58% / .34), transparent 70%),
    radial-gradient(ellipse 130% 85% at 50% 0%, hsl(${H} ${S + 6}% 9%), hsl(${H} ${S}% 5%) 72%)`;
  const layers = `
    <div style="position:absolute;inset:0;pointer-events:none;
      background-image:linear-gradient(rgba(255,255,255,.055) 1px, transparent 1px),
                       linear-gradient(90deg, rgba(255,255,255,.055) 1px, transparent 1px);
      background-size:64px 64px;
      -webkit-mask-image:radial-gradient(ellipse ${520 * s}px ${400 * s}px at ${glowAt}, #000 0%, transparent 75%);
              mask-image:radial-gradient(ellipse ${520 * s}px ${400 * s}px at ${glowAt}, #000 0%, transparent 75%)"></div>
    <div style="position:absolute;inset:0;pointer-events:none;background:url('${GRAIN}');opacity:.06;mix-blend-mode:overlay"></div>`;
  return { bg, layers };
}

// ---- 1. Stitch the 2x window tiles into one 1920x1440 PNG per screen -------------------------
const shots = {};
for (const screen of fs.readdirSync(path.join(HERE, 'captures')).sort()) {
  const dir = path.join(HERE, 'captures', screen);
  if (!fs.statSync(dir).isDirectory()) continue;
  const t = n => fileUrl(path.join(dir, n + '.jpg'));
  const out = path.join(WORK, screen + '.png');
  await shoot(`<div id="root" style="position:relative;width:1920px;height:1440px;border-radius:22px;overflow:hidden;background:#000">
      <img src="${t('tl')}" style="position:absolute;left:0;top:0;width:960px;height:720px">
      <img src="${t('tr')}" style="position:absolute;left:960px;top:0;width:960px;height:720px">
      <img src="${t('bl')}" style="position:absolute;left:0;top:720px;width:960px;height:720px">
      <img src="${t('br')}" style="position:absolute;left:960px;top:720px;width:960px;height:720px">
    </div>`, 1920, 1440, out);
  shots[screen] = fileUrl(out);
}

// ---- 2. Logo (§3): 240x240 opaque, drawn natively with the icon's own gradient and mark -------
const LOGO = path.join(OUT, 'logo-240x240.png');
execFileSync('swift', [path.join(HERE, 'make-logo.swift'), LOGO, '240'], { stdio: 'inherit' });
const MARK = fileUrl(LOGO);   // the mark, in its real colours, for the banner lockup

// ---- 3. Gallery (§4): 1270x760, dark field lit by the product's hue ---------------------------
// The app's screens are dark, so the field is the dark one. Headline <= 7 words with one coral
// phrase ([...]), supporting line <= 15 words, 64 px margin, smallest type 28 px.
const GALLERY = [
  { file: 'gallery-01-hook', shot: 'clean-up',
    h: 'Free up Mac space, [safely]',
    s: 'Cleans only the caches that apps and tools rebuild by themselves.' },
  { file: 'gallery-02-core-flow', shot: 'storage-map',
    h: 'See what [fills your disk]',
    s: 'A read-only map by category and folder. Click to dig in.' },
  { file: 'gallery-03-payoff', shot: 'large-files',
    h: 'Find the [big files] you forgot',
    s: 'Large files by kind, with a filter for what you haven’t used in 90 days.' },
  { file: 'gallery-04-difference', shot: 'duplicates',
    h: 'Duplicates matched [by contents]',
    s: 'Same bytes, not same name. You can never tick every copy.' },
  { file: 'gallery-05-control', shot: 'confirm',
    h: 'Nothing moves [without asking you]',
    s: 'To the Trash by default, logged in History, and you can put it back.' },
  { file: 'gallery-06-start', shot: 'welcome',
    h: 'Free, open source, [no network]',
    s: 'MIT licensed. macOS 14 or later, Apple silicon and Intel.' },
];
const coral = t => t.replace(/\[(.+?)\]/, `<span style="color:${PH.coral}">$1</span>`);
const words = t => t.replace(/[\[\]]/g, '').split(/\s+/).length;

function slide(g, i, n) {
  const H = PRODUCT.hue, S = PRODUCT.sat;
  const panelW = 1000, panelH = 750, panelTop = 222;
  const f = field(H, S, `50% ${Math.round((panelTop + 200) / 760 * 100)}%`);
  return `<div id="root" style="position:relative;width:1270px;height:760px;overflow:hidden;background:${f.bg};color:#fff">
    ${f.layers}
    <div style="position:absolute;left:64px;top:64px;right:64px">
      <div style="display:flex;justify-content:space-between;align-items:baseline;gap:24px">
        <div data-text class="h" style="font-size:56px;line-height:1.1;font-weight:800;letter-spacing:-.03em;white-space:nowrap">${coral(g.h)}</div>
        <div data-text style="font-size:28px;font-weight:500;color:rgba(255,255,255,.5);letter-spacing:.02em;white-space:nowrap">${String(i).padStart(2, '0')} / ${String(n).padStart(2, '0')}</div>
      </div>
      <div data-text class="s" style="font-size:28px;line-height:1.45;color:rgba(255,255,255,.64);margin-top:10px;white-space:nowrap">${g.s}</div>
    </div>
    <div style="position:absolute;left:${(1270 - panelW) / 2}px;top:${panelTop}px;width:${panelW}px;height:${panelH}px;
      border-radius:14px;overflow:hidden;border:1px solid rgba(255,255,255,.10);box-shadow:0 28px 60px rgba(0,0,0,.45)">
      <img src="${shots[g.shot]}" style="width:100%;height:100%;display:block">
    </div>
  </div>`;
}

for (const [i, g] of GALLERY.entries()) {
  if (words(g.h) > 7 || words(g.s) > 15) throw new Error(`${g.file}: copy too long`);
  if (!shots[g.shot]) throw new Error(`${g.file}: no capture "${g.shot}"`);
  const big = path.join(WORK, g.file + '@2x.png');
  await shoot(slide(g, i + 1, GALLERY.length), 1270, 760, big, { scale: 2, checks: [
    { sel: '.h', color: '#FFFFFF', what: 'headline white', min: 15 },
    { sel: '.h span', color: PH.coral, what: 'coral phrase', min: 5 },
  ] });
  execFileSync('sips', ['-z', '760', '1270', big, '--out', path.join(OUT, g.file + '-1270x760.png')], { stdio: 'ignore' });
}

// ---- 4. Launch banners (§6) --------------------------------------------------------------------
const SHAPES = {
  '1x1':  { w: 1080, h: 1080, layout: 'stack', s: 1,   pad: [84, 80, 84, 80] },
  '16x9': { w: 1600, h: 900,  layout: 'split', s: 1,   pad: [88, 104, 88, 104] },
  '9x16': { w: 1080, h: 1920, layout: 'stack', s: 1.3, pad: [270, 104, 360, 104] },
};

const MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
function launchDay() {
  if (!LAUNCH.date) return null;
  const [y, m, d] = LAUNCH.date.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  const long = dt.toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric', timeZone: 'UTC' });
  return { month: MONTHS[m - 1], day: String(d), long };
}

// §6.6: status, headline, sub-line and badge label each say something different.
function moment(kind) {
  const day = launchDay();
  if (kind === 'coming-soon') return {
    status: 'Coming soon',
    headline: 'Launching on [Product Hunt]',
    sub: day ? `${day.long}${LAUNCH.time ? ` · ${LAUNCH.time} PT` : ''}` : PRODUCT.promise,
    label: 'Get notified on',
    right: { kind: 'date', month: day ? day.month : 'DATE', day: day ? day.day : 'TBC' },
    link: LAUNCH.upcomingUrl,
  };
  if (kind === 'live') return {
    status: 'Launch day',
    headline: 'We’re live on [Product Hunt]',
    sub: PRODUCT.promise,
    label: 'Upvote us on',
    right: { kind: 'votes', votes: LAUNCH.votes || '—' },
    link: LAUNCH.launchUrl,
  };
  return {
    status: 'Final results',
    headline: `[#${LAUNCH.rank}] Product of the ${LAUNCH.rankPeriod}`,
    sub: `Thank you to everyone who upvoted ${PRODUCT.name}.`,
    label: 'Featured on',
    right: { kind: 'votes', votes: LAUNCH.votes || '—' },
    link: LAUNCH.launchUrl,
  };
}

function badge(m, H, s) {
  const px = n => `${n * s}px`;
  const right = m.right.kind === 'votes'
    ? `<svg width="${30 * s}" height="${26 * s}" viewBox="0 0 30 26"><path d="M15 3 L27 23 L3 23 Z" fill="${PH.coral}" stroke="${PH.coral}" stroke-width="4" stroke-linejoin="round"/></svg>
       <div data-text style="font-size:${px(42)};font-weight:800;letter-spacing:-.02em;color:${PH.ink};line-height:1;margin-top:${px(8)}">${m.right.votes}</div>`
    : `<div data-text style="font-size:${px(17)};font-weight:700;letter-spacing:.16em;color:${PH.coral};line-height:1">${m.right.month}</div>
       <div data-text style="font-size:${px(48)};font-weight:800;letter-spacing:-.02em;color:${PH.ink};line-height:1;margin-top:${px(6)}">${m.right.day}</div>`;
  return `<div id="badge" style="width:${px(700)};max-width:100%;height:${px(150)};background:#fff;border-radius:${px(22)};display:flex;overflow:hidden;
      box-shadow:0 0 0 1px rgba(255,255,255,.10), 0 ${px(30)} ${px(70)} ${px(-8)} rgba(0,0,0,.7), 0 0 ${px(120)} hsla(${H} 88% 58% / .12)">
    <div style="flex:1;display:flex;align-items:center;gap:${px(20)};padding:0 ${px(32)};min-width:0">
      <div style="flex:none;width:${px(78)};height:${px(78)};border-radius:50%;background:${PH.coral};color:#fff;
        display:flex;align-items:center;justify-content:center;font-size:${px(44)};font-weight:800;letter-spacing:-.02em">P</div>
      <div style="min-width:0">
        <div data-text style="font-size:${px(15)};font-weight:700;letter-spacing:.16em;text-transform:uppercase;color:${PH.label};white-space:nowrap">${m.label}</div>
        <div data-text style="font-size:${px(42)};font-weight:800;letter-spacing:-.025em;color:${PH.ink};line-height:1.1;white-space:nowrap">Product Hunt</div>
      </div>
    </div>
    <div style="flex:none;width:${px(168)};background:${PH.tint};border-left:1px solid ${PH.tintLine};
      display:flex;flex-direction:column;align-items:center;justify-content:center">${right}</div>
  </div>`;
}

function banner(kind, shapeName, H = PRODUCT.hue, S = PRODUCT.sat) {
  const sh = SHAPES[shapeName], s = sh.s, px = n => `${n * s}px`;
  const m = moment(kind);
  const split = sh.layout === 'split';
  const f = field(H, S, split ? '75% 52%' : '50% 66%', s);
  const lockup = `<div style="display:flex;align-items:center;gap:${px(16)}">
      <img src="${MARK}" style="width:${px(56)};height:${px(56)};border-radius:${px(13)};display:block">
      <div data-text style="font-size:${px(34)};font-weight:700;letter-spacing:-.02em;color:#fff">${PRODUCT.name}</div>
    </div>`;
  const chip = `<div style="display:inline-flex;align-items:center;gap:${px(12)};padding:${px(10)} ${px(20)} ${px(10)} ${px(16)};
      border-radius:999px;background:rgba(255,255,255,.07);border:1px solid rgba(255,255,255,.14)">
      <span style="width:${px(10)};height:${px(10)};border-radius:50%;background:${PH.coral};
        box-shadow:0 0 0 ${px(4)} rgba(255,97,84,.18), 0 0 ${px(14)} rgba(255,97,84,.6)"></span>
      <span data-text style="font-size:${px(19)};font-weight:600;letter-spacing:.16em;text-transform:uppercase;color:rgba(255,255,255,.9)">${m.status}</span>
    </div>`;
  const hs = split ? 80 : 84, measure = split ? 620 : 780;
  const copy = `${chip}
    <div data-text class="h" style="margin-top:${px(30)};max-width:${px(measure)};font-size:${px(hs)};font-weight:800;line-height:1.05;
      letter-spacing:-.03em;color:#fff;text-wrap:balance">${coral(m.headline)}</div>
    <div data-text class="s" style="margin-top:${px(20)};max-width:${px(measure)};font-size:${px(28)};line-height:1.4;color:rgba(255,255,255,.64);text-wrap:balance">${m.sub}</div>`;
  const link = m.link ? `<div data-text style="font-size:${px(22)};font-weight:500;letter-spacing:.01em;color:rgba(255,255,255,.5)">${m.link}</div>` : '<div></div>';
  const [pt, pr, pb, pl] = sh.pad;
  const inner = split
    ? `<div style="position:relative;height:100%;display:grid;grid-template-columns:1fr auto;column-gap:72px;padding:${pt}px ${pr}px ${pb}px ${pl}px">
        <div style="display:flex;flex-direction:column;justify-content:space-between;min-width:0">
          ${lockup}<div>${copy}</div>${link}
        </div>
        <div style="display:flex;align-items:center">${badge(m, H, s)}</div>
      </div>`
    : `<div style="position:relative;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:space-between;
        text-align:center;padding:${pt}px ${pr}px ${pb}px ${pl}px">
        ${lockup}
        <div style="display:flex;flex-direction:column;align-items:center">${copy}
          <div style="margin-top:${px(56)};width:100%;display:flex;justify-content:center">${badge(m, H, s)}</div>
        </div>
        ${link}
      </div>`;
  // §6.3 puts the glow behind the badge (50% 66% stacked, 75% 52% split). Those are where the
  // badge sits in the reference layout; here the glow is centred on the badge as laid out, so it
  // never drifts up under the headline when a shape's proportions move the badge.
  const tpl = field(H, S, '__AT__', s);
  return `<div id="root" style="position:relative;width:${sh.w}px;height:${sh.h}px;overflow:hidden;background:${f.bg}">
    ${f.layers}${inner}</div>
    <script>
      const root = document.getElementById('root'), b = document.getElementById('badge').getBoundingClientRect();
      const at = Math.round(b.left + b.width / 2) + 'px ' + Math.round(b.top + b.height / 2) + 'px';
      root.style.background = ${JSON.stringify(tpl.bg)}.replaceAll('__AT__', at);
      const grid = root.firstElementChild, m = ${JSON.stringify(tpl.layers.match(/mask-image:(radial-gradient\([^;]+\))/)[1])}.replaceAll('__AT__', at);
      grid.style.webkitMaskImage = m; grid.style.maskImage = m;
    </script>`;
}

const KINDS = ['coming-soon', 'live', ...(LAUNCH.rank ? ['rank'] : [])];
for (const f of fs.readdirSync(OUT).filter(f => f.startsWith('social-'))) fs.rmSync(path.join(OUT, f));
const bannerChecks = [
  { sel: '.h', color: '#FFFFFF', what: 'headline white', min: 15 },
  { sel: '.h span', color: PH.coral, what: 'coral phrase', min: 5 },
];
for (const kind of KINDS) {
  for (const [name, sh] of Object.entries(SHAPES)) {
    await shoot(banner(kind, name), sh.w, sh.h, path.join(OUT, `social-${kind}-${name}.png`), { checks: bannerChecks });
  }
}

// §6.8: the same system rendered for two other hues, for a side-by-side look (not delivered).
if (process.env.PH_HUE_TEST) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'macclean-hue-test-'));
  for (const [label, H, S] of [['green', 145, 42], ['purple', 270, 42]]) {
    for (const kind of KINDS) for (const [name, sh] of Object.entries(SHAPES)) {
      await shoot(banner(kind, name, H, S), sh.w, sh.h, path.join(dir, `${label}-${kind}-${name}.png`), { checks: bannerChecks });
    }
  }
  console.log(`hue test renders: ${dir}`);
}

await browser.close();
fs.rmSync(WORK, { recursive: true, force: true });

// ---- 5. Verify every file by script --------------------------------------------------------
const expect = {
  'logo-240x240.png': [240, 240, 2 * 1024 * 1024],
  ...Object.fromEntries(GALLERY.map(g => [g.file + '-1270x760.png', [1270, 760, 2 * 1024 * 1024]])),
  ...Object.fromEntries(KINDS.flatMap(k => Object.entries(SHAPES).map(([n, s]) => [`social-${k}-${n}.png`, [s.w, s.h, Infinity]]))),
};
let bad = 0;
for (const [f, [w, h, max]] of Object.entries(expect)) {
  const p = path.join(OUT, f);
  if (!fs.existsSync(p)) { console.log(`MISSING  ${f}`); bad++; continue; }
  const info = execFileSync('sips', ['-g', 'pixelWidth', '-g', 'pixelHeight', '-g', 'format', p]).toString();
  const W = +info.match(/pixelWidth: (\d+)/)[1], H = +info.match(/pixelHeight: (\d+)/)[1];
  const fmt = info.match(/format: (\w+)/)[1], size = fs.statSync(p).size;
  const ok = W === w && H === h && fmt === 'png' && size > 0 && size <= max;
  if (!ok) bad++;
  console.log(`${ok ? 'ok      ' : 'FAIL    '} ${f}  ${W}x${H} ${fmt} ${(size / 1024).toFixed(0)} KB`);
}
const worst = {};
for (const r of report) {
  const k = `${r.file.startsWith('gallery') ? 'gallery' : r.file.split('-').slice(0, 3).join('-').replace(/\.png$/, '').startsWith('social') && !r.file.includes('hue') ? 'banners' : 'other'} ${r.what}`;
  if (!worst[k] || r.ratio < worst[k].ratio) worst[k] = r;
  if (!r.ok) { bad++; console.log(`FAIL     contrast ${r.file} ${r.what} ${r.ratio.toFixed(1)}:1 (needs ${r.min}:1)`); }
}
for (const [k, r] of Object.entries(worst)) console.log(`contrast ${k}: worst ${r.ratio.toFixed(1)}:1 (${r.file}), needs ${r.min}:1`);
if (bad) { console.error(`${bad} check(s) failed`); process.exit(1); }
