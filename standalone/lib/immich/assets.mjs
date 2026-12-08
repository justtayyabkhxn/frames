import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { once } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import { badRequest, contentDisposition, notFound, readJson, sendFile } from '../http.mjs';
import { fromUuid, maybeId, toUuid } from './ids.mjs';
import { ASSET_SELECT, assetFilter, projectionOf, visibilityOf } from './timeline.mjs';

const iso = (sec) => (sec == null ? null : new Date(sec * 1000).toISOString());
/** exiftool -n wants the hemisphere refs as letters; signed numbers alone would be written mirrored. */
export const gpsExif = (lat, lon) => ({
  GPSLatitude: lat,
  GPSLongitude: lon,
  GPSLatitudeRef: lat < 0 ? 'S' : 'N',
  GPSLongitudeRef: lon < 0 ? 'W' : 'E',
});
/** Seconds (local time as UTC) -> "YYYY:MM:DD HH:MM:SS". */
const exifDate = (sec) => new Date(sec * 1000).toISOString().slice(0, 19).replace('T', ' ').replace(/-/g, ':');
/**
 * A date edit's zone as "+09:00": the date's own offset (single edit), else timeZone (bulk edit): an offset,
 * or an IANA zone's offset at `sec` (local time as UTC: off by the offset, which only matters at a DST change).
 */
const offsetOf = (b, sec) => {
  const own = /([+-]\d{2}:\d{2}|Z)$/.exec(String(b.dateTimeOriginal ?? ''))?.[1];
  if (own) return own === 'Z' ? '+00:00' : own;
  const zone = String(b.timeZone ?? '');
  const fixed = /[+-]\d{2}:\d{2}/.exec(zone)?.[0];
  if (fixed || !zone) return fixed;
  try {
    const fmt = new Intl.DateTimeFormat('en', { timeZone: zone, timeZoneName: 'longOffset' });
    return (
      fmt
        .formatToParts(sec * 1000)
        .find((p) => p.type === 'timeZoneName')
        .value.slice(3, 9) || '+00:00'
    );
  } catch {
    return undefined; // not a time zone
  }
};
const fail = (e) => {
  throw e;
};
const exposure = (t) => (t == null ? null : t >= 1 ? `${t}` : `1/${Math.round(1 / t)}`);

/** Frames row (ASSET_SELECT) -> Gallery's AssetResponseDto. */
export function assetDto(ctx, r) {
  const x = JSON.parse(r.exif || '{}');
  const place = ctx.addressOf?.(r.id) ?? [];
  const owner = ctx.immichUser();
  return {
    id: toUuid('asset', r.id),
    type: r.isvideo ? 'VIDEO' : 'IMAGE',
    checksum: Buffer.from(String(r.etag ?? '')).toString('base64'),
    deviceAssetId: String(r.id),
    deviceId: 'frames',
    ownerId: owner.id,
    owner: {
      id: owner.id,
      name: owner.name,
      email: owner.email,
      avatarColor: owner.avatarColor,
      profileImagePath: '',
      profileChangedAt: owner.profileChangedAt,
    },
    libraryId: null,
    originalFileName: r.name,
    originalPath: r.path,
    originalMimeType: r.mime,
    createdAt: iso(r.added ?? r.indexed_at),
    updatedAt: iso(r.mtime),
    fileCreatedAt: iso(r.epoch),
    fileModifiedAt: iso(r.mtime),
    localDateTime: iso(r.datetaken),
    duration: r.isvideo ? Math.round((r.video_duration || 0) * 1000) : null,
    hasMetadata: true,
    width: r.w,
    height: r.h,
    isArchived: !!r.archived,
    isEdited: false,
    isFavorite: !!r.favorite,
    isOffline: false,
    isTrashed: false,
    visibility: visibilityOf(r),
    thumbhash: null,
    livePhotoVideoId: r.livevideo_id ? toUuid('asset', r.livevideo_id) : null,
    duplicateId: null,
    stack: null,
    people: [
      ...new Set(
        (ctx.db.q('SELECT cluster FROM faces WHERE fileid = ? AND cluster > 0').all(r.id) ?? []).map((f) => f.cluster),
      ),
    ].map((c) => ({ ...ctx.personDto(c), faces: [] })),
    tags: ctx.tagsOfAsset?.(r.id) ?? [],
    exifInfo: {
      make: x.Make ?? null,
      model: x.Model ?? null,
      lensModel: x.LensModel ?? null,
      fNumber: x.FNumber ?? null,
      focalLength: x.FocalLength ?? null,
      iso: x.ISO ?? null,
      exposureTime: exposure(x.ExposureTime),
      exifImageWidth: r.w,
      exifImageHeight: r.h,
      fileSizeInByte: r.size ?? null,
      // Width/height are already as displayed, so no orientation for the client to apply again
      orientation: null,
      dateTimeOriginal: iso(r.epoch),
      modifyDate: iso(r.mtime),
      timeZone: x.OffsetTimeOriginal ? `UTC${x.OffsetTimeOriginal}` : null,
      latitude: r.lat,
      longitude: r.lon,
      city: place[0] ?? null,
      state: place.length > 2 ? place[1] : null,
      country: place.length > 1 ? place.at(-1) : null,
      description: x.Description ?? x.ImageDescription ?? '',
      rating: x.Rating ?? null,
      projectionType: projectionOf(r),
    },
  };
}

