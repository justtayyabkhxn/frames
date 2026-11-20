import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { openDb } from './lib/db.mjs';
import { Indexer, isMedia } from './lib/indexer.mjs';
import { Library, moveFs } from './lib/library.mjs';
import { previewKey, Previews } from './lib/previews.mjs';
import { dims, parseRange, takenFrom } from './util.mjs';

assert.equal(takenFrom({ DateTimeOriginal: '2019:07:14 10:20:00' }, 0), '2019-07-14T10:20:00');
assert.equal(
  takenFrom({ DateTimeOriginal: '0000:00:00 00:00:00', CreateDate: '2023:03:04 12:00:00+05:30' }, 0),
  '2023-03-04T12:00:00',
);
assert.match(takenFrom({}, Date.UTC(2020, 0, 1)), /^20(19-12-31|20-01-01)T/);
// An impossible date (month 13, second 60) falls through to the next tag instead of stopping the scan
assert.equal(
  takenFrom({ DateTimeOriginal: '2019:13:01 10:00:60', CreateDate: '2018:05:06 07:08:09' }, 0),
  '2018-05-06T07:08:09',
);

assert.deepEqual(dims({ ImageWidth: 1600, ImageHeight: 900, Orientation: 6 }), [900, 1600]);
assert.deepEqual(dims({ ImageWidth: 640, ImageHeight: 360, Rotation: 90 }), [360, 640]);
assert.deepEqual(dims({}), [1, 1]);

assert.equal(parseRange(undefined, 100), null);
assert.deepEqual(parseRange('bytes=0-', 100), { start: 0, end: 99 });
assert.deepEqual(parseRange('bytes=10-20', 100), { start: 10, end: 20 });
assert.deepEqual(parseRange('bytes=90-500', 100), { start: 90, end: 99 });
assert.deepEqual(parseRange('bytes=-30', 100), { start: 70, end: 99 });
assert.deepEqual(parseRange('bytes=-300', 100), { start: 0, end: 99 });
assert.equal(parseRange('bytes=100-', 100), false);
assert.equal(parseRange('bytes=20-10', 100), false);

// .mts is also a TypeScript module: only MPEG-TS content is media
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-test-'));
const write = (name, buf) => (fs.writeFileSync(path.join(tmp, name), buf), path.join(tmp, name));
const ts = (packet, lead = 0) => {
  const buf = Buffer.alloc(packet * 3);
  for (let i = lead; i < buf.length; i += packet) buf[i] = 0x47;
  return buf;
};
assert.equal(isMedia(write('index.d.mts', 'export declare const x: number;\n'.repeat(20))), false);
assert.equal(isMedia(write('clip.mts', ts(192, 4))), true);
assert.equal(isMedia(write('clip.m2ts', ts(188))), true);
assert.equal(isMedia(write('photo.jpg', 'x')), true);
assert.equal(isMedia(write('notes.txt', 'x')), false);

// The scan skips Frames' own data folder (thumbnails) when it sits inside the library, and NAS/Windows housekeeping
fs.mkdirSync(path.join(tmp, 'data', 'previews'), { recursive: true });
write('data/previews/1-base.jpg', 'x');
fs.mkdirSync(path.join(tmp, '@eaDir', 'photo.jpg'), { recursive: true });
write('@eaDir/photo.jpg/SYNOPHOTO_THUMB_XL.jpg', 'x');
fs.mkdirSync(path.join(tmp, '$RECYCLE.BIN'));
write('$RECYCLE.BIN/$RAB12.jpg', 'x');
const walked = [];
for await (const e of new Indexer({ root: tmp, dataDir: path.join(tmp, 'data') }).walk(tmp, '')) walked.push(e.rel);
assert.ok(walked.includes('photo.jpg'));
assert.deepEqual(
  walked.filter((r) => /^(data|@eaDir|\$RECYCLE)/.test(r)),
  [],
);

// Across drives, a delete that stops part way (a file held open) puts the folder back whole and leaves no copy
fs.mkdirSync(path.join(tmp, 'Trip'));
for (const f of ['a.jpg', 'b.jpg']) write(`Trip/${f}`, f);
const { renameSync } = fs;
const { rm } = fs.promises;
fs.renameSync = () => {
  throw Object.assign(new Error('cross-device'), { code: 'EXDEV' });
};
fs.promises.rm = async (p, o) => {
  if (p !== path.join(tmp, 'Trip')) return rm(p, o);
  await rm(path.join(p, 'a.jpg'));
  throw Object.assign(new Error('b.jpg is open'), { code: 'EBUSY' });
};
await assert.rejects(moveFs(path.join(tmp, 'Trip'), path.join(tmp, 'bin-Trip')), /open/);
fs.renameSync = renameSync;
fs.promises.rm = rm;
assert.deepEqual(fs.readdirSync(path.join(tmp, 'Trip')).sort(), ['a.jpg', 'b.jpg']);
assert.ok(!fs.existsSync(path.join(tmp, 'bin-Trip')));

