import { spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import readline from 'node:readline/promises';
import { registerApi } from './lib/api.mjs';
import { registerClusters } from './lib/clusters.mjs';
import { registerDav } from './lib/dav.mjs';
import { registerAi } from './lib/ai.mjs';
import { registerDuplicates } from './lib/duplicates.mjs';
import { registerMap } from './lib/map.mjs';
import { registerMedia } from './lib/media.mjs';
import { openDb } from './lib/db.mjs';
import { HttpError, json, Router, sendFile } from './lib/http.mjs';
import { Indexer } from './lib/indexer.mjs';
import { Library } from './lib/library.mjs';
import { Previews } from './lib/previews.mjs';
import { describe, resources } from './lib/resources.mjs';
import { renderShell } from './lib/shell.mjs';
import { registerImmich } from './lib/immich/server.mjs';
import { APP_ROOT, findExiftool, findFfmpeg, GALLERY_BUILD } from './lib/tools.mjs';
import { isLoopback, keyOf, lanAddresses, pairKey, pairUrl, sameKey } from './lib/lan.mjs';
import { banner, c, readyPanel } from './lib/ui.mjs';
import { install } from './install.mjs';

const DATA = process.env.FRAMES_DATA ? path.resolve(process.env.FRAMES_DATA) : path.join(APP_ROOT, 'data');
// Temp files of Frames and every tool it runs (exiftool unpacks itself into TEMP) stay in the data folder
process.env.TMP = process.env.TEMP = process.env.TMPDIR = path.join(DATA, 'tmp');
fs.mkdirSync(process.env.TMP, { recursive: true });
const CONFIG = path.join(DATA, 'config.json');
const JS = process.env.FRAMES_JS ? path.resolve(process.env.FRAMES_JS) : path.join(APP_ROOT, 'js');
const PORT = Number(process.env.PORT) || 7310;
// Phones on the same network can connect (with the pairing code); --local keeps Frames to this PC
const LAN = !process.argv.includes('--local');
const arg = (name) => (process.argv.includes(name) ? process.argv[process.argv.indexOf(name) + 1] : undefined);

fs.mkdirSync(DATA, { recursive: true });
const isDir = (d) => d && fs.statSync(d, { throwIfNoEntry: false })?.isDirectory();
const savedRoot = arg('--dir') ?? JSON.parse(fs.existsSync(CONFIG) ? fs.readFileSync(CONFIG, 'utf8') : '{}').dir;

banner();
try {
  await install({ folderStep: !isDir(savedRoot) });
} catch (e) {
  console.error(`\n  ${c.red('× Setup stopped:')} ${e.message}`);
  console.error(`  ${c.dim('Check your internet connection and start Frames again; finished steps are kept.')}`);
  process.exit(1);
}
const MAIN_JS = path.join(JS, 'memories-main.js');
if (!fs.existsSync(path.join(GALLERY_BUILD, 'index.html')) && !fs.existsSync(MAIN_JS)) {
  console.error('The web interface is not built yet. Run: node standalone/build-gallery.mjs');
  process.exit(1);
}

async function askRoot() {
  let dir = savedRoot;
  if (!isDir(dir)) {
    console.log(`   Which folder holds your photos? ${c.dim('Frames only reads it; nothing is uploaded.')}`);
    console.log(`   ${c.dim('Tip: drag the folder into this window, then press Enter.')}`);
  }
  while (!isDir(dir)) {
    if (dir) console.log(`   ${c.red('×')} Not a folder: ${dir}`);
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
    // A dragged-in folder can arrive quoted, or as PowerShell's & '...'
    dir = (await rl.question(`   ${c.pink('›')} `))
      .trim()
      .replace(/^&\s*/, '')
      .replace(/^["']|["']$/g, '');
    rl.close();
  }
  dir = path.resolve(dir);
  fs.writeFileSync(CONFIG, JSON.stringify({ dir }, null, 2));
  return dir;
}

const locale = Intl.DateTimeFormat().resolvedOptions().locale;
const ctx = {
  version: JSON.parse(fs.readFileSync(path.join(APP_ROOT, 'package.json'), 'utf8')).version,
  port: PORT,
  uid: 'me',
  displayName: os.userInfo().username,
  token: randomBytes(24).toString('hex'),
  buildId: (fs.statSync(MAIN_JS, { throwIfNoEntry: false })?.mtimeMs ?? 0).toString(36),
  language: locale.split('-')[0],
  locale: locale.replace('-', '_'),
  dataDir: DATA,
  root: await askRoot(),
  et: await findExiftool(),
  ff: findFfmpeg(),
  dayFilters: [],
  clustersOf: {},
};
if (!ctx.ff) console.warn('ffmpeg not found: thumbnails and video previews will be missing.');
for (const line of describe(resources())) console.log(`   ${c.dim(line)}`);
ctx.db = openDb(path.join(DATA, 'frames.db'));
const KEY = pairKey(ctx.db);
ctx.lib = new Library(ctx);
ctx.abs = (rel) => ctx.lib.abs(rel);
ctx.previews = new Previews({ dir: path.join(DATA, 'previews'), ff: ctx.ff, et: ctx.et });
ctx.indexer = new Indexer(ctx);

// A different library folder than last time: start from a clean index
if (ctx.db.getKv('root') !== ctx.root) {
  ctx.db.exec('DELETE FROM nodes; DELETE FROM trash;');
  fs.rmSync(path.join(DATA, 'previews'), { recursive: true, force: true });
  ctx.db.setKv('root', ctx.root);
}
ctx.lib.migrateLegacyFolders();

const router = new Router();
registerApi(router, ctx);
registerClusters(router, ctx);
registerMap(router, ctx);
registerMedia(router, ctx);
registerAi(router, ctx);
registerDuplicates(router, ctx);
registerDav(router, ctx);
registerImmich(router, ctx);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript',
  '.css': 'text/css',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.ico': 'image/x-icon',
  '.webp': 'image/webp',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
  '.wasm': 'application/wasm',
  '.webmanifest': 'application/manifest+json',
  '.txt': 'text/plain',
};
const hasGallery = fs.existsSync(path.join(GALLERY_BUILD, 'index.html'));
/** Gallery's static web app with SPA fallback; index.html marks the browser signed in (single local user). */
function serveGallery(req, res, p) {
  let decoded;
  try {
    decoded = decodeURIComponent(p);
  } catch {
    throw new HttpError(400, 'Bad path');
  }
  const rel = path.normalize(decoded).replace(/^[\/]+/, '');
  let file = path.join(GALLERY_BUILD, rel);
  if (!file.startsWith(GALLERY_BUILD) || !fs.statSync(file, { throwIfNoEntry: false })?.isFile())
    file = path.join(GALLERY_BUILD, 'index.html');
  const html = file.endsWith('.html');
  res.writeHead(200, {
    'Content-Type': MIME[path.extname(file)] ?? 'application/octet-stream',
    'Cache-Control': rel.startsWith('_app/immutable/') ? 'public, max-age=31536000, immutable' : 'no-cache',
    ...(html && { 'Set-Cookie': 'immich_is_authenticated=true; Path=/; SameSite=Lax' }),
  });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(file)
    .on('error', () => res.destroy())
    .pipe(res);
}

const shell = () => renderShell(ctx);
const ALLOWED_HOSTS = new Set([`localhost:${PORT}`, `127.0.0.1:${PORT}`, `[::1]:${PORT}`]);
const SAFE = new Set(['GET', 'HEAD', 'OPTIONS', 'PROPFIND']);

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, `http://${req.headers.host}`);
  const p = url.pathname;
  try {
    // The QR code's link: remember the pairing code in this browser
    if (p === '/pair' && sameKey(url.searchParams.get('key'), KEY))
      return res
        .writeHead(302, {
          'Set-Cookie': `frames_key=${KEY}; Path=/; HttpOnly; SameSite=Lax; Max-Age=315360000`,
          Location: '/',
        })
        .end();
    // Other devices need the pairing code; this PC only answers to localhost names (blocks DNS rebinding)
    if (!isLoopback(req.socket.remoteAddress)) {
      if (!sameKey(keyOf(req), KEY)) throw new HttpError(401, 'Not paired: scan the QR code Frames shows on your PC');
    } else if (!ALLOWED_HOSTS.has(req.headers.host)) throw new HttpError(403, 'Forbidden host');
    // State changes need the page's token or the pairing code in a header (blocks cross-site requests)
    const sameOrigin =
      req.headers['sec-fetch-site'] === 'same-origin' ||
      req.headers.requesttoken === ctx.token ||
      sameKey(req.headers['x-api-key'], KEY);
    if (!SAFE.has(req.method) && !sameOrigin) throw new HttpError(403, 'Cross-site request blocked');
    // No offline caching worker: serve an empty one so registration succeeds quietly
    if (p === '/apps/memories/static/service-worker.js') {
      res.writeHead(200, {
        'Content-Type': 'text/javascript',
        'Service-Worker-Allowed': '/',
        'Cache-Control': 'no-store',
      });
      return res.end('// Frames: no service worker cache');
    }

    if (p === '/apps/memories' || (p === '/' && !hasGallery))
      return res.writeHead(302, { Location: '/apps/memories/' }).end();
    if (p === '/custom.css') return res.writeHead(200, { 'Content-Type': 'text/css' }).end();
    if (p === '/.well-known/immich') return json(res, { api: { endpoint: '/api' } });
    if (p.startsWith('/apps/memories/js/'))
      return sendFile(req, res, path.join(JS, path.basename(p)), {
        type: p.endsWith('.js') ? 'text/javascript' : undefined,
        cache: 'no-cache',
      });
    if (p.startsWith('/apps/memories/img/'))
      return sendFile(req, res, path.join(APP_ROOT, 'img', path.basename(p)), { type: 'image/svg+xml' });
    const m = router.match(req.method, p);
    if (m) return await m.fn(req, res, m.params, url);
    if (req.method === 'GET' && p.startsWith('/apps/memories/') && !p.startsWith('/apps/memories/api/')) {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
      return res.end(shell());
    }
    if (hasGallery && SAFE.has(req.method) && !p.startsWith('/api/') && !p.startsWith('/remote.php/'))
      return serveGallery(req, res, p);
    if (p.startsWith('/api/') && !p.startsWith('/api/socket.io'))
      console.warn(`Gallery UI asked for ${req.method} ${p}, which Frames does not support yet`);
    throw new HttpError(404, 'Not found');
  } catch (e) {
    if (!(e instanceof HttpError)) console.error(req.method, p, e);
    if (res.headersSent) return res.destroy();
    json(res, { message: e.message }, e.status ?? 500);
  }
});

