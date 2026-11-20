// Checks for phone access (QR encoding, LAN addresses, pairing code) and the HTTP front door.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { newest } from './install.mjs';
import {
  deviceName,
  isLoopback,
  keyOf,
  lanAddresses,
  localHosts,
  normalizeKey,
  pairKey,
  refuse,
  sameKey,
  showKey,
} from './lib/lan.mjs';
import { qrEncode, qrLines } from './lib/qr.mjs';

// Sizes per version (21 + 4 per version); finder pattern corners are dark
for (const [len, size] of [
  [10, 21],
  [40, 29],
  [60, 33],
  [100, 41],
]) {
  const m = qrEncode('x'.repeat(len));
  assert.equal(m.length, size, `length ${len}`);
  assert.ok(m[0][0] && m[0][size - 1] && m[size - 1][0] && !m[1][1]);
}
assert.throws(() => qrEncode('x'.repeat(300)));
assert.equal(qrLines('http://192.168.1.2:7310/pair?key=ABCD').length, Math.ceil((29 + 4) / 2));

assert.deepEqual(
  lanAddresses({
    'vEthernet (WSL)': [{ family: 'IPv4', address: '172.20.0.1', internal: false }],
    'Loopback Pseudo-Interface 1': [{ family: 'IPv4', address: '127.0.0.1', internal: true }],
    Ethernet: [{ family: 'IPv4', address: '169.254.3.4', internal: false }],
    Tailscale: [{ family: 'IPv4', address: '100.64.1.2', internal: false }],
    'Wi-Fi': [
      { family: 'IPv6', address: 'fe80::1', internal: false },
      { family: 'IPv4', address: '192.168.1.23', internal: false },
    ],
  }),
  ['192.168.1.23', '100.64.1.2'],
);
// A Hyper-V external switch carries the PC's own address on a vEthernet adapter: used when nothing else has one
assert.deepEqual(
  lanAddresses({
    'vEthernet (External)': [{ family: 'IPv4', address: '192.168.1.5', internal: false }],
    'vEthernet (WSL)': [{ family: 'IPv4', address: '172.20.0.1', internal: false }],
    'vEthernet (Default Switch)': [{ family: 'IPv4', address: '172.30.0.1', internal: false }],
  }),
  ['192.168.1.5'],
);
assert.ok(isLoopback('127.0.0.1') && isLoopback('::1') && isLoopback('::ffff:127.0.0.1'));
assert.ok(!isLoopback('192.168.1.5') && !isLoopback('::ffff:10.0.0.2'));

const kv = new Map();
const db = { getKv: (k) => kv.get(k), setKv: (k, v) => kv.set(k, v) };
const key = pairKey(db);
assert.match(key, /^[A-Z2-9]{12}$/);
assert.equal(pairKey(db), key, 'kept once made');
assert.equal(showKey('ABCDEFGHJKMN'), 'ABCD-EFGH-JKMN');
assert.equal(normalizeKey(' abcd-efgh-jkmn '), 'ABCDEFGHJKMN');
assert.ok(sameKey(showKey(key).toLowerCase(), key));
assert.ok(!sameKey('WRONG', key) && !sameKey(undefined, key) && !sameKey(key.slice(1) + 'A', key));
assert.equal(keyOf({ headers: { 'x-api-key': 'a' } }), 'a');
assert.equal(keyOf({ headers: { authorization: 'Bearer b' } }), 'b');
assert.equal(keyOf({ headers: { cookie: 'x=1; frames_key=c; y=2' } }), 'c');

