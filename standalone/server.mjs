import { execFile, spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pipeline } from 'node:stream';
import { registerApi } from './lib/api.mjs';
import { registerClusters } from './lib/clusters.mjs';
import { registerDav } from './lib/dav.mjs';
import { registerAi } from './lib/ai.mjs';
import { registerDuplicates } from './lib/duplicates.mjs';
import { registerMap } from './lib/map.mjs';
import { registerMedia } from './lib/media.mjs';
import { openDb } from './lib/db.mjs';
import { HttpError, json, Router, sendFile } from './lib/http.mjs';
import { Indexer, mimeOf } from './lib/indexer.mjs';
import { Library } from './lib/library.mjs';
import { Previews } from './lib/previews.mjs';
import { describe, resources } from './lib/resources.mjs';
import { renderShell } from './lib/shell.mjs';
import { registerImmich } from './lib/immich/server.mjs';
import { APP_ROOT, findExiftool, findFfmpeg, GALLERY_BUILD, TOOLS } from './lib/tools.mjs';
import {
  deviceName,
  isLoopback,
  keyOf,
  lanAddresses,
  localHosts,
  pairKey,
  pairUrl,
  refuse,
  SAFE,
  sameKey,
  showKey,
} from './lib/lan.mjs';
import { qrLines } from './lib/qr.mjs';
import {
  aiDoing,
  banner,
  c,
  card,
  dashboard,
  elapsed,
  keys,
  live,
  n,
  powershell,
  progress,
  qrFits,
  readyPanel,
  reraw,
  rule,
  spin,
  width,
} from './lib/ui.mjs';
import { install } from './install.mjs';

const DATA = process.env.FRAMES_DATA ? path.resolve(process.env.FRAMES_DATA) : path.join(APP_ROOT, 'data');
// Temp files of Frames and every tool it runs (exiftool unpacks itself into TEMP) stay in the data folder
process.env.TMP = process.env.TEMP = process.env.TMPDIR = path.join(DATA, 'tmp');
fs.mkdirSync(process.env.TMP, { recursive: true });
const CONFIG = path.join(DATA, 'config.json');
const JS = process.env.FRAMES_JS ? path.resolve(process.env.FRAMES_JS) : path.join(APP_ROOT, 'js');
const PORT = Number(process.env.PORT) || 7310;
const argv = process.argv.slice(2);
// Phones on the same network can connect (with the pairing code); --local keeps Frames to this PC
const LAN = !argv.includes('--local');
const arg = (name) => (argv.includes(name) ? argv[argv.indexOf(name) + 1] : undefined);

/** frames.cmd --help; ? in the running window adds this PC's hardware. */
function help(hw = []) {
  const row = (label, text) => `   ${c.dim(label.padEnd(9))}${text}`;
  return [
    rule('Help'),
    row('Keys', 'O open Frames · Q QR code · R rescan · F photo folder · Ctrl+C stop'),
    row('Start', `frames.cmd --dir "D:\\Photos"   ${c.dim('use another photo folder')}`),
    row('', `frames.cmd --local             ${c.dim('this PC only, no phones')}`),
    row('', `frames.cmd --no-open           ${c.dim("don't open the browser")}`),
    row('', `set PORT=7311 & frames.cmd     ${c.dim('another port')}`),
    row('Settings', 'FRAMES_DATA=<folder> · FRAMES_PROFILE=low|medium|high'),
    row('Data', DATA),
    row('', c.dim('index, thumbnails, AI and settings; never your photos')),
    row('Logs', `${path.join(DATA, 'lens', 'lens.log')} ${c.dim('(AI)')}`),
    row('', `${path.join(TOOLS, 'install.log')} ${c.dim('(setup)')}`),
    row('Phones', "Same Wi-Fi as this PC. Can't connect? Make the Wi-Fi a Private"),
    row('', 'network and allow Node.js on private networks in Windows Firewall.'),
    ...hw.map((l, i) => row(i ? '' : 'This PC', l)),
  ];
}
/** A comma-separated line in rows of at most max columns. */
function wrap(text, max) {
  const rows = [];
  for (const part of text.split(', '))
    if (rows.length && width(`${rows.at(-1)}, ${part}`) <= max) rows[rows.length - 1] += `, ${part}`;
    else rows.push(part);
  return rows;
}

