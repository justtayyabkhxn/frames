// Self-check for Gallery's Bin (trash) on Frames: node standalone/immich-trash-test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { setup } from './immich-harness.mjs';
import { toUuid } from './lib/immich/ids.mjs';
import { Library } from './lib/library.mjs';

const { api, call, media, db, ctx, tmp } = setup();
ctx.dataDir = tmp;
const removed = [];
ctx.previews = { remove: (ids) => removed.push(...[ids].flat()), get: async (key, file) => file };
ctx.lib = new Library(ctx);
// Like the real indexer: a restored file gets its media row again, under the node restore re-created
ctx.indexer.indexPath = async (rel) => {
  const id = db.q('SELECT id FROM nodes WHERE path = ?').get(rel)?.id;
  if (!id) return media(rel, '2024-01-01T00:00:00');
  const video = rel.endsWith('.mov') ? 1 : 0;
  db.q('UPDATE nodes SET mime = ? WHERE id = ? AND mime IS NULL').run(video ? 'video/quicktime' : 'image/jpeg', id);
  db.q(
    'INSERT OR IGNORE INTO media (id, datetaken, dayid, epoch, w, h, isvideo, indexed_at) VALUES (?, 0, 0, 0, 4, 3, ?, 0)',
  ).run(id, video);
  return id;
};
const file = (rel, id) => (
  fs.mkdirSync(path.dirname(path.join(tmp, rel)), { recursive: true }),
  fs.writeFileSync(path.join(tmp, rel), `x${id}`),
  id
);

const a = file('2024/a.jpg', media('2024/a.jpg', '2024-03-05T10:00:00', { favorite: 1 }));
const b = file('2024/b.mp4', media('2024/b.mp4', '2024-03-20T10:00:00', { video: true }));
file('2023/c.jpg', media('2023/c.jpg', '2023-12-25T10:00:00'));

// Deleting (no force) moves to the Bin; the main timeline loses it, the Bin timeline shows it by date taken
await api('DELETE', '/api/assets', { ids: [toUuid('asset', a), toUuid('asset', b)] });
assert.deepEqual(await api('GET', '/api/timeline/buckets?visibility=timeline'), [
  { timeBucket: '2023-12-01', count: 1 },
]);
assert.deepEqual(await api('GET', '/api/timeline/buckets?isTrashed=true'), [{ timeBucket: '2024-03-01', count: 2 }]);
const bucket = await api('GET', '/api/timeline/bucket?isTrashed=true&timeBucket=2024-03-01');
assert.deepEqual(bucket.isTrashed, [true, true]);
assert.deepEqual(bucket.isImage, [false, true]);
assert.deepEqual(bucket.isFavorite, [false, true]);
const [tb, ta] = bucket.id;

// Viewer: info, thumbnail and original of a trashed item
const info = await api('GET', `/api/assets/${ta}`);
assert.deepEqual([info.isTrashed, info.originalFileName, info.type], [true, 'a.jpg', 'IMAGE']);
assert.equal((await call('GET', `/api/assets/${ta}/thumbnail?size=preview`)).status, 200);
assert.equal((await call('GET', `/api/assets/${tb}/original`)).body.toString(), `x${b}`);

// Restore one, then delete the other forever
assert.deepEqual(await api('POST', '/api/trash/restore/assets', { ids: [ta] }), { count: 1 });
assert.ok(fs.existsSync(path.join(tmp, '2024/a.jpg')));
assert.equal(db.q('SELECT count(*) AS n FROM trash').get().n, 1);
await api('DELETE', '/api/assets', { ids: [tb], force: true });
assert.equal(db.q('SELECT count(*) AS n FROM trash').get().n, 0);

// Empty and restore-all work on whatever is left; force-deleting a live file skips the Bin
const c = db.q("SELECT id FROM nodes WHERE path = '2023/c.jpg'").get().id;
await api('DELETE', '/api/assets', { ids: [toUuid('asset', c)] });
assert.deepEqual(await api('POST', '/api/trash/restore', {}), { count: 1 });
assert.ok(fs.existsSync(path.join(tmp, '2023/c.jpg')));
const c2 = db.q("SELECT id FROM nodes WHERE path = '2023/c.jpg'").get().id;
await api('DELETE', '/api/assets', { ids: [toUuid('asset', c2)], force: true });
assert.ok(!fs.existsSync(path.join(tmp, '2023/c.jpg')));
assert.equal(db.q('SELECT count(*) AS n FROM trash').get().n, 0);
const d = db.q("SELECT id FROM nodes WHERE path = '2024/a.jpg'").get()?.id;
if (d) await api('DELETE', '/api/assets', { ids: [toUuid('asset', d)] });
assert.deepEqual(await api('POST', '/api/trash/empty', {}), { count: d ? 1 : 0 });
assert.deepEqual(await api('GET', '/api/timeline/buckets?isTrashed=true'), []);

// Undo after a delete sends the asset ids it just deleted: the photo comes back under its old id
const u = file('2025/u.jpg', media('2025/u.jpg', '2025-01-01T10:00:00'));
await api('DELETE', '/api/assets', { ids: [toUuid('asset', u)] });
assert.deepEqual(await api('POST', '/api/trash/restore/assets', { ids: [toUuid('asset', u)] }), { count: 1 });
assert.equal(db.q("SELECT id FROM nodes WHERE path = '2025/u.jpg'").get().id, u);
assert.equal((await api('GET', `/api/assets/${toUuid('asset', u)}`)).isTrashed, false);

