import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { sendFile } from './lib/http.mjs';
import { applyPixels, editImage, gaussianKernel, geometry, parsePam } from './lib/media-edit.mjs';
import { trailerOffset } from './lib/media.mjs';
import { run, TOOLS } from './lib/tools.mjs';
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

// storyboard plan/vtt
const sb = Vod.plan({ duration: 20, w: 1920, h: 1080 });
assert.deepEqual([sb.count, sb.sprites, sb.tw, sb.th], [4, 1, 160, 90]);
assert.match(Vod.vtt(sb, ''), /00:00:15\.000 --> 00:00:20\.000\nstoryboard-0\.jpg#xywh=480,0,160,90/);

// motion photo trailer
const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8]), Buffer.alloc(50), Buffer.from([0xff, 0xd9])]);
const mp4 = Buffer.concat([
  Buffer.from([0, 0, 0, 16]),
  Buffer.from('ftypisom0000'),
  Buffer.from([0, 0, 0, 8]),
  Buffer.from('mdat'),
]);
assert.equal(trailerOffset(Buffer.concat([jpeg, mp4]), jpeg.length - 2), jpeg.length);
assert.equal(trailerOffset(jpeg), -1);

// editor math (matches the vips-editor preview shaders)
const px = (edits, rgb = [0.25, 0.5, 0.75]) =>
  [...applyPixels(Float32Array.from(rgb), 1, 1, edits)].map((v) => +v.toFixed(4));
assert.deepEqual(px([{ edit: 'exposure', stops: 1 }]), [0.5, 1, 1.5]);
assert.deepEqual(px([{ edit: 'brightnessContrast', brightness: 0.1, contrast: -0.5 }]), [0.425, 0.55, 0.675]);
assert.deepEqual(px([{ edit: 'grayscale' }]), [0.5, 0.5, 0.5]);
assert.deepEqual(px([{ edit: 'invert' }]), [0.75, 0.5, 0.25]);
assert.deepEqual(px([{ edit: 'warmth', amount: 1 }]), [0.325, 0.5, 0.525]);
assert.deepEqual(px([{ edit: 'hueSaturation', hue: 0, saturation: -1 }]), [0.5, 0.5, 0.5]);
assert.deepEqual(px([{ edit: 'hueSaturation', hue: 2 / 3, saturation: 0 }]), [0.75, 0.25, 0.5]);
assert.deepEqual(px([{ edit: 'shadows', amount: 1 }], [0, 0, 0]), [0.5, 0.5, 0.5]);
assert.equal(
  +gaussianKernel(4)
    .reduce((a, b) => a + b)
    .toFixed(6),
  1,
);
assert.deepEqual(px([{ edit: 'blur', radius: 3 }]), [0.25, 0.5, 0.75]);

// geometry: quarter turns swap, crop runs on the rotated size
assert.deepEqual(
  geometry(
    [
      { edit: 'rotate', angle: 90 },
      { edit: 'crop', x: 0.5, y: 0, width: 0.5, height: 0.5 },
    ],
    400,
    200,
  ),
  {
    filters: ['transpose=1', 'crop=100:200:100:0'],
    w: 100,
    h: 200,
  },
);
assert.deepEqual(
  geometry(
    [
      { edit: 'rotate', angle: -180 },
      { edit: 'flip', direction: 'vertical' },
    ],
    4,
    2,
  ).filters,
  ['hflip,vflip', 'vflip'],
);
const g = geometry([{ edit: 'rotate', angle: 10 }], 100, 50);
assert.deepEqual([g.w, g.h], [107, 67]);

const pam = parsePam(
  Buffer.concat([
    Buffer.from('P7\nWIDTH 2\nHEIGHT 1\nDEPTH 3\nMAXVAL 255\nTUPLTYPE RGB\nENDHDR\n'),
    Buffer.alloc(6, 7),
  ]),
);
assert.deepEqual([pam.w, pam.h, pam.data.length], [2, 1, 6]);
const rgba = parsePam(
  Buffer.concat([
    Buffer.from('P7\nWIDTH 2\nHEIGHT 1\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n'),
    Buffer.from([1, 2, 3, 255, 4, 5, 6, 0]),
  ]),
);
assert.deepEqual([rgba.data.length, rgba.alpha, pam.alpha], [8, true, false]);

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

// Editor with the bundled ffmpeg and exiftool: a transparent PNG keeps its alpha and its day;
// an original ffmpeg can't read is never overwritten by its preview
const FF = path.join(TOOLS, 'ffmpeg', 'bin', 'ffmpeg.exe');
const ET = path.join(TOOLS, 'exiftool', 'exiftool.exe');
if (fs.existsSync(FF) && fs.existsSync(ET)) {
  const ctx = {
    et: ET,
    ff: { ffmpeg: FF },
    db: { q: () => ({ get: () => undefined }) },
    abs: (rel) => path.join(tmp, rel),
    previews: { get: async () => path.join(tmp, 'preview.jpg') },
    lib: { freeRel: (rel) => (fs.existsSync(path.join(tmp, rel)) ? rel.replace('.', ' (2).') : rel) },
    indexer: { indexPath: async (rel) => rel },
  };
  const day = Date.parse('2015-06-01T10:00:00Z') / 1000;
  const node = (name, mime) => ({ id: 1, path: name, name, mime, mtime: day });
  const ff = (...args) => run(FF, ['-v', 'error', ...args]);
  const lavfi = (src) => ['-f', 'lavfi', '-i', src];
  await ff(
    ...lavfi('color=c=white@0:s=16x16,format=rgba'),
    ...lavfi('color=c=red:s=8x8,format=rgba'),
    ...['-filter_complex', '[0][1]overlay=4:4:format=rgb', '-frames:v', '1', path.join(tmp, 'logo.png')],
  );
  const edit = { name: 'logo.png', extension: 'png', edits: [{ edit: 'exposure', stops: -1 }] };
  assert.equal(await editImage(ctx, node('logo.png', 'image/png'), edit), 'logo.png');
  const px = parsePam(
    (await ff('-i', path.join(tmp, 'logo.png'), '-c:v', 'pam', '-pix_fmt', 'rgba', '-f', 'image2pipe', '-')).out,
  ).data;
  assert.deepEqual([px[3], ...px.subarray((8 * 16 + 8) * 4, (8 * 16 + 8) * 4 + 4)], [0, 128, 0, 0, 255]);
  assert.equal(fs.statSync(path.join(tmp, 'logo.png')).mtimeMs, (day + 1) * 1000);

  fs.writeFileSync(path.join(tmp, 'pano.jpg'), 'not a jpeg ffmpeg can read');
  await ff(...lavfi('testsrc=size=16x8'), '-frames:v', '1', path.join(tmp, 'preview.jpg'));
  const pano = { name: 'pano.jpg', extension: 'jpg', edits: [{ edit: 'exposure', stops: 0.2 }] };
  assert.equal(await editImage(ctx, node('pano.jpg', 'image/jpeg'), pano), 'pano (2).jpg');
  assert.equal(fs.readFileSync(path.join(tmp, 'pano.jpg'), 'utf8'), 'not a jpeg ffmpeg can read');
}
fs.rmSync(tmp, { recursive: true, force: true });

console.log('ok');