if (['--help', '-h', '/?'].some((a) => argv.includes(a))) {
  console.log(help().join('\n'));
  process.exit(0);
}
const bad = argv.find(
  (a, i) => a.startsWith('-') && argv[i - 1] !== '--dir' && !['--dir', '--local', '--no-open'].includes(a),
);
if (bad) {
  console.error(`Unknown option ${bad} (frames.cmd --help)`);
  process.exit(1);
}

const interactive = live && process.stdin.isTTY;
let area = null; // the card on screen
let quitting = false;
let bye = () => [`   ${c.dim('○')} Stopped. Start frames.cmd again to continue; finished setup steps are kept.`];
/** Ctrl+C at any point: one goodbye line and exit code 0, so frames.cmd closes its window. */
function quit() {
  if (quitting) process.exit(0);
  quitting = true;
  // Python, ffmpeg and setup steps go with this process (LensDaemon's exit hook, libuv's job object)
  if (area) return void (area.stop(bye()), setTimeout(() => process.exit(0), 400));
  if (live) process.stdout.write('\r\x1b[2K');
  for (const l of bye()) console.log(l);
  process.exit(0);
}
// Raw console input from the start: Ctrl+C is a key, so cmd.exe never asks "Terminate batch job (Y/N)?"
const handle = (fn) => keys((s, k) => (k.ctrl && k.name === 'c' ? quit() : fn(s, k)));
handle(() => {});
process.on('SIGINT', quit);
/** The name of the next key pressed, after a prompt. */
const key = (prompt) => (console.log(prompt), new Promise((r) => handle((s, k) => r(k.name ?? s))));

const isDir = (d) => {
  try {
    return !!d && fs.statSync(d).isDirectory();
  } catch {
    return false;
  }
};
const saved = (() => {
  try {
    return JSON.parse(fs.readFileSync(CONFIG, 'utf8').replace(/^\uFEFF/, '')).dir;
  } catch {}
})();
// A folder dropped onto frames.cmd arrives as a bare argument
const wanted = arg('--dir') ?? argv.find((a, i) => !a.startsWith('-') && argv[i - 1] !== '--dir');
const savedRoot = wanted ?? saved;
const samePath = (a, b) => Library.prototype.samePath(path.resolve(a), path.resolve(b));

banner();
const probe = () =>
  fetch(`http://127.0.0.1:${PORT}/apps/memories/api/frames/status`, { signal: AbortSignal.timeout(2000) }).then(
    async (r) => (r.headers.get('x-frames') === 'starting' ? { starting: true } : await r.json().catch(() => ({}))),
    () => null,
  );
const appUrl = () =>
  `http://localhost:${PORT}/${fs.existsSync(path.join(GALLERY_BUILD, 'index.html')) ? '' : 'apps/memories/'}`;
const ips = LAN ? lanAddresses() : [];
/** A link in the browser, a folder in Explorer (so cmd never parses a folder name with &). */
function open(target) {
  const [cmd, args] =
    process.platform !== 'win32'
      ? [process.platform === 'darwin' ? 'open' : 'xdg-open', [target]]
      : target.startsWith('http')
        ? ['cmd', ['/c', 'start', '', target]]
        : ['explorer', [target]];
  spawn(cmd, args, { detached: true, stdio: 'ignore' })
    .on('error', () => {})
    .unref();
}
const qrBlock = (qr) =>
  [
    '',
    `   ${c.dim('Scan with the Frames app or your phone camera (same Wi-Fi):')}`,
    '',
    ...qr.map((l) => `   ${l}`),
    '',
  ].join('\n');
/** Q: the QR code beside the card's info when the window has room, otherwise printed above the card. */
const qrKey = (qr, toggle) =>
  !qr
    ? console.log('No QR code: phone access is off.')
    : qrFits(qr, process.stdout.columns, process.stdout.rows - 1)
      ? (toggle(), area.paint())
      : area.print(qrBlock(qr));