// A live photo goes to the Bin with its video, shows there once, and comes back (or is deleted) with it
const livePair = () => [
  file('2025/live.jpg', media('2025/live.jpg', '2025-02-01T10:00:00')),
  file('2025/live.mov', media('2025/live.mov', '2025-02-01T10:00:00', { video: true })),
];
const link = (photo, video) => {
  db.q("UPDATE media SET liveid = 'L1' WHERE id IN (?, ?)").run(photo, video);
  db.q('UPDATE media SET livevideo = 1 WHERE id = ?').run(video);
};
const [still, clip] = livePair();
link(still, clip);
await api('DELETE', '/api/assets', { ids: [toUuid('asset', still)] });
assert.ok(!fs.existsSync(path.join(tmp, '2025/live.mov')));
assert.deepEqual(await api('GET', '/api/timeline/buckets?isTrashed=true'), [{ timeBucket: '2025-02-01', count: 1 }]);
assert.deepEqual(await api('POST', '/api/trash/restore/assets', { ids: [toUuid('asset', still)] }), { count: 1 });
const live = () =>
  db
    .q("SELECT id FROM nodes WHERE path LIKE '2025/live.%' ORDER BY id")
    .all()
    .map((r) => r.id);
assert.deepEqual(live(), [still, clip]);
assert.equal(db.q('SELECT count(*) AS n FROM trash').get().n, 0);
link(still, clip);
await api('DELETE', '/api/assets', { ids: [toUuid('asset', still)] });
assert.deepEqual(await api('POST', '/api/trash/empty', {}), { count: 1 });
assert.deepEqual([fs.readdirSync(path.join(tmp, 'trash')), db.q('SELECT count(*) AS n FROM trash').get().n], [[], 0]);
// Deleting for good happens in place, without a copy into the Bin
const [still2, clip2] = livePair();
link(still2, clip2);
ctx.lib.remove(still2);
assert.deepEqual(
  [live(), fs.readdirSync(path.join(tmp, '2025')), fs.readdirSync(path.join(tmp, 'trash'))],
  [[], ['u.jpg'], []],
);
// A video another photo in that folder still uses stays until that photo goes too
const [still3, clip3] = livePair();
const heic = file('2025/live.heic', media('2025/live.heic', '2025-02-01T10:00:00'));
link(still3, clip3);
link(heic, clip3);
await ctx.lib.trash(still3);
assert.ok(fs.existsSync(path.join(tmp, '2025/live.mov')));
await ctx.lib.trash(heic);
assert.ok(!fs.existsSync(path.join(tmp, '2025/live.mov')));
// Left behind when its photo comes back (the file was held open), the video shows in the Bin on its own
const { renameSync } = fs;
fs.renameSync = (src, dst) => {
  if (src.endsWith('live.mov')) throw Object.assign(new Error('busy'), { code: 'EBUSY' });
  renameSync(src, dst);
};
assert.deepEqual(await api('POST', '/api/trash/restore/assets', { ids: [toUuid('asset', heic)] }), { count: 1 });
fs.renameSync = renameSync;
assert.deepEqual(await api('POST', '/api/trash/empty', {}), { count: 2 });
assert.deepEqual(fs.readdirSync(path.join(tmp, 'trash')), []);

// A folder in the Bin takes its photos' thumbnails with it
const inFolder = file('2026/f/x.jpg', media('2026/f/x.jpg', '2026-01-01T10:00:00'));
removed.length = 0;
await ctx.lib.trash(db.q("SELECT id FROM nodes WHERE path = '2026/f'").get().id);
assert.ok(removed.includes(inFolder));

// Archive is a mark: files never move
const e = file('2022/e.jpg', media('2022/e.jpg', '2022-01-01T10:00:00'));
await api('PUT', '/api/assets', { ids: [toUuid('asset', e)], visibility: 'archive' });
assert.equal(db.q('SELECT archived FROM nodes WHERE id = ?').get(e).archived, 1);
assert.ok(fs.existsSync(path.join(tmp, '2022/e.jpg')));
assert.equal((await api('GET', '/api/timeline/buckets?visibility=archive'))[0].count, 1);

// One-time migration from Frames-made folders in the library (.archive, .frames-trash) into marks / <data>/trash
const old = file('.archive/2021/old.jpg', media('.archive/2021/old.jpg', '2021-01-01T10:00:00'));
fs.mkdirSync(path.join(tmp, '.frames-trash'), { recursive: true });
fs.writeFileSync(path.join(tmp, '.frames-trash', '9-gone.jpg'), 'g');
await ctx.lib.migrateLegacyFolders();
assert.equal(db.q('SELECT path, archived FROM nodes WHERE id = ?').get(old).path, '2021/old.jpg');
assert.equal(db.q('SELECT archived FROM nodes WHERE id = ?').get(old).archived, 1);
assert.ok(fs.existsSync(path.join(tmp, '2021/old.jpg')) && !fs.existsSync(path.join(tmp, '.archive')));
assert.ok(fs.existsSync(path.join(tmp, 'trash', '9-gone.jpg')) && !fs.existsSync(path.join(tmp, '.frames-trash')));

console.log('ok');
