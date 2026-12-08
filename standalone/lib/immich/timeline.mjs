import { maybeId, toUuid } from './ids.mjs';

const iso = (sec) => new Date(sec * 1000).toISOString();
const archived = 'n.archived = 1';
const yearly = (q) => q.get('bucketSize') === 'year';
/** The timeline's date: taken (local wall clock), or added (UTC, Immich's createdAt) for orderBy=createdAt. */
const dateOf = (q) => (q.get('orderBy') === 'createdAt' ? 'm.added' : 'm.datetaken');
/** Gallery's bucket key: the month ('2024-03-01'), or the year ('2024-01-01') for bucketSize=year. */
const bucketOf = (q) => `strftime('%Y-${yearly(q) ? '01' : '%m'}-01', ${dateOf(q)}, 'unixepoch')`;
/** The bucket starting at `tb` as a date range, which an index can serve (strftime cannot). */
const range = (tb, q) => {
  const d = new Date(`${String(tb).slice(0, 10)}T00:00:00Z`);
  const tlo = d.getTime() / 1000;
  if (yearly(q)) d.setUTCFullYear(d.getUTCFullYear() + 1);
  else d.setUTCMonth(d.getUTCMonth() + 1);
  return { tlo, thi: d.getTime() / 1000 };
};

/**
 * Columns every asset query selects (timeline buckets, search results, asset info). Motion photos all
 * share liveid 'self__trailer' and have no companion video, so they skip that lookup. The unary + keeps
 * media_livevideo out of it: only media_liveid finds the companion without walking every hidden video.
 */
export const ASSET_SELECT = `n.id, n.path, n.name, n.mime, n.size, n.favorite, n.etag, n.mtime, m.w, m.h, m.datetaken, m.epoch,
  m.isvideo, m.video_duration, m.liveid, m.pano, m.lat, m.lon, m.exif, m.indexed_at, m.added,
  (SELECT lv.id FROM media lv WHERE m.liveid <> 'self__trailer' AND lv.liveid = m.liveid AND +lv.livevideo = 1 LIMIT 1) AS livevideo_id,
  ${archived} AS archived`;

/**
 * Translate Gallery's asset query params into Frames' timeline filter (ctx.filter), adding the
 * Immich-only conditions. Returns { f, from } ready for SQL.
 */
export function assetFilter(ctx, q) {
  const vis = q.get('visibility');
  // Albums, people and tags span the whole library (archived files too), so they skip Frames' timeline-path filter
  const scoped = ['albumId', 'personId', 'personIds', 'tagId', 'tagIds'].some((k) => q.has(k));
  const p = new URLSearchParams(vis === 'archive' ? { archive: '1' } : {});
  // No visibility means everything visible (timeline and archive), as in Immich
  const wide = scoped || !vis;
  const f = wide ? { where: ['m.livevideo = 0'], args: {}, joins: [] } : ctx.filter(p);
  const add = (sql, args = {}) => (f.where.push(sql), Object.assign(f.args, args));
  if (wide && vis === 'archive') add(archived);
  if (wide && vis === 'timeline') add(`NOT ${archived}`);
  if (vis === 'hidden' || vis === 'locked' || q.get('isTrashed') === 'true' || q.get('ocr')) add('0');
  if (q.get('isFavorite') === 'true') add('n.favorite = 1');
  if (q.get('isFavorite') === 'false') add('n.favorite = 0');
  if (q.get('type') === 'IMAGE') add('m.isvideo = 0');
  if (q.get('type') === 'VIDEO') add('m.isvideo = 1');
  const album = maybeId(q.get('albumId'), 'album');
  if (q.has('albumId')) add('n.id IN (SELECT fileid FROM album_files WHERE album = :qalbum)', { qalbum: album });
  const people = [...q.getAll('personId'), ...q.getAll('personIds')].map((v) => maybeId(v, 'person'));
  people.forEach((id, i) => add(`n.id IN (SELECT fileid FROM faces WHERE cluster = :qp${i})`, { [`qp${i}`]: id }));
  const tags = [...q.getAll('tagId'), ...q.getAll('tagIds')].map((v) => maybeId(v, 'tag'));
  tags.forEach((id, i) => add(`n.id IN (SELECT fileid FROM tag_files WHERE tag = :qt${i})`, { [`qt${i}`]: id }));
  for (const [key, tag] of [
    ['make', 'Make'],
    ['model', 'Model'],
    ['lensModel', 'LensModel'],
  ])
    if (q.get(key)) add(`json_extract(m.exif, '$.${tag}') = :q${key}`, { [`q${key}`]: q.get(key) });
  if (q.get('rating'))
    add("coalesce(json_extract(m.exif, '$.Rating'), 0) >= :qrating", { qrating: Number(q.get('rating')) });
  if (q.get('takenAfter')) add('m.datetaken >= :qafter', { qafter: Date.parse(q.get('takenAfter')) / 1000 });
  if (q.get('takenBefore')) add('m.datetaken < :qbefore', { qbefore: Date.parse(q.get('takenBefore')) / 1000 });
  if (q.get('withCoordinates') === 'true') add('m.lat IS NOT NULL AND m.lon IS NOT NULL');
  // Map viewport: west,south,east,north (west > east crosses the antimeridian)
  const [w, s, e, n] = (q.get('bbox') ?? '').split(',').map(Number);
  if ([w, s, e, n].every(Number.isFinite))
    add(`m.lat BETWEEN :qs AND :qn AND ${w <= e ? 'm.lon BETWEEN :qw AND :qe' : '(m.lon >= :qw OR m.lon <= :qe)'}`, {
      qw: w,
      qs: s,
      qe: e,
      qn: n,
    });
  for (const key of ['city', 'state', 'country'])
    if (q.get(key))
      add(
        // Names are matched once per place the library uses, not once per photo and place
        `n.id IN (SELECT fileid FROM places WHERE osm_id IN (SELECT pt.osm_id FROM planet pt WHERE pt.osm_id IN (SELECT osm_id FROM places) AND (pt.name = :q${key} OR EXISTS (SELECT 1 FROM json_each(coalesce(pt.other_names, '{}')) WHERE value = :q${key}))))`,
        { [`q${key}`]: q.get(key) },
      );
  if (q.get('isInAlbum') === 'true') add('n.id IN (SELECT fileid FROM album_files)');
  if (q.get('isNotInAlbum') === 'true') add('n.id NOT IN (SELECT fileid FROM album_files)');
  if (q.get('originalFileName')) add("n.name LIKE '%' || :qname || '%'", { qname: q.get('originalFileName') });
  if (q.get('description'))
    add(
      "coalesce(json_extract(m.exif, '$.Description'), json_extract(m.exif, '$.ImageDescription'), '') LIKE '%' || :qdesc || '%'",
      {
        qdesc: q.get('description'),
      },
    );
  const from = `FROM media m JOIN nodes n ON n.id = m.id ${f.joins.join(' ')} WHERE ${f.where.join(' AND ')}`;
  return { f, from };
}

