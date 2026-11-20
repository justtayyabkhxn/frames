// Self-check for map/places geometry and the Memories API: node standalone/map-test.mjs
import assert from 'node:assert/strict';
import cp from 'node:child_process';
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { registerApi } from './lib/api.mjs';
import { registerClusters } from './lib/clusters.mjs';
import { openDb } from './lib/db.mjs';
import { Router } from './lib/http.mjs';
import { createTiles, encodePng, projector, renderTile, tileBounds } from './lib/map-tiles.mjs';
import { bboxOf, centroid, containingIds, pointInRing, simplifyRing } from './lib/places-data.mjs';
import { exiftool, TOOLS } from './lib/tools.mjs';

// Square 0..10 (lat, lon) with a hole 4..6
const square = [0, 0, 0, 10, 10, 10, 10, 0];
const hole = [4, 4, 4, 6, 6, 6, 6, 4];
assert.ok(pointInRing(5, 5, square));
assert.ok(!pointInRing(11, 5, square));
assert.ok(!pointInRing(5, -1, square));

// Holes cancel by poly id; separate polys of the same place still count
const cands = [
  { osm_id: 1, poly: '1_0', type: 1, r: square },
  { osm_id: 1, poly: '1_0', type: -1, r: hole },
  { osm_id: 2, poly: '2_0', type: 1, r: hole },
];
const ids = (lat, lon) => containingIds(lat, lon, cands, (c) => c.r).sort();
assert.deepEqual(ids(5, 5), [2]);
assert.deepEqual(ids(2, 2), [1]);
assert.deepEqual(ids(20, 20), []);

assert.deepEqual(bboxOf(square), { minlat: 0, maxlat: 10, minlon: 0, maxlon: 10 });
assert.deepEqual(centroid(square), [5, 5]);
const dense = [0, 0, 0, 0.001, 0, 0.002, 0, 5, 5, 5, 5, 0];
assert.deepEqual(simplifyRing(dense, 0.01), [0, 0, 0, 5, 5, 5, 5, 0]);

// Mercator: tile 0/0/0 covers the world, centre at (0,0)
const p = projector(0, 0, 0);
assert.deepEqual(p(0, 0).map(Math.round), [128, 128]);
assert.equal(Math.round(p(0, 180)[0]), 256);
const b = tileBounds(1, 1, 0);
assert.equal(b.minlon, 0);
assert.ok(Math.abs(b.maxlat - 85.0511) < 1e-3 && Math.abs(b.minlat) < 1e-9);

// PNG round trip: valid signature, decodes to land in the middle and water at the corner
const png = renderTile(0, 0, 0, { land: [[-40, -40, -40, 40, 40, 40, 40, -40]] });
assert.deepEqual([...png.subarray(0, 8)], [137, 80, 78, 71, 13, 10, 26, 10]);
const idat = png.subarray(png.indexOf('IDAT') + 4, png.indexOf('IEND') - 8);
const raw = zlib.inflateSync(idat);
const pix = (x, y) => [...raw.subarray(y * 769 + 1 + x * 3, y * 769 + 4 + x * 3)];
assert.deepEqual(pix(128, 128), [242, 239, 233]);
assert.deepEqual(pix(2, 2), [170, 211, 223]);
assert.equal(encodePng(1, 1, new Uint8Array(3)).length > 40, true);

// Tile service: renders without data (not cached), detects offline once, then waits before rechecking
const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-map-'));
let calls = 0;
globalThis.fetch = async () => (calls++, Promise.reject(new Error('offline')));
const tiles = createTiles({ dataDir }, { ready: () => false });
const t1 = tiles.get(1, 0, 0);
assert.equal(t1.maxAge, 60);
assert.deepEqual([...t1.buf.subarray(1, 4)], [80, 78, 71]);
assert.equal(tiles.isOnline(), true); // optimistic until the probe answers
await new Promise((r) => setTimeout(r, 10));
assert.equal(tiles.isOnline(), false);
assert.equal(calls, 1);
fs.rmSync(dataDir, { recursive: true });

