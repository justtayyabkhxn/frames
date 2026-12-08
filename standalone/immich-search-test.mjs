// Self-check for Immich search, suggestions, places and map: node standalone/immich-search-test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { openDb } from './lib/db.mjs';
import { setup } from './immich-harness.mjs';
import { toUuid } from './lib/immich/ids.mjs';
import { registerSearch } from './lib/immich/search.mjs';

let hits = [];
const { api, call, media, db, ctx, lensCalls } = setup({
  register: (router, ctx, A) => registerSearch(router, ctx, A),
  lensPost: (p, b) => (p === '/v1/search' ? { hits: hits.slice(0, b.limit) } : {}),
});

db.exec(`
  CREATE TABLE IF NOT EXISTS planet (osm_id INTEGER PRIMARY KEY, admin_level INTEGER NOT NULL, name TEXT NOT NULL, other_names TEXT);
  CREATE TABLE IF NOT EXISTS places (fileid INTEGER NOT NULL, osm_id INTEGER NOT NULL, mark INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (fileid, osm_id));
  INSERT INTO planet VALUES (1, 2, 'Germany', '{"de":"Deutschland"}'), (2, 4, 'Bavaria', NULL), (3, 8, 'Munich', NULL),
    (4, 2, 'France', NULL), (5, 4, 'Ile-de-France', NULL), (6, 8, 'Paris', NULL);
`);
ctx.addressOf = (id) =>
  db
    .q(
      'SELECT e.name FROM places p JOIN planet e ON e.osm_id = p.osm_id WHERE p.fileid = ? ORDER BY e.admin_level DESC',
    )
    .all(id)
    .map((r) => r.name);

const a = media('trip/IMG_0001.jpg', '2024-05-01T10:00:00', {
  exif: { Make: 'Canon', Model: 'EOS R5', LensModel: 'RF 24-70' },
  favorite: 1,
});
const b = media('trip/IMG_0002.jpg', '2024-06-01T10:00:00', {
  exif: { Make: 'Sony', Model: 'A7', Rating: 4, Description: 'Eiffel tower at night' },
});
const c = media('home/cat.mp4', '2024-07-01T10:00:00', { video: true, exif: { Make: 'Canon', Model: 'EOS 5D' } });
const geo = (id, lat, lon, places) => {
  db.q('UPDATE media SET lat = ?, lon = ? WHERE id = ?').run(lat, lon, id);
  for (const p of places) db.q('INSERT INTO places (fileid, osm_id) VALUES (?, ?)').run(id, p);
};
geo(a, 48.14, 11.58, [1, 2, 3]);
geo(b, 48.86, 2.35, [4, 5, 6]);
db.exec(`INSERT INTO people (id, name) VALUES (7, 'Alice')`);
db.q(`INSERT INTO faces (point, fileid, cluster) VALUES ('p1', ?, 7), ('p2', ?, 8)`).run(a, c);

const ids = (r) => r.assets.items.map((x) => x.id);
const U = (...n) => n.map((i) => toUuid('asset', i));
const search = (body) => api('POST', '/api/search/metadata', body);

/* metadata search */
assert.deepEqual(ids(await search({ originalFileName: 'img_0002' })), U(b));
assert.deepEqual(ids(await search({ make: 'Canon' })), U(c, a));
assert.deepEqual(ids(await search({ make: 'Canon', order: 'asc' })), U(a, c));
assert.deepEqual(ids(await search({ personIds: [toUuid('person', 7)] })), U(a));
assert.deepEqual(ids(await search({ personIds: [`person:${toUuid('person', 7)}`] })), U(a));
assert.deepEqual(ids(await search({ isFavorite: true })), U(a));
assert.deepEqual(ids(await search({ description: 'eiffel' })), U(b));
assert.deepEqual(ids(await search({ city: 'Munich' })), U(a));
assert.deepEqual(ids(await search({ country: 'France', type: 'IMAGE' })), U(b));
assert.deepEqual(ids(await search({ type: 'VIDEO' })), U(c));
assert.deepEqual(ids(await search({ ocr: 'invoice' })), []);
assert.deepEqual(ids(await search({ isNotInAlbum: true, takenAfter: '2024-05-15T00:00:00Z' })), U(c, b));
const p1 = await search({ size: 2 });
assert.deepEqual([ids(p1), p1.assets.nextPage, p1.assets.count], [U(c, b), '2', 2]);
const p2 = await search({ size: 2, page: 2 });
assert.deepEqual([ids(p2), p2.assets.nextPage], [U(a), null]);
assert.deepEqual(p2.albums, { items: [], total: 0, count: 0, facets: [] });
assert.equal(p2.assets.items[0].exifInfo.city, 'Munich');

