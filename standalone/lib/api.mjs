import { badRequest, json, notFound } from './http.mjs';
import { cleanRel } from './library.mjs';
import { exiftool } from './tools.mjs';

const API = '/apps/memories/api';
const EDITABLE = /^(image\/(jpeg|png|webp|avif|heic|heif|tiff|x-dcraw)|video\/)/;
const EXIF_WRITABLE = [
  'AllDates',
  'Orientation',
  'Title',
  'Description',
  'Label',
  'Make',
  'Model',
  'LensModel',
  'Copyright',
  'GPSLatitude',
  'GPSLongitude',
  'GPSLatitudeRef',
  'GPSLongitudeRef',
  'GPSCoordinates',
  'OffsetTimeOriginal',
  'OffsetTime',
  'Rating',
];

/** Prefix match on nodes.path for rel ('' = everything): rel itself or the index range [rel/, rel0). */
function underSql(f, rel, col = 'n.path') {
  if (!rel) return '1';
  const k = `p${f.n++}`;
  f.args[k] = rel;
  return `(${col} = :${k} OR (${col} >= :${k} || '/' AND ${col} < :${k} || '0'))`;
}

/** Shared helpers the Immich API builds on (ctx.filter, ctx.previewFile, ctx.setExif), and Frames' status routes. */
export function registerApi(router, ctx) {
  const { db, lib, previews } = ctx;

  /** Timeline WHERE: the archive (?archive), else the timeline folders (old setting user.timelinePath) outside it. */
  ctx.filter = (p) => {
    const f = { n: 0, args: {}, joins: [], where: ['m.livevideo = 0'] };
    if (p.has('archive')) f.where.push('n.archived = 1');
    else {
      const paths = String(db.getKv('user.timelinePath', '/')).split(';').map(cleanRel);
      f.where.push(`(${paths.map((t) => underSql(f, t)).join(' OR ')})`, 'n.archived = 0');
    }
    return f;
  };

  ctx.previewFile = async (id, x, y, square) => {
    const n = db.q('SELECT n.*, m.* FROM nodes n LEFT JOIN media m ON m.id = n.id WHERE n.id = ?').get(Number(id) | 0);
    if (!n?.indexed_at) throw notFound();
    const file = await previews.get(n.id, lib.abs(n.path), !!n.isvideo, x, y, square);
    if (!file) throw notFound('Preview not available');
    return { file, n };
  };

  const writing = new Map();
  /** Write EXIF tags (EXIF_WRITABLE only) into the file and re-index it. */
  ctx.setExif = async (id, raw) => {
    const n = lib.mustNode(id);
    if (!EDITABLE.test(n.mime ?? '')) throw badRequest(`Cannot edit ${n.name}`);
    const args = [];
    for (const [k, v] of Object.entries(raw)) {
      if (!EXIF_WRITABLE.includes(k)) throw badRequest('Invalid EXIF tag');
      args.push(`-${k}=${v ?? ''}`);
    }
    // One write per file at a time: overlapping exiftool runs share <file>_exiftool_tmp and can delete the photo
    const file = lib.abs(n.path);
    const job = (writing.get(file) ?? Promise.resolve()).then(() =>
      exiftool(ctx.et, ['-overwrite_original', '-preserve', '-n', '-api', 'QuickTimeUTC', ...args, file]),
    );
    const tail = job.catch(() => {});
    writing.set(file, tail);
    tail.then(() => writing.get(file) === tail && writing.delete(file));
    const r = await job;
    if (r.code !== 0) throw badRequest(`exiftool: ${r.err.trim()}`);
    await ctx.indexer.indexPath(n.path);
    return n.id;
  };

  // A second frames.cmd probes the running one here; shipped Android builds post rescan here
  router.add('GET', `${API}/frames/status`, (req, res) =>
    json(res, { ...ctx.indexer.status, dir: ctx.root, count: db.q('SELECT count(*) AS n FROM media').get().n }),
  );
  router.add('POST', `${API}/frames/rescan`, (req, res) => (void ctx.indexer.scan(), json(res, {})));
}