// Who may do what: this PC by localhost name only, other devices with the code; other sites may only link here
const req = (method, remote, headers) => ({ method, socket: { remoteAddress: remote }, headers });
const at = (h) => refuse(h, key, 'tok', localHosts(7310))?.[0] ?? 200;
const pc = { host: 'localhost:7310' };
const phone = { host: '192.168.1.23:7310', cookie: `frames_key=${key}` };
assert.equal(at(req('GET', '127.0.0.1', pc)), 200);
assert.equal(at(req('GET', '127.0.0.1', { host: 'a b' })), 403);
assert.equal(at(req('GET', '127.0.0.1', { host: 'evil.test:7310' })), 403);
assert.equal(at(req('GET', '192.168.1.40', { host: phone.host })), 401);
assert.equal(at(req('GET', '::ffff:192.168.1.40', phone)), 200);
assert.equal(
  at(req('POST', '192.168.1.40', { ...phone, origin: 'http://192.168.1.23:7310' })),
  200,
  'phone browser writes',
);
assert.equal(at(req('POST', '192.168.1.40', { ...phone, origin: 'http://192.168.1.23:8080' })), 403);
assert.equal(at(req('POST', '192.168.1.40', { host: phone.host, 'x-api-key': showKey(key) })), 200, 'Frames app');
assert.equal(at(req('POST', '127.0.0.1', { ...pc, 'sec-fetch-site': 'same-origin' })), 200);
assert.equal(at(req('POST', '127.0.0.1', { ...pc, origin: 'http://evil.test' })), 403);
assert.equal(at(req('POST', '127.0.0.1', { ...pc, requesttoken: 'tok' })), 200);
assert.equal(at(req('GET', '127.0.0.1', { ...pc, 'sec-fetch-site': 'cross-site', 'sec-fetch-dest': 'image' })), 403);
assert.equal(at(req('GET', '127.0.0.1', { ...pc, 'sec-fetch-site': 'same-site', 'sec-fetch-dest': 'iframe' })), 403);
assert.equal(at(req('GET', '127.0.0.1', { ...pc, 'sec-fetch-site': 'cross-site', 'sec-fetch-dest': 'document' })), 200);
assert.ok(localHosts(80).has('localhost') && localHosts(80).has('[::1]:80') && !localHosts(7310).has('localhost'));

// Device names are fixed words, whatever the User-Agent says
for (const [ua, name] of [
  [
    'Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
    'Android',
  ],
  [
    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 Version/17.5 Mobile/15E148 Safari/604.1',
    'iPhone',
  ],
  ['Dart/3.5 (dart:io)', 'Frames app'],
  ['Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36 Edg/131.0', 'Windows'],
  ['Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/17.5 Safari/605.1.15', 'Mac'],
  ['\x1b[2J\x1b]0;pwned\x07', 'device'],
  [undefined, 'device'],
])
  assert.equal(deviceName(ua), name);

// The web interface is rebuilt when a source is newer than the build; build outputs don't count
const tree = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-tree-'));
const put = (f, t) => (
  fs.mkdirSync(path.dirname(f), { recursive: true }),
  fs.writeFileSync(f, ''),
  fs.utimesSync(f, t, t)
);
put(path.join(tree, 'web/build/index.html'), 2000);
put(path.join(tree, 'web/src/app.ts'), 1000);
put(path.join(tree, 'node_modules/x.js'), 3000);
assert.equal(newest(tree), 1000 * 1000, 'up to date');
put(path.join(tree, 'web/src/app.ts'), 2500);
assert.equal(newest(tree), 2500 * 1000, 'stale build');
fs.rmSync(tree, { recursive: true });