// One Frames at a time: a second start answers before setup, the folder question or the database change anything.
// Listening this early is the lock; requests get 503 until the routes are in.
const server = http.createServer((req, res) =>
  res.writeHead(503, { 'Retry-After': '5', 'X-Frames': 'starting' }).end('Frames is starting'),
);
// Phone HTTP clients keep idle connections ~15s; Node's default 5s closes them under their feet
server.keepAliveTimeout = 30_000;
{
  // 127.0.0.1 also reaches a [::] listener, next to which Windows lets a --local copy bind
  const other = await probe();
  if (other) await alreadyRunning(other);
  const err = await new Promise((r) =>
    server.once('error', r).listen(PORT, LAN ? undefined : '127.0.0.1', () => (server.off('error', r), r(null))),
  );
  if (err?.code === 'EADDRINUSE') await alreadyRunning((await probe()) ?? {});
  else if (err) throw err;
}

/** A second start: open the browser and show the running Frames, mirrored live; nothing else starts. */
async function alreadyRunning(other) {
  if (!other.phase) {
    if (!other.starting) {
      console.log(`   ${c.red('×')} Port ${PORT} is used by another program.`);
      console.log(`     Start Frames on another port: set PORT=${PORT + 1} & frames.cmd`);
      process.exit(1);
    }
    console.log("   Frames is still setting up in its other window;\n   it opens your browser when it's ready.");
    bye = () => [`   ${c.dim('○')} Closed. Frames keeps setting up in its other window.`];
    if (!interactive) process.exit(0);
    await key(c.dim('   Press any key to close this window.'));
    quit();
  }
  if (!argv.includes('--no-open')) open(appUrl());
  if (wanted && !samePath(wanted, other.dir ?? '')) {
    console.log(`   ${c.yellow('!')} Frames is using ${other.dir}.`);
    console.log(`     To switch to ${path.resolve(wanted)}, stop it first (Ctrl+C in its window).`);
  }
  let code = null;
  try {
    // Read-only, while the running Frames writes
    const db = new DatabaseSync(path.join(DATA, 'frames.db'), { readOnly: true });
    code = db.prepare("SELECT value FROM kv WHERE key = 'pairKey'").get()?.value ?? null;
    db.close();
  } catch {}
  const qr = LAN && code && ips[0] ? qrLines(pairUrl(ips[0], PORT, code)) : null;
  if (!interactive) {
    readyPanel({
      title: 'Frames is already running',
      local: appUrl(),
      ips,
      port: PORT,
      key: LAN && code,
      root: other.dir,
    });
    if (live && qr) console.log(qrBlock(qr));
    process.exit(0);
  }
  progress('already running');
  bye = () => [`   ${c.dim('○')} Closed. Frames keeps running in its other window.`];
  let showQr = !!qr;
  if (qr && !qrFits(qr, process.stdout.columns, process.stdout.rows - 1)) console.log(qrBlock(qr));
  let mirror = other;
  let misses = 0;
  setInterval(async () => {
    const now = await probe();
    misses = now ? 0 : misses + 1;
    if (now?.phase) mirror = now;
    // Two misses in a row: a busy Frames can be slow to answer once
    else if (misses >= 2) {
      bye = () => [`   ${c.dim('○')} Frames stopped in its other window. Start frames.cmd again.`];
      quit();
    }
  }, 2000).unref();
  area = card((cols, rows) =>
    dashboard(
      {
        title: 'Frames is already running',
        busy: mirror.phase !== 'idle' || ['starting', 'indexing'].includes(mirror.ai?.state),
        local: appUrl(),
        phone: ips[0] && `http://${ips[0]}:${PORT}`,
        code: LAN && code && showKey(code),
        lanOff: LAN ? 'no network address found' : 'off (started with --local)',
        root: mirror.dir,
        status: mirror,
        totals: `${n(mirror.count)} photos and videos`,
        qr: showQr ? qr : null,
        keys: [
          ['O', 'open'],
          ['Q', 'QR code'],
          ['', 'any other key closes this window'],
        ],
      },
      cols,
      rows,
    ),
  );
  handle((s, k) => (k.name === 'o' ? open(appUrl()) : k.name === 'q' ? qrKey(qr, () => (showQr = !showQr)) : quit()));
  return new Promise(() => {});
}