/** Formats every browser shows natively; others (HEIC, RAW, TIFF) are served as Frames' JPEG preview. */
const WEB_IMAGES = ['image/png', 'image/webp', 'image/avif', 'image/jpeg', 'image/gif'];
/** Videos Chrome and Edge play natively; others (AVI, WMV, MTS, 3GP) are converted while they stream. */
const WEB_VIDEOS = ['video/mp4', 'video/x-m4v', 'video/quicktime', 'video/webm', 'video/x-matroska'];
/** ffmpeg output args: fragmented MP4 (H.264, AAC) on stdout, which plays while it streams (and seeks once kept). */
const TO_MP4 = [
  ...'-map 0:v:0 -map 0:a:0? -vf scale=trunc(iw/2)*2:trunc(ih/2)*2 -c:v libx264 -preset veryfast -g 50'.split(' '),
  ...'-pix_fmt yuv420p -c:a aac -ac 2 -movflags frag_keyframe+empty_moov+default_base_moof -f mp4 pipe:1'.split(' '),
];
const SIZES = { thumbnail: 250, preview: 1440, fullsize: 4096 };
/**
 * The Bin is its own table, which assetFilter never matches. Like the Bin, it skips a live photo's video (`still`)
 * while its photo is there.
 */
const BIN_STATS = `SELECT sum(mime NOT LIKE 'video/%') AS images, sum(mime LIKE 'video/%') AS videos FROM trash t
  WHERE mime IS NOT NULL AND NOT EXISTS (SELECT 1 FROM trash p WHERE p.id = json_extract(t.meta, '$.still'))`;