// Memories API on a scratch library
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-api-'));
const db = openDb(':memory:');
const lib = {
  nodeByPath: (rel) => db.q('SELECT * FROM nodes WHERE path = ?').get(rel),
  mustNode: (id) => db.q('SELECT * FROM nodes WHERE id = ?').get(id),
  abs: (rel) => path.join(root, rel),
};
const ctx = { db, lib, uid: 'me', dayFilters: [], clustersOf: {}, indexer: { indexPath: async () => {} } };
registerApi(new Router(), ctx);
registerClusters(new Router(), ctx);
db.exec(`INSERT INTO nodes (id, path, name, dir) VALUES (1, '', '', 1)`);
const add = (rel, { dir = 0, archived = 0 } = {}) => {
  const { id } = db
    .q('INSERT INTO nodes (path, parent, name, dir, mime, archived) VALUES (?, 1, ?, ?, ?, ?) RETURNING id')
    .get(rel, path.basename(rel), dir, dir ? null : 'image/jpeg', archived);
  if (!dir)
    db.q('INSERT INTO media (id, datetaken, dayid, epoch, w, h, indexed_at) VALUES (?, 0, 0, 0, 1, 1, 1)').run(id);
  return id;
};
const view = (params) => {
  const f = ctx.filter(new URLSearchParams(params));
  const sql = `SELECT n.id FROM media m JOIN nodes n ON n.id = m.id ${f.joins.join(' ')} WHERE ${f.where.join(' AND ')}`;
  return db
    .prepare(`${sql} ORDER BY n.id`)
    .all(f.args)
    .map((r) => r.id);
};

// Folder prefixes with emoji (UTF-16 length differs from SQLite's); a sibling folder sharing the prefix stays out
add('Trips 🏖', { dir: 1 });
const [top, deep, hidden] = [add('Trips 🏖/a.jpg'), add('Trips 🏖/sub/b.jpg'), add('Trips 🏖/c.jpg', { archived: 1 })];
add('Trips 🏖x/d.jpg');
assert.deepEqual(view({ folder: 'Trips 🏖', recursive: '1' }), [top, deep]);
// Albums include archived files, like their counts and Gallery
db.exec(`INSERT INTO albums (id, name, created, updated) VALUES (1, 'Trip', 0, 0)`);
db.exec(`INSERT INTO album_files (album, fileid, added) VALUES (1, ${top}, 0), (1, ${hidden}, 0)`);
assert.deepEqual(view({ albums: 'me/Trip' }), [top, hidden]);

// Overlapping rating writes to one file take turns: two exiftools at once can delete the photo
const et = path.join(TOOLS, 'exiftool', 'exiftool.exe');
if (fs.existsSync(et)) {
  ctx.et = et;
  const id = add('photo.jpg');
  // 8x8 grey JPEG
  const jpeg =
    '/9j/4AAQSkZJRgABAgAAAQABAAD/2wBDAAg+Pkk+SVVVVVVVVWRdZGhoaGRkZGRoaGhwcHCDg4NwcHBoaHBwfHyDg4+Tj4eHg4eTk5ubm7q6srLZ2eD/////xABKAAEAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAAAAAAAAAAAAEAEAAAAAAAAAAAAAAAAAAAAAEQEAAAAAAAAAAAAAAAAAAAAA/8AAEQgACAAIAwEiAAIRAAMRAP/aAAwDAQACEQMRAD8AAA//2Q==';
  fs.writeFileSync(lib.abs('photo.jpg'), Buffer.from(jpeg, 'base64'));
  // Count exiftools running at once; tools.mjs's spawn import is live, so it sees the wrapper
  let running = 0;
  let most = 0;
  const spawn = cp.spawn;
  cp.spawn = (...a) => {
    const p = spawn(...a);
    most = Math.max(most, ++running);
    p.on('close', () => running--);
    return p;
  };
  syncBuiltinESMExports();
  const rate = (r) => ctx.setExif(id, { Rating: r });
  const writes = [rate(1), rate(2), rate(3)];
  await writes[0]; // the fourth arrives while the second runs
  await Promise.all([...writes, rate(4)]);
  assert.equal(most, 1);
  assert.equal((await exiftool(et, ['-s3', '-Rating', lib.abs('photo.jpg')])).out.toString().trim(), '4');
} else console.log('map-test: no tools/exiftool, skipped the overlapping writes check');
fs.rmSync(root, { recursive: true, force: true });

console.log('map-test: ok');