for (;;) {
  try {
    await install({ folderStep: !isDir(savedRoot) });
    break;
  } catch (e) {
    const online = /download|internet|connect/i.test(e.message) ? 'Check your internet connection. ' : '';
    console.error(
      [
        '',
        rule(`${c.red('×')} Setup stopped${e.step ? ` at ${e.step}` : ''}`),
        ...e.message.split('\n').map((l) => `   ${l.trim()}`),
        `   ${c.dim(`${online}Finished steps are kept.`)}`,
      ].join('\n'),
    );
    if (!interactive) process.exit(1);
    progress('setup stopped', 2, 100);
    if ((await key(`\n   ${c.bold('R')} try again   ${c.dim('any other key closes')}`)) !== 'r') quit();
  }
}
const MAIN_JS = path.join(JS, 'memories-main.js');
if (!fs.existsSync(path.join(GALLERY_BUILD, 'index.html')) && !fs.existsSync(MAIN_JS)) {
  console.error('The web interface is not built yet. Run: node standalone/build-gallery.mjs');
  process.exit(1);
}

/** The end of a typed path that fits in max columns. */
function tail(s, max) {
  if (width(s) <= max) return s;
  const chars = [...s];
  while (width(chars.join('')) > max - 1) chars.shift();
  return `…${chars.join('')}`;
}
/** The user's Pictures folders; the registry follows OneDrive folder backup and moved or renamed folders. */
async function pictureFolders() {
  const folders = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders';
  const reg =
    process.platform === 'win32' &&
    (await new Promise((r) =>
      execFile('reg', ['query', folders, '/v', 'My Pictures'], { windowsHide: true }, (e, out) =>
        r(
          /REG_(?:EXPAND_)?SZ\s+(.+)/
            .exec(out ?? '')?.[1]
            .trim()
            .replace(/%([^%]+)%/g, (m, v) => process.env[v] ?? m),
        ),
      ),
    ));
  const dirs = [reg, path.join(os.homedir(), 'Pictures')].filter(isDir).map((d) => path.resolve(d));
  return dirs.filter((d, i) => dirs.findIndex((x) => samePath(x, d)) === i);
}
/** Photos and videos under dir, counted into `count` as they are found. */
async function countMedia(dir, count, signal) {
  const list = await fsp.readdir(dir, { withFileTypes: true }).catch(() => []);
  await Promise.all(
    list.map((e) => {
      if (signal.aborted || e.name.startsWith('.')) return;
      if (e.isDirectory()) return countMedia(path.join(dir, e.name), count, signal);
      const mime = mimeOf(e.name);
      if (mime) count[mime.startsWith('video/') ? 'videos' : 'photos']++;
    }),
  );
}
// The Windows folder dialog, on top of the console (TopMost owner); UTF-8 output keeps names like 'Fotos Müller\照片'
const PICK = (start) =>
  `[Console]::OutputEncoding = [Text.Encoding]::UTF8; Add-Type -AssemblyName System.Windows.Forms; $d = New-Object Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Choose your photo folder'; SelectedPath = '${start.replace(/['‘’‚‛]/g, '$&$&')}' }; if ($d.ShowDialog((New-Object Windows.Forms.Form -Property @{ TopMost = $true })) -eq 'OK') { $d.SelectedPath }`;