// A file that can't be decoded is not run through ffmpeg again on every request, until it is re-indexed
let runs = 0;
const pv = new Previews({ dir: path.join(tmp, 'pv'), ff: { input: () => [], run: async () => (runs++, { code: 1 }) } });
assert.equal(await pv.get(7, 'x.mp4', true, 256, 256, true), null);
const tried = runs;
assert.equal(await pv.get(7, 'x.mp4', true, 512, 512, false), null);
assert.equal(runs, tried);
pv.remove(7);
await pv.get(7, 'x.mp4', true, 256, 256, true);
assert.ok(runs > tried);

// An exiftool that can't run (missing, quarantined) is an error, not a library indexed without metadata
const noEt = new Indexer({ et: path.join(tmp, 'Frames - copy', 'exiftool.exe') });
await assert.rejects(noEt.readMeta([path.join(tmp, 'photo.jpg')]), /^Error: exiftool: /);
fs.rmSync(tmp, { recursive: true, force: true });

// A scan, with the library changing under it
{
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-scan-'));
  const ctx = { db: openDb(':memory:'), root, dataDir: fs.mkdtempSync(path.join(os.tmpdir(), 'frames-data-')) };
  const put = (rel) => {
    fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
    fs.writeFileSync(path.join(root, rel), rel);
  };
  const idOf = (rel) => ctx.db.q('SELECT id FROM nodes WHERE path = ?').get(rel)?.id;
  const indexed = (rel) => !!ctx.db.q('SELECT 1 FROM media m JOIN nodes n ON n.id = m.id WHERE path = ?').get(rel);
  const lib = (ctx.lib = new Library(ctx));
  ctx.abs = (rel) => lib.abs(rel);
  ctx.previews = { remove() {}, generate: async () => {} };
  const ix = (ctx.indexer = new Indexer(ctx));
  const unreadable = new Set(['a/locked.jpg']);
  let bye = true;
  ix.readMeta = async (paths) => {
    if (bye) {
      bye = false;
      await lib.trash(idOf('a/bye.jpg')); // while exiftool reads its batch
    }
    const read = paths.filter((p) => !unreadable.has(path.relative(root, p).replace(/\\/g, '/')));
    return new Map(read.map((p) => [path.resolve(p), {}]));
  };
  for (const rel of ['a/x.jpg', 'a/locked.jpg', 'a/bye.jpg', 'c/w.jpg', 't/m.jpg', 'gone.jpg']) put(rel);
  await ix.scan();
  // The trashed file is skipped and the rest indexed; the one exiftool could not read gets no media row (retried)
  assert.deepEqual([ix.status.error, ix.status.done, ix.status.total], ['', 6, 6]);
  assert.deepEqual(['a/x.jpg', 'a/locked.jpg', 'a/bye.jpg'].map(indexed), [true, false, false]);

  // A Bin entry whose old place holds a stale node by now (added again, then deleted in Explorer)
  const binned = await lib.trash(idOf('c/w.jpg'));
  put('c/w.jpg');
  await ix.indexPath('c/w.jpg');
  fs.rmSync(path.join(root, 'c/w.jpg'));
  fs.rmSync(path.join(root, 'gone.jpg'));
  ctx.db.exec("INSERT INTO albums (id, name, created, updated) VALUES (1, 'Trip', 0, 0)");
  const m = idOf('t/m.jpg');
  ctx.db.q('INSERT INTO album_files (album, fileid, added) VALUES (1, ?, 0)').run(m);
  unreadable.clear();
  // During the walk: t/m.jpg moves to the (already listed) root before t/ is walked; once every folder was walked,
  // the Bin entry is restored (onto the stale node, which the scan must keep), a photo is copied in and a rescan
  // is asked for
  const walk = Indexer.prototype.walk;
  let once = true;
  let restored;
  ix.walk = async function* (abs, rel) {
    if (rel === 't') await lib.move(m, 'm.jpg');
    yield* walk.call(this, abs, rel);
    if (rel !== '' || !once) return;
    once = false;
    restored = await lib.restore(binned);
    put('n/new.jpg');
    void ix.scan();
  };
  await ix.scan();
  const inAlbum = () => ctx.db.q('SELECT path FROM nodes n JOIN album_files a ON a.fileid = n.id').get()?.path;
  assert.ok(indexed('c/w.jpg') && indexed('a/locked.jpg') && indexed('n/new.jpg'));
  assert.equal(inAlbum(), 'm.jpg');
  assert.equal(idOf('gone.jpg'), undefined);
  assert.equal(idOf('c/w.jpg'), restored);

  // Restored while exiftool can't run: back in its album all the same (the next scan indexes it)
  const tm = await lib.trash(m);
  ix.readMeta = async () => {
    throw new Error('exiftool: spawn ENOENT');
  };
  assert.equal(await lib.restore(tm), m);
  assert.equal(inAlbum(), 'm.jpg');
  fs.rmSync(root, { recursive: true, force: true });
  fs.rmSync(ctx.dataDir, { recursive: true, force: true });
}

// Preview tiers; the viewer asks for x = y = -1, meaning the largest screen preview
assert.equal(previewKey(256, 256, true), 's256');
assert.equal(previewKey(511, 300, false), 'f512');
assert.equal(previewKey(1921, 1201, false), 'f2048');
assert.equal(previewKey(9999, 9999, false), 'f4096');
assert.equal(previewKey(-1, -1, false), 'f2048');

console.log('ok');
