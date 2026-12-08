// Self-check for People (lib/ai.mjs) and duplicates logic, no Python needed: node standalone/ai-test.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { faceCropFilter, frameBox, legacyMatches, registerAi, videoBox, videoFrameTimes } from './lib/ai.mjs';
import { LensDaemon } from './lib/ai-lens.mjs';
import { duplicatesOf, pickKeep } from './lib/duplicates.mjs';
import { openDb } from './lib/db.mjs';
import { Router } from './lib/http.mjs';

assert.deepEqual(videoFrameTimes(8), [1, 3, 5, 7]);
assert.deepEqual(videoFrameTimes(0), [0, 0.2, 0.4, 0.6]);
assert.equal(
  faceCropFilter({ x: 0.1, y: 0.2, w: 0.2, h: 0.1 }),
  'crop=w=min(min(iw\\,ih)\\,1.5*max(0.20000*iw\\,0.10000*ih)):h=ow:x=max(0\\,min(iw-ow\\,0.20000*iw-ow/2)):y=max(0\\,min(ih-oh\\,0.25000*ih-oh/2)),scale=256:256',
);

// Video faces live in a 4-frame strip of centre squares: back to one frame, then to the whole 16:9 video
assert.deepEqual(frameBox({ x: 0.25, y: 0.5, w: 0.5, h: 0.125 }), { frame: 2, x: 0.25, y: 0, w: 0.5, h: 0.5 });
assert.deepEqual(videoBox({ x: 0, y: 0.25, w: 1, h: 0.25 }, 1600, 900), { x: 0.21875, y: 0, w: 0.5625, h: 1 });

{
  const box = (fileid, cluster, x = 0) => ({ fileid, cluster, x, y: 0, w: 0.1, h: 0.1 });
  const legacy = [box(1, 7), box(2, 7), box(3, 7), box(4, 8), box(5, 7)];
  // cluster 50 is mostly 7, cluster 60 is 7's old mix-up with 8 (no majority), 70 is a smaller part of 7
  const faces = [box(1, 50), box(2, 50), box(3, 50, 0.01), box(4, 60), box(5, 60), box(6, 70), box(2, 70, 0.5)];
  assert.deepEqual(legacyMatches(faces, legacy), [[50, 7]]);
}

const dataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-ai-'));
const db = openDb(':memory:');
db.exec(`INSERT INTO nodes (id, path, parent, name, dir) VALUES (1, '', NULL, '', 1)`);
for (const id of [2, 3, 4]) {
  db.q(`INSERT INTO nodes (id, path, parent, name, dir, etag, mime) VALUES (?, ?, 1, ?, 0, ?, 'image/jpeg')`).run(
    id,
    `p${id}.jpg`,
    `p${id}.jpg`,
    `e${id}`,
  );
  db.q(`INSERT INTO media (id, datetaken, dayid, epoch, w, h, indexed_at) VALUES (?, 0, 0, 0, 10, 10, 0)`).run(id);
}
const assigned = [];
const ctx = {
  db,
  token: 't',
  dataDir,
  indexer: { status: {} },
  lib: { node: (id) => db.q('SELECT * FROM nodes WHERE id = ?').get(id), trash: async () => {} },
  lens: { state: 'ready', post: async (p, body) => assigned.push([p, body]) },
};
const router = new Router();
registerAi(router, ctx);

// Duplicates: largest file wins, then more metadata; missing files and dismissed groups drop out
assert.equal(
  pickKeep([
    { fileid: 1, size: 5, exifCount: 9 },
    { fileid: 2, size: 7, exifCount: 1 },
  ]),
  2,
);
assert.equal(
  pickKeep([
    { fileid: 1, size: 5, exifCount: 1 },
    { fileid: 2, size: 5, exifCount: 3 },
  ]),
  2,
);
const dupsOf = duplicatesOf(ctx);
db.exec('UPDATE nodes SET size = id * 10');
ctx.lens.get = async () => ({
  groups: [
    [2, 3],
    [4, 99],
  ],
});
const dups = await dupsOf.scan();
assert.deepEqual(
  dups.groups.map((g) => [g.key, g.keep]),
  [['2,3', 3]],
);
dupsOf.dismiss(['2,3']);
assert.deepEqual((await dupsOf.scan(undefined, { reuse: true })).groups, []);

