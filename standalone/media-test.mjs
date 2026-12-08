import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { sendFile } from './lib/http.mjs';
import {
  copySegments,
  parseKeyframes,
  parseProbe,
  renditions,
  uniformSegments,
  variantPlaylist,
  Vod,
} from './lib/media-vod.mjs';

// probe: rotation swaps display size
const p = parseProbe({
  streams: [
    {
      codec_type: 'video',
      codec_name: 'hevc',
      width: 1920,
      height: 1080,
      avg_frame_rate: '30000/1001',
      side_data_list: [{ rotation: -90 }],
    },
    { codec_type: 'audio', codec_name: 'aac', channels: 2 },
  ],
  format: { duration: '10.5', start_time: '0.0' },
});
assert.deepEqual([p.codec, p.w, p.h, p.duration], ['hevc', 1080, 1920, 10.5]);
assert.equal(Math.round(p.fps * 100), 2997);
assert.equal(parseProbe({ streams: [{ codec_type: 'audio' }] }), null);

// renditions: copy when playable, else ladder on the short side, capped at 1080p
assert.deepEqual(
  renditions(p, ['h264', 'hevc']).map((r) => r.q),
  ['direct'],
);
const ladder = renditions(p, ['h264']);
assert.deepEqual(
  ladder.map((r) => r.q),
  ['480p', '720p', '1080p'],
);
assert.deepEqual([ladder[0].w, ladder[0].h], [480, 854]);
assert.deepEqual(
  renditions({ ...p, w: 640, h: 360 }, []).map((r) => r.q),
  ['360p'],
);
// x264 needs even sizes; 4K gets one 1080p rung
assert.deepEqual(
  renditions({ ...p, w: 640, h: 361 }, []).map((r) => [r.q, r.w, r.h]),
  [['360p', 638, 360]],
);
assert.deepEqual(
  renditions({ ...p, w: 3840, h: 2160 }, []).map((r) => r.q),
  ['480p', '720p', '1080p'],
);

// keyframes + segments
const keys = parseKeyframes('0.033000,K__\n0.066000,___\n1.033000,K__\nN/A,K__\n2.033000,K_\n', 0.033);
assert.deepEqual(
  keys.map((k) => +k.toFixed(3)),
  [0, 1, 2],
);
assert.deepEqual(
  copySegments([0, 1, 2], 2.5).map((s) => [s.start, s.dur]),
  [
    [0, 1],
    [1, 1],
    [2, 0.5],
  ],
);
assert.equal(copySegments([], 3), null);
assert.deepEqual(
  uniformSegments(9).map((s) => s.dur),
  [4, 4, 1],
);
const pl = variantPlaylist('720p', uniformSegments(9), '?codecs=h264');
assert.match(pl, /#EXT-X-MAP:URI="720p-init\.mp4\?codecs=h264"/);
assert.match(pl, /#EXTINF:1\.000000,\n720p-000002\.m4s\?codecs=h264\n#EXT-X-ENDLIST/);

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'frames-media-'));

// sendFile: 304 for a matching ETag; an aborted download closes the file (else Windows can't move its folder)
{
  const dir = path.join(tmp, 'Trip');
  fs.mkdirSync(dir);
  const file = path.join(dir, 'clip.mp4');
  fs.writeFileSync(file, Buffer.alloc(16 << 20));
  const server = http.createServer((req, res) =>
    sendFile(req, res, file, { type: 'video/mp4', headers: { ETag: '"e1"' } }),
  );
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const get = (headers) => new Promise((r) => http.get({ host: '127.0.0.1', port: server.address().port, headers }, r));
  const cached = await get({ 'If-None-Match': 'W/"e0", "e1"' });
  assert.deepEqual(
    [cached.statusCode, cached.headers.etag, cached.headers['cache-control']],
    [304, '"e1"', 'private, max-age=86400'],
  );
  cached.resume();
  const partial = await get({ Range: 'bytes=0-' });
  assert.equal(partial.statusCode, 206);
  await new Promise((r) => partial.once('data', r));
  partial.destroy();
  await new Promise((r) => setTimeout(r, 300));
  fs.renameSync(dir, path.join(tmp, 'Trip 2'));
  server.close();
  server.closeAllConnections();
}

// A transcode that fails before its init segment answers at once, not after the 60 s wait
{
  const vod = new Vod({ dataDir: tmp, abs: (rel) => path.join(tmp, rel), ff: { ffmpeg: path.join(tmp, 'no-ffmpeg') } });
  vod.probes.set('7-e', Promise.resolve(p));
  const err = await vod.init({ id: 7, etag: 'e', path: 'clip.avi' }, [], '480p').catch((e) => e);
  assert.equal(err.status, 500);
}

fs.rmSync(tmp, { recursive: true, force: true });

console.log('ok');