const appUrl = `http://localhost:${PORT}/${hasGallery ? '' : 'apps/memories/'}`;
const ips = LAN ? lanAddresses() : [];
const ready = (title) =>
  readyPanel({
    title,
    local: appUrl,
    ips,
    port: PORT,
    key: KEY,
    pair: ips[0] && pairUrl(ips[0], PORT, KEY),
    root: ctx.root,
  });
const openBrowser = () => {
  const [cmd, args] = { win32: ['cmd', ['/c', 'start', '', appUrl]], darwin: ['open', [appUrl]] }[process.platform] ?? [
    'xdg-open',
    [appUrl],
  ];
  spawn(cmd, args, { detached: true, stdio: 'ignore' }).unref();
};
// Phone HTTP clients keep idle connections ~15s; Node's default 5s closes them under their feet
server.keepAliveTimeout = 30_000;
server.on('error', async (e) => {
  if (e.code !== 'EADDRINUSE') throw e;
  ready('Frames is already running');
  openBrowser();
  // Keep the window (and its QR code) open until the user is done with it
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  await rl.question(`   ${c.dim('Press Enter to close this window.')} `);
  process.exit(0);
});
server.listen(PORT, LAN ? undefined : '127.0.0.1', () => {
  ready('Frames is running');
  if (!process.argv.includes('--no-open')) openBrowser();
  void ctx.indexer.scan();
});