// Face suggestions: rejected faces are not offered again; confirming assigns
db.exec(`INSERT INTO people (id, name) VALUES (500, 'Bob');
  INSERT INTO faces (id, point, fileid, cluster, x, y, w, h, score) VALUES
    (20, 's1', 2, 500, 0, 0, .1, .1, .9), (21, 's2', 3, NULL, 0, 0, .1, .1, .9), (22, 's3', 4, NULL, 0, 0, .1, .1, .9)`);
const lensPost = ctx.lens.post;
const sent = [];
ctx.lens.post = async (p, body) => {
  sent.push([p, body]);
  if (p === '/v1/faces/suggestions')
    return {
      items: [
        { id: 's2', distance: 0.55 },
        { id: 's3', distance: 0.6 },
      ].filter((i) => !body.exclude.includes(i.id)),
    };
  if (p === '/v1/faces/audit')
    return { faces: [{ id: 's1', cluster_id: 500, suspected: 600, own: 0, other: 4, nearest: 0.2 }] };
  return lensPost(p, body);
};
const F = ctx.faces;
let sugg = await F.suggestions(500);
assert.deepEqual(
  sugg.map((i) => i.faceid),
  [21, 22],
);
await F.actOnSuggestion(500, F.faceById(21), 'reject');
await F.actOnSuggestion(500, F.faceById(22), 'confirm');
assert.equal(db.q('SELECT cluster FROM faces WHERE id = 22').get().cluster, 500);
sugg = await F.suggestions(500);
assert.deepEqual(sent.at(-1)[1].exclude, ['s2']);
assert.deepEqual(sugg, []);

// Face cleanup: flagged faces grouped by person; "keep here" excludes them from later scans
const flagged = await F.audit();
assert.deepEqual(
  flagged.map((it) => [it.face.id, it.suspected]),
  [[20, 600]],
);
db.exec("INSERT INTO face_verdicts VALUES ('s1', 500, 'stay')");
await F.audit();
assert.deepEqual(sent.at(-1)[1].exclude, ['s1']);

// AI engine: a start that can't spawn resolves false instead of crashing Frames
fs.writeFileSync(path.join(dataDir, 'lens'), '');
const broken = new LensDaemon({ appUrl: 'http://127.0.0.1', token: 't', dataDir, log: () => {} });
assert.equal(await broken.start(), false);
assert.match(broken.error, /^AI engine could not start: /);

// ... and one that dies after 'ready' shows as an error within a poll, not as frozen progress
LensDaemon.available = () => true;
LensDaemon.prototype.start = async function () {
  this.state = 'ready';
  return true;
};
LensDaemon.prototype.req = async (_, p) =>
  p.startsWith('/v1/faces')
    ? { version: 1, faces: [{ id: 'n1', fileid: 2, x: 0.1, y: 0.1, w: 0.1, h: 0.1, det_score: 0.9 }] }
    : { queue_depth: 3, in_flight: [], faces_version: 1, stage: 'faces' };
const live = {
  db: openDb(':memory:'),
  dataDir,
  indexer: { status: {}, indexIds() {} },
};
// Its first poll syncs faces after a face-model change: new ids continue past the old ones (crops are cached by id)
registerAi(new Router(), { ...live, lens: {} }); // schema only
live.db.exec("INSERT INTO faces (id, point, fileid) VALUES (50, 'old', 2)");
live.db.setKv('ai.facemodel', 'old');
registerAi(new Router(), live);
await new Promise(setImmediate);
assert.deepEqual([live.indexer.status.ai.state, live.indexer.status.ai.stage], ['indexing', 'faces']);
assert.ok(live.db.q("SELECT id FROM faces WHERE point = 'n1'").get().id > 50);
live.lens.log = () => {};
live.lens.fail('AI engine exited (code 9)');
await new Promise((r) => setTimeout(r, 2100));
const { state, error, queued, stage } = live.indexer.status.ai;
assert.deepEqual(
  { state, error, queued, stage },
  { state: 'error', error: 'AI engine exited (code 9)', queued: 0, stage: null },
);

fs.rmSync(dataDir, { recursive: true, force: true });
console.log('ok');