/** The photo folder: the saved one, or a card that asks (Pictures folders, Browse…, a typed or dragged-in path). */
async function askRoot() {
  if (isDir(savedRoot)) return path.resolve(savedRoot);
  if (!interactive) {
    if (savedRoot) console.error(`Not a folder: ${savedRoot}`);
    console.error('No photo folder yet. Start Frames with: frames.cmd --dir "D:\\Photos"');
    process.exit(1);
  }
  progress('choose your photo folder');
  const picks = await pictureFolders();
  const abort = new AbortController();
  const rows = picks.map((d) => {
    const count = { photos: 0, videos: 0, done: false };
    void countMedia(d, count, abort.signal).then(() => (count.done = true));
    return [d, count];
  });
  if (process.platform === 'win32') rows.push(['Browse…']);
  let typed = '';
  let note = wanted ? c.red(`× Not a folder: ${wanted}`) : '';
  let picking = false;
  let checking = false;
  return new Promise((done) => {
    const finish = (dir) => {
      if (!area) return;
      abort.abort();
      clearInterval(wait);
      handle(() => {});
      area.stop([`   ${c.green('√')} Photo folder: ${path.resolve(dir)}`]);
      area = null;
      done(path.resolve(dir));
    };
    // The saved folder on an unplugged drive: carry on once it is back (async: a dead network share can't block)
    const wait =
      !wanted &&
      saved &&
      setInterval(() => {
        if (checking) return;
        checking = true;
        void fsp
          .stat(saved)
          .then(
            (s) => s.isDirectory(),
            () => false,
          )
          .then((back) => ((checking = false), back && finish(saved)));
      }, 1000);
    const browse = () => {
      if (picking) return;
      picking = true;
      execFile(
        'powershell.exe',
        ['-STA', ...powershell(PICK(picks[0] ?? os.homedir()))],
        { windowsHide: true },
        (e, out) => {
          picking = false;
          reraw();
          if (isDir(out?.trim())) finish(out.trim());
          else if (e) note = c.red('× The folder window did not open; type or drag in the folder instead.');
        },
      );
    };
    area = card((w) => [
      `   Which folder holds your photos? ${c.dim('Frames only reads it; nothing is uploaded.')}`,
      ...(wait
        ? [
            '',
            `   ${c.yellow('!')} ${saved} isn't here (drive unplugged, or the folder moved).`,
            `   ${spin()} Waiting for it: plug the drive in and Frames continues by itself.`,
          ]
        : []),
      ...(note ? ['', `   ${note}`] : []),
      '',
      ...rows.map(
        ([d, count], i) =>
          `   ${c.bold(c.cyan(i + 1))}  ${d.padEnd(32)} ${
            count
              ? `${count.done ? '' : `${spin()} `}${n(count.photos)} photos · ${n(count.videos)} videos`
              : c.dim(picking ? 'opening a Windows folder window…' : 'choose a folder in a Windows window')
          }`,
      ),
      ...(rows.length ? [''] : []),
      c.dim('   Or drag a folder into this window, or type its path, then press Enter:'),
      `   ${c.pink('›')} ${tail(typed, w - 9)}${c.dim('▌')}`,
      '',
      c.dim(`   ${rows.length ? `1-${rows.length} choose · ` : ''}Enter use the typed path · Esc clear · Ctrl+C quit`),
    ]);
    // One listener for every key: a dragged-in path arrives as a burst of keypresses
    handle((s, k) => {
      const pick = !typed && rows[Number(s) - 1];
      if (k.name === 'return') {
        // A dragged-in folder can arrive quoted, or as PowerShell's & '...'
        const dir = typed
          .trim()
          .replace(/^&\s*/, '')
          .replace(/^["']|["']$/g, '');
        if (isDir(dir)) return finish(dir);
        note = c.red(`× Not a folder: ${dir || '(empty)'}`);
      } else if (k.name === 'backspace') typed = [...typed].slice(0, -1).join('');
      else if (k.name === 'escape') typed = '';
      else if (pick) return pick[1] ? finish(pick[0]) : (browse(), area.paint());
      else if (s && !k.ctrl && !k.meta && s >= ' ') typed += s;
      area.paint();
    });
  });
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
// In a console these are in ? help
if (!interactive) for (const line of describe(resources())) console.log(`   ${c.dim(line)}`);
ctx.db = openDb(path.join(DATA, 'frames.db'));
const KEY = pairKey(ctx.db);
ctx.lib = new Library(ctx);
ctx.abs = (rel) => ctx.lib.abs(rel);
ctx.previews = new Previews({ dir: path.join(DATA, 'previews'), ff: ctx.ff, et: ctx.et });
ctx.indexer = new Indexer(ctx);

/** Most of a sample of the indexed files are in the new folder, same size: the same library, moved or renamed. */
function sameLibrary() {
  const sample = ctx.db.q('SELECT path, size FROM nodes WHERE dir = 0 ORDER BY random() LIMIT 50').all();
  const here = sample.filter((f) => {
    try {
      return fs.statSync(ctx.abs(f.path)).size === f.size;
    } catch {
      return false;
    }
  });
  return sample.length > 0 && here.length >= sample.length * 0.8;
}
/** Before a switch empties albums, tags or favorites (a typo, a drive back under another letter), ask. */
async function confirmSwitch(prev) {
  if (!prev || !interactive) return;
  const l = ctx.db
    .q(
      `SELECT (SELECT count(DISTINCT album) FROM album_files) AS albums, (SELECT count(DISTINCT tag) FROM tag_files) AS tags,
        (SELECT count(*) FROM nodes WHERE favorite = 1) AS favorites`,
    )
    .get();
  const lost = Object.entries(l)
    .filter(([, k]) => k)
    .map(([what, k]) => `${n(k)} ${what}`);
  if (!lost.length) return;
  console.log(`   ${c.yellow('!')} Switching from ${prev} to ${ctx.root}`);
  console.log(`     empties ${lost.join(', ').replace(/, (?!.*, )/, ' and ')} (your photos are not touched).`);
  if ((await key(`   Switch anyway?  ${c.bold('Y')} yes   ${c.bold('N')} no, keep ${prev}`)) === 'y') return;
  console.log(`   Nothing changed; Frames still uses ${prev}.`);
  process.exit(0);
}
// Another library folder than last time starts a fresh index, unless it is the same library under another
// spelling, letter case or drive letter. The Bin lives in data\ and stays.
const prev = ctx.db.getKv('root', '');
if (!ctx.lib.samePath(prev, ctx.root)) {
  if (!sameLibrary()) {
    await confirmSwitch(prev);
    ctx.db.exec('DELETE FROM nodes');
    fs.rmSync(path.join(DATA, 'previews'), { recursive: true, force: true });
  }
  ctx.db.setKv('root', ctx.root);
}
fs.writeFileSync(CONFIG, JSON.stringify({ dir: ctx.root }, null, 2));
await ctx.lib.migrateLegacyFolders();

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
const appLink = appUrl();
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
    // Content-hashed names; never the fallback page, which can answer for a chunk that is gone
    'Cache-Control': !html && p.startsWith('/_app/immutable/') ? 'public, max-age=31536000, immutable' : 'no-cache',
    ...(html && { 'Set-Cookie': 'immich_is_authenticated=true; Path=/; SameSite=Lax' }),
  });
  if (req.method === 'HEAD') return res.end();
  pipeline(fs.createReadStream(file), res, () => {});
}