/* smart search */
hits = [
  { fileid: b, score: 0.9 },
  { fileid: a, score: 0.8 },
  { fileid: 999, score: 0.1 },
];
const smart = await api('POST', '/api/search/smart', { query: 'tower', size: 1 });
assert.deepEqual([ids(smart), smart.assets.nextPage], [U(b), '2']);
assert.deepEqual(ids(await api('POST', '/api/search/smart', { query: 'tower', page: 2, size: 1 })), U(a));
assert.deepEqual(ids(await api('POST', '/api/search/smart', { query: 'tower', make: 'Canon' })), U(a));
assert.equal(lensCalls.at(-1)[1], '/v1/search');
assert.equal(lensCalls.at(-1)[2].text, 'tower');
const sf = await api('POST', '/api/search/smart/facets', { query: 'tower', make: 'Sony' });
assert.equal(sf.total, 1);
assert.deepEqual(sf.cameraMakes, ['Canon', 'Sony']);
assert.deepEqual(sf.countries, ['France']);
assert.deepEqual(sf.timeBuckets, [{ timeBucket: '2024-06-01', count: 1 }]);
const sfg = await api('POST', '/api/search/smart/facets', { query: 'tower', country: 'Germany' });
assert.deepEqual([sfg.total, sfg.cameraMakes, sfg.countries], [1, ['Canon'], ['France', 'Germany']]);
// Deep pages: hits the filters drop make Frames ask lens for more, until the page fills or lens runs out
hits = [...Array(1200).fill({ fileid: 999, score: 0.5 }), { fileid: b, score: 0.4 }, { fileid: a, score: 0.3 }];
const before = lensCalls.length;
const deep = await api('POST', '/api/search/smart', { query: 'tower', size: 1 });
assert.deepEqual([ids(deep), deep.assets.nextPage], [U(b), '2']);
assert.deepEqual(
  lensCalls.slice(before).map((c) => c[2].limit),
  [500, 2000],
);
const deep2 = await api('POST', '/api/search/smart', { query: 'tower', size: 1, page: 2 });
assert.deepEqual([ids(deep2), deep2.assets.nextPage], [U(a), null]);
assert.deepEqual(ids(await api('POST', '/api/search/smart', { query: 'tower', size: 1, page: 3 })), []);
assert.deepEqual(ids(await api('POST', '/api/search/smart', { query: 'tower', city: 'Munich' })), U(a));
assert.equal((await api('POST', '/api/search/smart/facets', { query: 'tower' })).total, 2);
assert.equal(lensCalls.at(-1)[2].limit, 20000);
const lens = ctx.lens;
ctx.lens = undefined;
assert.equal((await call('POST', '/api/search/smart', { query: 'x' })).status, 503);
ctx.lens = lens;

/* place filters: translated names, and split()'s positions (no state with two names, a repeated name counts once) */
ctx.language = 'de';
assert.deepEqual(ids(await search({ country: 'Deutschland' })), U(a));
assert.deepEqual(ids(await search({ country: 'Germany' })), []);
ctx.language = undefined;
db.exec(`INSERT INTO planet VALUES (10, 2, 'Singapore', NULL), (11, 4, 'Singapore', NULL), (12, 8, 'Ang Mo Kio', NULL),
  (13, 2, 'Monaco', NULL), (14, 8, 'Monte Carlo', NULL)`);
const sg = media('trip/sg.jpg', '2023-01-01T10:00:00');
const mc = media('trip/mc.jpg', '2023-01-02T10:00:00');
geo(sg, 1.37, 103.85, [10, 11, 12]);
geo(mc, 43.74, 7.43, [13, 14]);
assert.deepEqual(ids(await search({ city: 'Ang Mo Kio', country: 'Singapore' })), U(sg));
assert.deepEqual(ids(await search({ state: 'Singapore' })), []);
assert.deepEqual(ids(await search({ city: 'Monte Carlo', country: 'Monaco' })), U(mc));
assert.deepEqual(ids(await search({ state: 'Monaco' })), []);
assert.deepEqual(ids(await search({ city: 'Munich', state: 'Bavaria', country: 'Germany' })), U(a));
assert.deepEqual(ids(await search({ city: 'Munich', country: 'France' })), []);
db.exec(`DELETE FROM places WHERE fileid IN (${sg}, ${mc}); DELETE FROM nodes WHERE id IN (${sg}, ${mc})`);

