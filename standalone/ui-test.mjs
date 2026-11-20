// Self-check for the console card, the installer's live output and downloads: node standalone/ui-test.mjs
import assert from 'node:assert/strict';
import http from 'node:http';
import { stripVTControlCharacters } from 'node:util';
import { qrLines } from './lib/qr.mjs';
import { card, clip, dashboard, download, progress, qrFits, runLive, width } from './lib/ui.mjs';

const lines = [];
const log = console.log;
const capture = (s = '') => lines.push(String(s));
console.log = capture;
const child = (code, body) => runLive(process.execPath, ['-e', `${body}; process.exit(${code})`]);
// Colors off (a console runs this with them on), cursor movement kept
// eslint-disable-next-line no-control-regex
const plain = (s) => s.replace(/\x1b\[[0-9;]*m/g, '');
try {
  // The card: drawn once, then only its changed lines; logs scroll above it; nothing reaches the last column
  const writes = [];
  let rows = ['a', 'b', 'c'];
  const area = card(() => rows, { columns: 40, rows: 10, write: (s) => writes.push(plain(s)) });
  assert.match(writes.at(-1), /\x1b\[0Ja\nb\nc/);
  writes.length = 0;
  rows = ['a', 'B', 'c'];
  area.paint();
  assert.equal(writes.length, 1);
  assert.ok(writes[0].includes('\x1b[1A\rB\x1b[K\x1b[1B') && !/[ac]/.test(stripVTControlCharacters(writes[0])));
  writes.length = 0;
  area.paint();
  assert.equal(writes.length, 0, 'an unchanged card writes nothing');
  console.log('hello\nworld');
  area.paint();
  assert.match(writes.at(-1), /\r\x1b\[2A\x1b\[0J {3}\d\d:\d\d · hello\n {11}world\na\nB\nc/);
  rows = [`${'x'.repeat(30)}照片${'y'.repeat(20)}`];
  area.paint();
  assert.ok(width(writes.at(-1).replace(/^.*\x1b\[0J/s, '')) <= 39, writes.at(-1));
  area.stop(['bye']);
  assert.equal(console.log, capture);
  assert.ok(writes.at(-1).includes('\x1b[?25h'));
  assert.equal(width(clip('\x1b[1mab照片cd\x1b[0m', 4)), 4);

  // Every dashboard row fits its window, worst cases included; the QR code goes beside the info from about 95x26
  const qr = qrLines('http://192.168.100.200:7310/pair?key=K7QFM2XA9P3B');
  const model = {
    title: 'Frames is running',
    busy: true,
    up: 'up 2h14m',
    local: 'http://localhost:7310/',
    phone: 'http://192.168.100.200:7310',
    code: 'K7QF-M2XA-9P3B',
    root: 'D:\\Photos',
    left: '1,234/s · 12m34s left',
    totals: '123,456 photos · 12,345 videos',
    phones: ['● Android 192.168.100.200 now', '× 192.168.100.201 refused'],
    qr,
    keys: [
      ['O', 'open'],
      ['Q', 'QR code'],
      ['R', 'rescan'],
      ['F', 'photo folder'],
      ['?', 'help'],
      ['Ctrl+C', 'stop'],
    ],
  };
  for (const status of [
    { phase: 'scanning', found: 123456, ai: { state: 'starting' } },
    {
      phase: 'indexing',
      done: 12345,
      total: 123456,
      ai: { state: 'indexing', stage: 'objects', indexed: 99999, faces: 99999 },
    },
    { phase: 'idle', error: '', ai: { state: 'ready', people: 38 } },
    null,
  ])
    for (const [cols, h] of [
      [80, 23],
      [100, 29],
      [120, 29],
    ])
      for (const l of dashboard({ ...model, status }, cols, h)) assert.ok(width(l) <= cols - 1, `${cols}: ${l}`);
  assert.ok(!qrFits(qr, 80, 23) && qrFits(qr, 100, 29));

  // Window title and taskbar progress only in a console
  if (!process.stdout.isTTY) {
    const title = process.title;
    progress('x', 1, 50);
    assert.equal(process.title, title);
  }

  // A UTF-8 character split across two output chunks stays whole, and its done line stays on screen
  lines.length = 0;
  await runLive(process.execPath, [
    '-e',
    "const b = Buffer.from('   \\u221a ok (Jos\\u00e9)\\n'); process.stdout.write(b.subarray(0, 4)); setTimeout(() => process.stdout.write(b.subarray(4)), 50)",
  ]);
  assert.ok(
    lines.some((l) => stripVTControlCharacters(l).includes('√ ok (José)')),
    lines.join('\n'),
  );

  // A slow download reports its end once
  lines.length = 0;
  const slow = http.createServer((req, res) => {
    res.writeHead(200, { 'Content-Length': 5000 });
    let i = 0;
    const t = setInterval(() => (res.write(Buffer.alloc(1000)), ++i === 5 && (clearInterval(t), res.end())), 200);
  });
  await new Promise((r) => slow.listen(0, '127.0.0.1', r));
  await download(`http://127.0.0.1:${slow.address().port}/s.zip`, 's.zip');
  slow.close();
  assert.equal(
    lines.filter((l) => /^Progress 5000 of 5000$|√ s\.zip/.test(stripVTControlCharacters(l))).length,
    1,
    lines.join('\n'),
  );

  // pip-style download progress ends in a "done" line naming the file and its size
  lines.length = 0;
  await child(
    0,
    `console.log('Downloading torch-2.9.whl (2.0 MB)'); for (const n of [0, 1048576, 2097152]) console.log('Progress ' + n + ' of 2097152')`,
  );
  assert.ok(
    lines.some((l) => l.includes('√') && l.includes('torch-2.9.whl') && l.includes('2.0 MB')),
    lines.join('\n'),
  );

  // A failing step rejects with its one-line error; no raw progress lines or stack traces are shown
  lines.length = 0;
  await assert.rejects(
    child(
      1,
      `console.log('Progress 1 of 9'); console.error('Error: Could not download ffmpeg: the server did not answer')`,
    ),
    /^Error: Could not download ffmpeg: the server did not answer$/,
  );
  assert.ok(!lines.some((l) => l.includes('Progress')), lines.join('\n'));

  // A connection that drops mid-file is retried and the file arrives whole
  let hits = 0;
  const body = Buffer.alloc(100_000, 7);
  const server = http.createServer((req, res) => {
    res.writeHead(200, { 'Content-Length': body.length });
    if (++hits === 1) return res.write(body.subarray(0, 1000), () => req.socket.destroy());
    res.end(body);
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const got = await download(`http://127.0.0.1:${server.address().port}/f.zip`, 'f.zip');
  server.close();
  assert.equal(hits, 2);
  assert.ok(got.equals(body));
  assert.ok(
    lines.some((l) => /f\.zip: .*retrying in 5s \(try 2 of 4\)/.test(l)),
    lines.join('\n'),
  );

  // Big files come over parallel byte ranges; a part that drops is fetched again, the file arrives whole
  const big = Buffer.alloc(20 * 1024 * 1024);
  for (let i = 0; i < big.length; i += 4) big.writeUInt32LE(i, i);
  const ranges = [];
  let dropped = false;
  const rs = http.createServer((req, res) => {
    const m = /bytes=(\d+)-(\d+)/.exec(req.headers.range ?? '');
    if (!m) return res.writeHead(200, { 'Content-Length': big.length, 'Accept-Ranges': 'bytes' }).end(big);
    const part = big.subarray(+m[1], +m[2] + 1);
    ranges.push(m[1]);
    res.writeHead(206, { 'Content-Length': part.length, 'Accept-Ranges': 'bytes' });
    if (+m[1] > 0 && !dropped) return ((dropped = true), res.write(part.subarray(0, 1000), () => req.socket.destroy()));
    res.end(part);
  });
  await new Promise((r) => rs.listen(0, '127.0.0.1', r));
  const gotBig = await download(`http://127.0.0.1:${rs.address().port}/big.zip`, 'big.zip');
  rs.close();
  assert.equal(new Set(ranges).size, 8);
  assert.equal(ranges.length, 9);
  assert.ok(gotBig.equals(big));
} finally {
  console.log = log;
}
console.log('ok');