export function registerAssets(router, ctx, A) {
  const { db } = ctx;
  const row = (id) => db.q(`SELECT ${ASSET_SELECT} FROM media m JOIN nodes n ON n.id = m.id WHERE n.id = ?`).get(id);
  ctx.assetDtoFromRow = (r) => assetDto(ctx, r);
  ctx.assetDto = (id) => {
    const r = row(id);
    if (!r) throw notFound('Asset not found');
    return assetDto(ctx, r);
  };

  /** Apply Gallery's asset update fields to one Frames file. */
  /** Only photos and videos (never folders or a stale id that now points elsewhere). */
  const mustMedia = (id) =>
    db.q('SELECT m.datetaken FROM media m JOIN nodes n ON n.id = m.id WHERE m.id = ? AND m.livevideo = 0').get(id) ??
    fail(notFound('Photo or video not found'));

  async function update(id, b) {
    const m = mustMedia(id);
    if (b.isFavorite !== undefined) db.q('UPDATE nodes SET favorite = ? WHERE id = ?').run(b.isFavorite ? 1 : 0, id);
    if (b.visibility === 'archive' || b.visibility === 'timeline') ctx.lib.setArchived(id, b.visibility === 'archive');
    else if (b.visibility) throw badRequest(`Visibility ${b.visibility} is not supported`);
    const raw = {};
    if (b.rating !== undefined) raw.Rating = b.rating ?? 0;
    if (b.description !== undefined) raw.Description = b.description;
    if (b.dateTimeOriginal)
      raw.AllDates = String(b.dateTimeOriginal).replace('T', ' ').replace(/[-]/g, ':').slice(0, 19);
    // "Shift dates" from the selection: minutes relative to each photo's own date taken
    const taken = m.datetaken + (Number(b.dateTimeRelative) || 0) * 60;
    if (Number.isFinite(Number(b.dateTimeRelative)) && b.dateTimeRelative !== null) raw.AllDates = exifDate(taken);
    const tz = offsetOf(b, taken);
    if (tz) Object.assign(raw, { OffsetTimeOriginal: tz, OffsetTime: tz });
    if (b.latitude != null && b.longitude != null) Object.assign(raw, gpsExif(b.latitude, b.longitude));
    if (Object.keys(raw).length) await ctx.setExif(id, raw);
  }
  const ids = (list) => (Array.isArray(list) ? list : []).map((i) => fromUuid(i, 'asset'));

  // Fixed paths first: the router matches in order and /assets/:id would swallow them
  A.get('/assets/statistics', (req, _, q) => {
    const { f, from } = assetFilter(ctx, q);
    const sql = `SELECT sum(m.isvideo = 0) AS images, sum(m.isvideo = 1) AS videos ${from}`;
    const r = q.get('isTrashed') === 'true' ? db.q(BIN_STATS).get() : db.prepare(sql).get(f.args);
    return { images: r.images ?? 0, videos: r.videos ?? 0, total: (r.images ?? 0) + (r.videos ?? 0) };
  });
  A.put('/assets/favorites', async (req) => {
    const b = await readJson(req);
    for (const id of ids(b.ids)) await update(id, { isFavorite: !!b.isFavorite });
    return null;
  });
  const trashed = (id) => ctx.trash?.isTrashId(id);
  A.get('/assets/:id', (req, { id }) => (trashed(id) ? ctx.trash.dto(id) : ctx.assetDto(fromUuid(id, 'asset'))));
  A.put('/assets/:id', async (req, { id }) => {
    const n = fromUuid(id, 'asset');
    await update(n, await readJson(req));
    return ctx.assetDto(n);
  });
  A.put('/assets', async (req) => {
    const b = await readJson(req);
    const list = ids(b.ids);
    const failed = [];
    for (const id of list) await update(id, b).catch((e) => failed.push(e));
    const [e] = failed;
    if (e) throw Object.assign(e, { message: `${failed.length} of ${list.length} not updated: ${e.message}` });
    return null;
  });
  /** Bin items are deleted for good; live files go to the Bin, or straight out with force. */
  A.del('/assets', async (req) => {
    const b = await readJson(req);
    for (const id of Array.isArray(b.ids) ? b.ids : []) {
      if (trashed(id)) ctx.trash.purge(id);
      else {
        const fid = fromUuid(id, 'asset');
        mustMedia(fid);
        // For good: deleted in place, never copied into the Bin first (slow and space-hungry across drives)
        if (b.force) ctx.lib.remove(fid);
        else await ctx.lib.trash(fid);
      }
    }
    return null;
  });

  // Gallery features Frames does not have (yet): OCR, stacks, spaces, per-asset album list until albums land
  A.get('/assets/:id/ocr', () => []);
  A.post('/assets/spaces', () => []);
  const node = (id) =>
    db.q('SELECT n.*, m.isvideo FROM nodes n JOIN media m ON m.id = n.id WHERE n.id = ?').get(fromUuid(id, 'asset'));
  const mustNode = (id) => {
    const n = node(id);
    if (!n) throw notFound('Asset not found');
    return n;
  };
  const etag = (n) => ({ ETag: `"${n.etag}"` });
  /**
   * Previews are regenerated in place under URLs that never change: revalidate them, with an ETag that also follows
   * the preview file (an EXIF rotation regenerates it but keeps the original's mtime and size).
   */
  const sendPreview = (req, res, file, n) => {
    const t = Math.round(fs.statSync(file, { throwIfNoEntry: false })?.mtimeMs);
    sendFile(req, res, file, { type: 'image/jpeg', cache: 'private, no-cache', headers: { ETag: `"${n.etag}-${t}"` } });
  };

  A.get('/assets/:id/thumbnail', async (req, { id }, q, res) => {
    if (trashed(id)) return ctx.trash.thumbnail(req, id, q.get('size'), res);
    const n = mustNode(id);
    const px = SIZES[q.get('size')] ?? SIZES.thumbnail;
    const { file } = await ctx.previewFile(n.id, px, px, false);
    sendPreview(req, res, file, n);
  });

  A.get('/assets/:id/original', async (req, { id }, q, res) => {
    if (trashed(id)) return ctx.trash.original(req, id, res);
    const n = mustNode(id);
    const download = q.get('download') === 'true' ? { 'Content-Disposition': contentDisposition(n.name, true) } : {};
    if (n.isvideo || WEB_IMAGES.includes(n.mime) || download['Content-Disposition'])
      return sendFile(req, res, ctx.lib.abs(n.path), { type: n.mime, headers: { ...etag(n), ...download } });
    const { file } = await ctx.previewFile(n.id, SIZES.fullsize, SIZES.fullsize, false);
    sendPreview(req, res, file, n);
  });

  /** A video's file and sendFile options: a library file, or a Bin item's own file. */
  const video = (id) => {
    if (!trashed(id)) {
      const n = mustNode(id);
      return { src: ctx.lib.abs(n.path), type: n.mime, headers: etag(n) };
    }
    const t = db.q('SELECT file, mime FROM trash WHERE id = ?').get(maybeId(id, 'trash'));
    return { src: ctx.lib.trashFile(t) ?? fail(notFound('Not in the Bin')), type: t.mime };
  };

  const converting = new Set();
  A.get('/assets/:id/video/playback', (req, { id }, q, res) => {
    const { src, ...opts } = video(id);
    // The Frames app (x-api-key) plays these through Frames' HLS stream itself, which can seek
    if (WEB_VIDEOS.includes(opts.type) || !ctx.ff || req.headers['x-api-key']) return sendFile(req, res, src, opts);
    // A converted video is kept, so replays and seeks get the file with Range; the first play streams as it converts
    const st = fs.statSync(src);
    const key = createHash('sha1').update(`${src}|${st.size}|${st.mtimeMs}`).digest('hex');
    const out = path.join(ctx.dataDir, 'previews', 'playback', `${key}.mp4`);
    if (fs.existsSync(out)) return sendFile(req, res, out, { type: 'video/mp4', headers: opts.headers });
    const ff = spawn(ctx.ff.ffmpeg, ['-v', 'error', '-i', src, ...TO_MP4], {
      stdio: ['ignore', 'pipe', 'ignore'],
      windowsHide: true,
    });
    ff.on('error', () => res.destroy());
    if (converting.has(out)) res.on('close', () => ff.kill());
    else {
      // Finishes for the cache even when the viewer leaves
      converting.add(out);
      fs.mkdirSync(path.dirname(out), { recursive: true });
      const part = fs.createWriteStream(`${out}.part`);
      ff.stdout.pipe(part);
      const done = () => converting.delete(out);
      Promise.all([once(ff, 'close'), once(part, 'close')]).then(([[code]]) =>
        code === 0 ? fs.rename(`${out}.part`, out, done) : fs.rm(`${out}.part`, { force: true }, done),
      );
    }
    res.writeHead(200, {
      'Content-Type': 'video/mp4',
      'Cache-Control': 'no-store',
      'Cross-Origin-Resource-Policy': 'same-origin',
    });
    ff.stdout.pipe(res);
  });
}