/* suggestions */
const sug = (q) => api('GET', `/api/search/suggestions?${q}`);
assert.deepEqual(await sug('type=country'), ['France', 'Germany']);
assert.deepEqual(await sug('type=state&country=Germany'), ['Bavaria']);
assert.deepEqual(await sug('type=city'), ['Munich', 'Paris']);
assert.deepEqual(await sug('type=city&country=France'), ['Paris']);
assert.deepEqual(await sug('type=camera-make'), ['Canon', 'Sony']);
assert.deepEqual(await sug('type=camera-model&make=Canon'), ['EOS 5D', 'EOS R5']);
assert.deepEqual(await sug('type=camera-lens-model'), ['RF 24-70']);

/* filter suggestions narrow by the other filters, never their own */
const all = await api('GET', '/api/search/suggestions/filters');
assert.deepEqual(all.people, [{ id: toUuid('person', 7), name: 'Alice' }]);
assert.equal(all.hasUnnamedPeople, true);
assert.deepEqual(all.mediaTypes, ['IMAGE', 'VIDEO']);
assert.deepEqual(all.ratings, [4]);
const sony = await api('GET', '/api/search/suggestions/filters?make=Sony');
assert.deepEqual(sony.cameraMakes, ['Canon', 'Sony']);
assert.deepEqual(sony.countries, ['France']);
assert.deepEqual([sony.people, sony.hasFavorites, sony.mediaTypes], [[], false, ['IMAGE']]);
assert.deepEqual([sony.hasAssetsInAlbum, sony.hasAssetsNotInAlbum], [false, true]);
const de = await api('GET', '/api/search/suggestions/filters?country=Germany');
assert.deepEqual(
  [de.countries, de.cameraMakes, de.people, de.hasFavorites],
  [['France', 'Germany'], ['Canon'], all.people, true],
);

/* map markers */
const markers = await api('GET', '/api/map/markers');
assert.deepEqual(
  markers.sort((x, y) => x.lat - y.lat),
  [
    { id: toUuid('asset', a), lat: 48.14, lon: 11.58, city: 'Munich', state: 'Bavaria', country: 'Germany' },
    { id: toUuid('asset', b), lat: 48.86, lon: 2.35, city: 'Paris', state: 'Ile-de-France', country: 'France' },
  ],
);
assert.deepEqual(
  (await api('GET', '/api/map/markers?isFavorite=true')).map((m) => m.id),
  U(a),
);
assert.deepEqual(
  (await api('GET', '/api/map/markers?fileCreatedAfter=2024-05-15T00:00:00Z')).map((m) => m.id),
  U(b),
);
assert.deepEqual(
  (await api('GET', '/api/gallery/map/markers?make=Sony')).map((m) => [m.id, m.country]),
  [[toUuid('asset', b), 'France']],
);
assert.deepEqual(await api('GET', '/api/gallery/map/markers?type=VIDEO'), []);

/* cities and places */
assert.deepEqual(
  (await api('GET', '/api/search/cities')).map((x) => [x.id, x.exifInfo.city]),
  [
    [toUuid('asset', b), 'Paris'],
    [toUuid('asset', a), 'Munich'],
  ],
);
assert.deepEqual(await api('GET', '/api/search/places?name=mun'), [
  { name: 'Munich', latitude: 48.14, longitude: 11.58, admin1name: 'Bavaria', admin2name: 'Germany' },
]);
assert.equal((await api('GET', '/api/search/places?name=Deutsch'))[0].name, 'Germany');
assert.deepEqual(await api('GET', '/api/search/places?name=zzz'), []);

// Timeline filters used by the map and filter panel: bbox (west,south,east,north), places, album membership, name
const count = async (q) => (await api('GET', `/api/timeline/buckets?${q}`)).reduce((n, b) => n + b.count, 0);
assert.equal(await count('bbox=10,47,12,49'), 1);
assert.equal(await count('bbox=-10,40,20,55'), 2);
assert.equal(await count('city=Paris'), 1);
assert.equal(await count('country=Germany'), 1);
assert.equal(await count('originalFileName=IMG_0002'), 1);
assert.equal(await count('description=eiffel'), 1);
assert.equal(await count('ocr=invoice'), 0);
db.exec(
  `INSERT INTO albums (id, name, created, updated) VALUES (5, 'A', 0, 0); INSERT INTO album_files VALUES (5, ${a}, 0)`,
);
assert.equal(await count('isInAlbum=true'), 1);
assert.equal(await count('isNotInAlbum=true'), 2);