export const visibilityOf = (row) => (row.archived ? 'archive' : 'timeline');
export const projectionOf = (row) => (row.pano ? 'EQUIRECTANGULAR' : null);

export function registerTimeline(router, ctx, A) {
  const { db } = ctx;
  const owner = () => ctx.immichUser().id;
  const order = (q) => (q.get('order') === 'asc' ? 'ASC' : 'DESC');

  A.get('/timeline/buckets', (req, _, q) => {
    if (q.get('isTrashed') === 'true') return ctx.trash?.buckets(q) ?? [];
    const { f, from } = assetFilter(ctx, q);
    return db
      .prepare(
        `SELECT ${bucketOf(q)} AS timeBucket, count(DISTINCT n.id) AS count ${from} GROUP BY timeBucket ORDER BY timeBucket ${order(q)}`,
      )
      .all(f.args);
  });

  /** The assets of one bucket as Gallery's columns; `first` keeps only the first (a card's cover). */
  const bucket = (q, first = false) => {
    if (q.get('isTrashed') === 'true') return ctx.trash.bucket(q);
    const { f, from } = assetFilter(ctx, q);
    const rows = db
      .prepare(
        `SELECT DISTINCT ${ASSET_SELECT} ${from} AND ${dateOf(q)} >= :tlo AND ${dateOf(q)} < :thi
         ORDER BY ${dateOf(q)} ${order(q)}, n.id ${order(q)} ${first ? 'LIMIT 1' : ''}`,
      )
      .all({ ...f.args, ...range(q.get('timeBucket'), q) });
    const col = (fn) => rows.map(fn);
    return {
      id: col((r) => toUuid('asset', r.id)),
      ownerId: col(owner),
      ratio: col((r) => (r.w && r.h ? r.w / r.h : 1)),
      createdAt: col((r) => iso(r.added ?? r.indexed_at)),
      fileCreatedAt: col((r) => iso(r.epoch)),
      localOffsetHours: col((r) => (r.datetaken - r.epoch) / 3600),
      isFavorite: col((r) => !!r.favorite),
      isImage: col((r) => !r.isvideo),
      isTrashed: col(() => false),
      duration: col((r) => (r.isvideo ? Math.round((r.video_duration || 0) * 1000) : null)),
      livePhotoVideoId: col((r) => (r.livevideo_id ? toUuid('asset', r.livevideo_id) : null)),
      projectionType: col(projectionOf),
      thumbhash: col(() => null),
      visibility: col(visibilityOf),
      stack: col(() => null),
      latitude: col((r) => r.lat),
      longitude: col((r) => r.lon),
    };
  };
  A.get('/timeline/bucket', (req, _, q) => bucket(q));

  /** Year and month cards: each bucket's first asset in the same filtered, ordered timeline. */
  A.get('/timeline/bucket-covers', (req, _, q) =>
    q.getAll('timeBuckets').map((timeBucket) => {
      const p = new URLSearchParams(q);
      p.set('timeBucket', timeBucket);
      const b = bucket(p, true);
      return {
        timeBucket,
        representativeAssetId: b.id[0] ?? null,
        representativeRatio: b.ratio[0] ?? null,
        representativeThumbhash: null,
      };
    }),
  );
}