const shell = () => renderShell(ctx);
const ALLOWED_HOSTS = localHosts(PORT);

const QR = ips[0] ? qrLines(pairUrl(ips[0], PORT, KEY)) : null;
// Shown until a phone pairs; later starts begin with it folded away (Q shows it)
const view = { qr: !!QR && !ctx.db.getKv('paired') };
const devices = new Map();
/** One line per device on the network: connected, or refused (a wrong code, as against nothing arriving). */
function seen(req, ok) {
  const ip = req.socket.remoteAddress?.replace(/^::ffff:/, '') ?? '?';
  const d = devices.get(ip);
  // The first name sticks: the app's video player sends another User-Agent
  const name = d?.name ?? deviceName(req.headers['user-agent']);
  if (ok && !d?.ok) {
    console.log(`${name} connected (${ip})`);
    if (!ctx.db.getKv('paired')) ctx.db.setKv('paired', 1);
    view.qr = false;
  } else if (!ok && !d) console.warn(`Refused ${ip}: wrong or missing pairing code`);
  devices.set(ip, { ip, ok: ok || !!d?.ok, name, last: Date.now() });
}

async function handler(req, res) {
  // URL.parse never throws: a bad Host header or target gets an answer instead of crashing Frames
  const url = URL.parse(req.url, 'http://localhost');
  if (!url) return res.writeHead(400).end();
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
    if (!isLoopback(req.socket.remoteAddress)) seen(req, sameKey(keyOf(req), KEY));
    const no = refuse(req, KEY, ctx.token, ALLOWED_HOSTS);
    if (no) throw new HttpError(...no);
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
}