// A named person with no faces left is still found by name, so renaming someone to that name can merge them
db.exec(`INSERT INTO people (id, name) VALUES (9, 'Bob')`);
assert.deepEqual(
  (await api('GET', '/api/search/person?name=bo&withHidden=true')).map((p) => [p.name, p.numberOfAssets]),
  [['Bob', 0]],
);
assert.deepEqual(
  (await api('GET', '/api/search/person')).map((p) => p.name),
  ['Alice'],
);
assert.equal((await api('GET', `/api/people/${toUuid('person', 9)}`)).name, 'Bob');

// Recently added: orderBy=createdAt buckets and orders by the date added (UTC), not the date taken
db.q('UPDATE media SET added = ? WHERE id = ?').run(Date.parse('2025-03-10T00:00:00Z') / 1000, a);
db.q('UPDATE media SET added = ? WHERE id = ?').run(Date.parse('2025-03-20T00:00:00Z') / 1000, b);
db.q('UPDATE media SET added = ? WHERE id = ?').run(Date.parse('2025-01-05T00:00:00Z') / 1000, c);
assert.deepEqual(await api('GET', '/api/timeline/buckets?orderBy=createdAt'), [
  { timeBucket: '2025-03-01', count: 2 },
  { timeBucket: '2025-01-01', count: 1 },
]);
const added = await api('GET', '/api/timeline/bucket?orderBy=createdAt&timeBucket=2025-03-01');
assert.deepEqual([added.id, added.createdAt[0]], [U(b, a), '2025-03-20T00:00:00.000Z']);
assert.deepEqual(
  (await api('GET', '/api/timeline/bucket?orderBy=createdAt&order=asc&timeBucket=2025-03-01')).id,
  U(a, b),
);
assert.deepEqual(await api('GET', '/api/timeline/buckets?orderBy=createdAt&bucketSize=year&isFavorite=true'), [
  { timeBucket: '2025-01-01', count: 1 },
]);
assert.equal((await api('GET', '/api/timeline/buckets?orderBy=takenAt'))[0].timeBucket, '2024-07-01');
assert.equal((await api('GET', `/api/assets/${U(b)}`)).createdAt, '2025-03-20T00:00:00.000Z');

// The added column joins existing databases: backfilled from indexed_at, set on insert, kept by re-index upserts
{
  const file = path.join(fs.mkdtempSync(path.join(process.env.TEMP ?? '/tmp', 'frames-db-')), 'old.db');
  const old = openDb(file);
  old.exec(`DROP TRIGGER media_set_added; DROP INDEX media_added; ALTER TABLE media DROP COLUMN added;
    INSERT INTO nodes (id, path, name, dir) VALUES (1, 'x.jpg', 'x.jpg', 0), (2, 'y.jpg', 'y.jpg', 0);
    INSERT INTO media (id, datetaken, dayid, epoch, w, h, indexed_at) VALUES (1, 0, 0, 0, 1, 1, 111)`);
  old.close();
  for (let i = 0; i < 2; i++) {
    const d = openDb(file);
    assert.equal(d.q('SELECT added FROM media WHERE id = 1').get().added, 111);
    d.close();
  }
  const d = openDb(file);
  d.exec(`INSERT INTO media (id, datetaken, dayid, epoch, w, h, indexed_at) VALUES (2, 0, 0, 0, 1, 1, 222);
    INSERT INTO media (id, datetaken, dayid, epoch, w, h, indexed_at) VALUES (1, 0, 0, 0, 1, 1, 333)
      ON CONFLICT (id) DO UPDATE SET indexed_at = excluded.indexed_at`);
  assert.deepEqual(
    d
      .q('SELECT id, added, indexed_at FROM media ORDER BY id')
      .all()
      .map((r) => ({ ...r })),
    [
      { id: 1, added: 111, indexed_at: 333 },
      { id: 2, added: 222, indexed_at: 222 },
    ],
  );
  d.close();
}

console.log('ok');