// The front door, live: server.mjs piped on a scratch library, setup skipped, AI engine kept off
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-lan-'));
const DATA = path.join(tmp, 'data');
const CONFIG = path.join(DATA, 'config.json');
const lib = path.join(tmp, 'Photos');
for (const f of ['a.jpg', 'b.jpg', 'Trip/c.jpg']) put(path.join(lib, f), 1000);
const PORT = await new Promise((r) => {
  const s = net.createServer().listen(0, '127.0.0.1', () => {
    const { port } = s.address();
    s.close(() => r(port));
  });
});
const NOLENS = `data:text/javascript,${encodeURIComponent(`import { registerHooks } from 'node:module';
registerHooks({ load(url, context, next) {
  const r = next(url, context);
  return url.endsWith('/lib/ai-lens.mjs') ? { ...r, source: String(r.source).replace('static available() {', '$&return false;') } : r;
} });`)}`;
const start = (dir) => {
  const p = spawn(
    process.execPath,
    [
      '--no-warnings',
      '--import',
      NOLENS,
      path.join(import.meta.dirname, 'server.mjs'),
      '--local',
      '--no-open',
      '--dir',
      dir,
    ],
    {
      env: { ...process.env, PORT: String(PORT), FRAMES_DATA: DATA, FRAMES_SKIP_SETUP: '1' },
      stdio: ['ignore', 'pipe', 'pipe'],
    },
  );
  p.out = '';
  p.stdout.on('data', (d) => (p.out += d));
  p.stderr.on('data', (d) => (p.out += d));
  p.exited = new Promise((r) => p.on('exit', r));
  return p;
};
const status = () =>
  fetch(`http://localhost:${PORT}/apps/memories/api/frames/status`).then(
    (r) => (r.ok ? r.json() : null),
    () => null,
  );
const idle = async (p) => {
  for (let i = 0; i < 600 && p.exitCode === null; i++) {
    if ((await status())?.phase === 'idle' && /up to date|Index ready|Frames is running/.test(p.out)) return;
    await new Promise((r) => setTimeout(r, 100));
  }
  assert.fail(`never idle:\n${p.out}`);
};
const stop = async (p) => (p.kill(), await p.exited);
const raw = (head) =>
  new Promise((r) => {
    const s = net.connect(PORT, '127.0.0.1', () => s.write(`${head}\r\nConnection: close\r\n\r\n`));
    let got = '';
    s.on('data', (d) => (got += d)).on('close', () => r(Number(got.split(' ')[1])));
  });
const nodes = () => {
  const db = new DatabaseSync(path.join(DATA, 'frames.db'));
  const rows = db.prepare('SELECT id, path FROM nodes ORDER BY id').all();
  const ids = rows.map((r) => r.id);
  const paths = rows.map((r) => r.path);
  const trash = db.prepare('SELECT count(*) AS n FROM trash').get().n;
  return { db, ids, paths, trash };
};

let p = start(lib);
await idle(p);
assert.equal(await raw('GET //[ HTTP/1.1\r\nHost: localhost'), 400);
assert.equal(await raw(`GET / HTTP/1.1\r\nHost: a b`), 403);
assert.ok(await status(), 'still up after bad requests');
// A second start answers from the running one and changes nothing
const config = fs.readFileSync(CONFIG, 'utf8');
const second = start(path.join(tmp, 'Other'));
assert.equal(await second.exited, 0, second.out);
assert.equal(fs.readFileSync(CONFIG, 'utf8'), config);
await stop(p);

const before = nodes();
assert.ok(before.ids.length >= 3);
before.db.exec("INSERT INTO trash (name, orig_path, file, deleted_at, size) VALUES ('x.jpg', 'x.jpg', 'x.jpg', 0, 1)");
before.db.close();
// The same library in another letter case keeps its index; a broken config.json is no crash
fs.writeFileSync(CONFIG, '﻿{');
if (process.platform === 'win32') {
  await idle((p = start(lib.toUpperCase())));
  await stop(p);
  const same = nodes();
  same.db.close();
  assert.deepEqual(same.ids, before.ids, 'letter case');
}
// Another library starts fresh; the Bin stays
const other = path.join(tmp, 'Other');
put(path.join(other, 'd.jpg'), 1000);
await idle((p = start(other)));
await stop(p);
const after = nodes();
after.db.close();
assert.ok(after.paths.includes('d.jpg') && !after.paths.includes('a.jpg'), 'fresh index');
assert.equal(after.trash, 1, 'Bin kept');
assert.equal(JSON.parse(fs.readFileSync(CONFIG, 'utf8')).dir, other);
fs.rmSync(tmp, { recursive: true, force: true });

console.log('lan-test ok');