const t0 = Date.now();
/** 14m, 2h14m; <1m. */
const mins = (ms) => {
  const m = Math.floor(ms / 60_000);
  return m < 1 ? '<1m' : m < 60 ? `${m}m` : `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`;
};
let rate = { at: 0, done: 0, v: 0 };
let totals = { at: 0, n: -1, text: '' };
/** The running window's card, from the indexer and AI status. */
function model() {
  const s = ctx.indexer.status;
  const ai = s.ai ?? {};
  const now = Date.now();
  // Indexing speed: sampled at least 2 s apart, smoothed
  if (s.phase !== 'indexing') rate = { at: 0, done: 0, v: 0 };
  else if (!rate.at) rate = { at: now, done: s.done, v: 0 };
  else if (now - rate.at >= 2000) {
    const r = ((s.done - rate.done) * 1000) / (now - rate.at);
    rate = { at: now, done: s.done, v: rate.v ? 0.7 * rate.v + 0.3 * r : r };
  }
  // Photo and video totals: the split costs 100-150 ms at 100k items, so only when idle and the count changed
  if (s.phase === 'idle' && now - totals.at >= 10_000) {
    totals.at = now;
    const count = ctx.db.q('SELECT count(*) AS n FROM media').get().n;
    if (count !== totals.n) {
      const t = ctx.db
        .q('SELECT sum(isvideo = 0) AS photos, sum(isvideo = 1) AS videos FROM media WHERE livevideo = 0')
        .get();
      totals = { at: now, n: count, text: `${n(t.photos ?? 0)} photos · ${n(t.videos ?? 0)} videos` };
    }
  }
  const pct = s.total ? Math.round((s.done / s.total) * 100) : 0;
  if (s.phase === 'scanning') progress('scanning', 3);
  else if (s.phase === 'indexing') progress(`${pct}%`, 1, pct);
  else if (s.error) progress('scan stopped', 2, 100);
  else if (ai.state === 'indexing') progress(`AI ${aiDoing(ai)}`);
  else progress();
  const left = rate.v
    ? `${rate.v < 10 ? rate.v.toFixed(1) : Math.round(rate.v)}/s · ${elapsed(((s.total - s.done) / rate.v) * 1000)} left`
    : 'measuring speed…';
  return {
    title: 'Frames is running',
    busy: s.phase !== 'idle' || ai.state === 'starting' || ai.state === 'indexing',
    up: `up ${mins(now - t0)}`,
    local: appLink,
    phone: ips[0] && `http://${ips[0]}:${PORT}`,
    code: LAN && showKey(KEY),
    lanOff: LAN ? 'no network address found' : 'off (started with --local)',
    root: ctx.root,
    status: s,
    left: s.phase === 'indexing' && left,
    totals: totals.text,
    phones: [...devices.values()]
      .sort((a, b) => b.last - a.last)
      .slice(0, 2)
      .map((d) => {
        const ago = now - d.last < 60_000 ? 'now' : mins(now - d.last);
        return `${d.ok ? `${c.green('●')} ${d.name}` : c.red('×')} ${d.ip} ${c.dim(d.ok ? ago : 'refused')}`;
      }),
    qr: view.qr ? QR : null,
    keys: [
      ['O', 'open'],
      ['Q', 'QR code'],
      ['R', 'rescan'],
      ['F', 'photo folder'],
      ['?', 'help'],
      ['Ctrl+C', 'stop'],
    ],
  };
}

server.removeAllListeners('request').on('request', handler);
void ctx.indexer.scan();
if (interactive) {
  if (view.qr && !qrFits(QR, process.stdout.columns, process.stdout.rows - 1)) console.log(qrBlock(QR));
  bye = () => {
    const s = ctx.indexer.status;
    const ai = s.ai ?? {};
    return [
      rule(`${c.dim('○')} ${c.bold('Frames stopped')}`, `up ${mins(Date.now() - t0)}`),
      `   ${
        s.phase === 'indexing'
          ? `Indexing paused at ${n(s.done)} of ${n(s.total)}; it carries on next start.`
          : s.phase === 'scanning'
            ? 'The folder scan runs again the next time Frames starts.'
            : ai.state === 'indexing'
              ? `AI paused at ${n(ai.indexed)} photos; it carries on the next time Frames starts.`
              : `Library up to date${totals.text ? ` · ${totals.text}` : ''}.`
      }`,
    ];
  };
  area = card((cols, rows) => dashboard(model(), cols, rows));
  const actions = {
    o: () => open(appLink),
    q: () => qrKey(QR, () => (view.qr = !view.qr)),
    r: () => {
      console.log(
        ctx.indexer.status.phase === 'idle' ? `Rescanning ${ctx.root}` : 'A scan is running; another follows it.',
      );
      void ctx.indexer.scan();
    },
    f: () => open(ctx.root),
    '?': () => area.print(help(describe(resources()).flatMap((l) => wrap(l, 67))).join('\n')),
  };
  handle((s, k) => actions[k.name ?? s]?.());
} else {
  readyPanel({ title: 'Frames is running', local: appLink, ips, port: PORT, key: LAN && KEY, root: ctx.root });
  if (live && QR) console.log(qrBlock(QR));
}
if (!argv.includes('--no-open')) open(appLink);
