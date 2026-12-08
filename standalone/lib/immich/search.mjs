import { SEARCH_TIMEOUT } from '../ai-lens.mjs';
import { HttpError, badRequest, readJson } from '../http.mjs';
import { maybeId, toUuid } from './ids.mjs';
import { ASSET_SELECT, assetFilter } from './timeline.mjs';

const EXIF = (tag) => `json_extract(m.exif, '$.${tag}')`;
/** Suggestion type -> [value source, filters dropped so a facet never narrows itself]. */
const SUGGEST = {
  country: ['country', ['country', 'state', 'city']],
  state: ['state', ['state', 'city']],
  city: ['city', ['city']],
  'camera-make': [EXIF('Make'), ['make', 'model', 'lensModel']],
  'camera-model': [EXIF('Model'), ['model', 'lensModel']],
  'camera-lens-model': [EXIF('LensModel'), ['lensModel']],
};
const ADDR = ['city', 'state', 'country'];
/** Smart search ranks at most this many lens hits (results and facets alike). */
const MAX_HITS = 20000;
const NO_ADDR = { city: null, state: null, country: null };
/** Same split as assetDto's exifInfo: most specific name is the city, the last the country. */
const split = (a) => ({
  city: a[0] ?? null,
  state: a.length > 2 ? a[1] : null,
  country: a.length > 1 ? a.at(-1) : null,
});

/**
 * Files whose address matches :qa<key> for `keys`, built like addresses() + split() in SQL: each used place's name
 * is translated once (:qlang), a file's names run most specific first with repeats dropped, and only files at a
 * place named like the first filter are ranked.
 */
const addrSql = (keys) => `n.id IN (
  WITH t AS MATERIALIZED (
    SELECT osm_id, admin_level AS lvl, coalesce(nullif(CASE WHEN json_valid(other_names)
      THEN (SELECT value FROM json_each(other_names) WHERE key = :qlang) END, ''), name) AS nm
    FROM planet WHERE osm_id IN (SELECT osm_id FROM places)),
  d AS (
    SELECT p.fileid, t.nm, t.lvl, lag(t.nm) OVER (PARTITION BY p.fileid ORDER BY t.lvl DESC) AS prev
    FROM places p JOIN t ON t.osm_id = p.osm_id
    WHERE p.fileid IN (SELECT fileid FROM places WHERE osm_id IN (SELECT osm_id FROM t WHERE nm = :qa${keys[0]}))),
  k AS (
    SELECT fileid, nm, row_number() OVER (PARTITION BY fileid ORDER BY lvl DESC) AS i, count(*) OVER (PARTITION BY fileid) AS c
    FROM d WHERE prev IS NOT nm)
  SELECT fileid FROM k GROUP BY fileid HAVING ${keys.map((k) => ADDR_AT[k]).join(' AND ')})`;
/** split()'s positions: city first, state second of three or more, country last of two or more. */
const ADDR_AT = {
  city: 'max(CASE WHEN i = 1 THEN nm END) = :qacity',
  state: 'max(c) > 2 AND max(CASE WHEN i = 2 THEN nm END) = :qastate',
  country: 'max(c) > 1 AND max(CASE WHEN i = c THEN nm END) = :qacountry',
};

/** A search body -> query params, so bodies and GET filters share one code path. */
const params = (b) => {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(b ?? {}))
    for (const x of [v].flat()) if (x != null && typeof x !== 'object') p.append(k, String(x));
  return p;
};

/** Search, suggestions, places and map markers for Gallery's UI. */
export function registerSearch(router, ctx, A) {
  const { db } = ctx;
  const hasPlanet = () =>
    db.q("SELECT count(*) AS n FROM sqlite_master WHERE name IN ('planet', 'places')").get().n === 2;
  const tr = (r) => {
    try {
      return JSON.parse(r.other_names)[ctx.language] || r.name;
    } catch {
      return r.name;
    }
  };

  /** fileid -> place names (most specific first, like ctx.addressOf) for the files `sub` selects, in one query. */
  function addresses(sub, args) {
    const out = new Map();
    let rows;
    try {
      rows = db
        .prepare(
          `SELECT p.fileid, p.osm_id FROM places p JOIN planet e ON e.osm_id = p.osm_id
           WHERE p.fileid IN (${sub}) ORDER BY p.fileid, e.admin_level DESC`,
        )
        .all(args);
    } catch {
      return out; // no planet tables until places are set up
    }
    // Each place is translated once: its names JSON is large and repeats across every file there
    const names = new Map();
    const nameOf = (id) =>
      names.get(id) ?? names.set(id, tr(db.q('SELECT name, other_names FROM planet WHERE osm_id = ?').get(id))).get(id);
    for (const r of rows) {
      const a = out.get(r.fileid) ?? out.set(r.fileid, []).get(r.fileid);
      const n = nameOf(r.osm_id);
      if (a.at(-1) !== n) a.push(n);
    }
    return out;
  }

  /** Gallery's search filters -> { from, args } over media m / nodes n; `drop` skips some filters (facets). */
  function where(q, drop = [], scope = '', scopeArgs = {}) {
    const p = new URLSearchParams();
    for (const [k, v] of q) if (!drop.includes(k)) p.append(k, k === 'personIds' ? v.replace(/^person:/, '') : v);
    if (p.has('mediaType')) p.set('type', p.get('mediaType'));
    // Places are matched below on translated names; assetFilter's SQL match would re-parse every place's names
    const { f, from } = assetFilter(ctx, new URLSearchParams([...p].filter(([k]) => !ADDR.includes(k))));
    const args = { ...f.args, ...scopeArgs };
    const w = [];
    const add = (sql, a = {}) => (w.push(sql), Object.assign(args, a));
    p.getAll('albumIds').forEach((id, i) =>
      add(`n.id IN (SELECT fileid FROM album_files WHERE album = :qal${i})`, { [`qal${i}`]: maybeId(id, 'album') }),
    );
    if (p.get('isInAlbum') === 'true') add('n.id IN (SELECT fileid FROM album_files)');
    if (p.get('isNotInAlbum') === 'true') add('n.id NOT IN (SELECT fileid FROM album_files)');
    if (p.get('originalFileName')) add('n.name LIKE :qfname', { qfname: `%${p.get('originalFileName')}%` });
    if (p.get('description'))
      add(`coalesce(${EXIF('Description')}, ${EXIF('ImageDescription')}, '') LIKE :qdesc`, {
        qdesc: `%${p.get('description')}%`,
      });
    const addr = ADDR.filter((k) => p.get(k));
    if (addr.length && !hasPlanet())
      add('0'); // no planet tables until places are set up
    else if (addr.length)
      add(addrSql(addr), {
        qlang: ctx.language ?? null,
        ...Object.fromEntries(addr.map((k) => [`qa${k}`, p.get(k)])),
      });
    return { from: from + w.map((s) => ` AND ${s}`).join('') + scope, args };
  }

  const all = (w, sql) => db.prepare(sql(w.from)).all(w.args);
  const suggest = (q, type, scope, scopeArgs) => {
    const [src, drop] = SUGGEST[type] ?? [];
    if (!src) throw badRequest(`Unknown suggestion type ${type}`);
    const w = where(q, drop, scope, scopeArgs);
    if (ADDR.includes(src))
      return [...new Set([...addresses(`SELECT n.id ${w.from}`, w.args).values()].map((a) => split(a)[src]))]
        .filter(Boolean)
        .sort();
    return all(w, (f) => `SELECT DISTINCT ${src} AS v ${f} AND v IS NOT NULL ORDER BY v`).map((r) => r.v);
  };

  /** Filter panel facets; each one is narrowed by every active filter except its own. */
  function facets(q, scope = '', scopeArgs = {}) {
    const w = (drop) => where(q, drop, scope, scopeArgs);
    const exists = (drop, cond) => all(w(drop), (f) => `SELECT 1 ${f} AND ${cond} LIMIT 1`).length > 0;
    const people = all(
      w(['personIds', 'personId']),
      (f) => `SELECT fc.cluster AS id, p.name FROM faces fc LEFT JOIN people p ON p.id = fc.cluster
        WHERE fc.cluster > 0 AND coalesce(p.hidden, 0) = 0 AND fc.fileid IN (SELECT n.id ${f})
        GROUP BY fc.cluster ORDER BY p.name IS NULL, count(DISTINCT fc.fileid) DESC, p.name`,
    );
    const album = 'n.id IN (SELECT fileid FROM album_files)';
    return {
      countries: suggest(q, 'country', scope, scopeArgs),
      cameraMakes: suggest(q, 'camera-make', scope, scopeArgs),
      people: people.filter((r) => r.name).map((r) => ({ id: toUuid('person', r.id), name: r.name })),
      hasUnnamedPeople: people.some((r) => !r.name),
      tags: all(
        w(['tagIds', 'tagId']),
        (f) => `SELECT t.id, t.name FROM tags t
          WHERE t.id IN (SELECT tag FROM tag_files WHERE fileid IN (SELECT n.id ${f})) ORDER BY t.name`,
      ).map((t) => ({ id: toUuid('tag', t.id), value: t.name })),
      ratings: all(w(['rating']), (f) => `SELECT DISTINCT ${EXIF('Rating')} AS v ${f} AND v > 0 ORDER BY v`).map((r) =>
        Number(r.v),
      ),
      mediaTypes: all(
        w(['type', 'mediaType']),
        (f) => `SELECT DISTINCT CASE m.isvideo WHEN 1 THEN 'VIDEO' ELSE 'IMAGE' END AS v ${f} ORDER BY v`,
      ).map((r) => r.v),
      hasFavorites: exists(['isFavorite'], 'n.favorite = 1'),
      hasAssetsInAlbum: exists(['isInAlbum', 'isNotInAlbum'], album),
      hasAssetsNotInAlbum: exists(['isInAlbum', 'isNotInAlbum'], `NOT ${album}`),
    };
  }

  const page = (b, def) => ({
    size: Math.min(1000, Math.max(1, Number(b.size) || def)),
    page: Math.max(1, Number(b.page) || 1),
  });
  const response = (rows, { size, page }) => {
    const items = rows.slice(0, size).map((r) => ctx.assetDtoFromRow(r));
    return {
      albums: { items: [], total: 0, count: 0, facets: [] },
      assets: {
        items,
        total: items.length,
        count: items.length,
        facets: [],
        nextPage: rows.length > size ? String(page + 1) : null,
      },
    };
  };

  A.post('/search/metadata', async (req) => {
    const b = await readJson(req);
    const pg = page(b, 250);
    const dir = b.order === 'asc' ? 'ASC' : 'DESC';
    const { from, args } = where(params(b));
    const rows = db
      .prepare(
        `SELECT DISTINCT ${ASSET_SELECT} ${from} ORDER BY m.datetaken ${dir}, n.id ${dir} LIMIT :lim OFFSET :off`,
      )
      .all({ ...args, lim: pg.size + 1, off: (pg.page - 1) * pg.size });
    return response(rows, pg);
  });

  /** Lens's best `limit` hits (fewer means there are no more), as fileids best first. */
  async function smartHits(b, limit) {
    if (ctx.lens?.state !== 'ready') throw new HttpError(503, 'Smart search is not available');
    const text = String(b.query ?? '').trim();
    if (!text) throw badRequest('Search text must not be empty');
    const { hits = [] } = await ctx.lens.post('/v1/search', { text, limit }, SEARCH_TIMEOUT);
    return hits.map((h) => Number(h.fileid));
  }
  const HITS = ' AND n.id IN (SELECT value FROM json_each(:qhits))';

  /** Filters drop hits, so lens is asked for more until the page is full, lens runs out, or MAX_HITS. */
  A.post('/search/smart', async (req) => {
    const b = await readJson(req);
    const pg = page(b, 100);
    const want = pg.page * pg.size + 1;
    for (let limit = Math.min(MAX_HITS, Math.max(500, want * 2)); ; limit = Math.min(MAX_HITS, limit * 4)) {
      const hits = await smartHits(b, limit);
      const { from, args } = where(params(b), [], HITS, { qhits: JSON.stringify(hits) });
      const ok = new Set(all({ from, args }, (f) => `SELECT DISTINCT n.id ${f}`).map((r) => r.id));
      const ranked = hits.filter((id) => ok.has(id));
      if (ranked.length < want && hits.length === limit && limit < MAX_HITS) continue;
      const ids = ranked.slice((pg.page - 1) * pg.size, want);
      const rows = new Map(
        db
          .prepare(
            `SELECT ${ASSET_SELECT} FROM media m JOIN nodes n ON n.id = m.id WHERE n.id IN (SELECT value FROM json_each(?))`,
          )
          .all(JSON.stringify(ids))
          .map((r) => [r.id, r]),
      );
      return response(
        ids.map((id) => rows.get(id)),
        pg,
      );
    }
  });

  A.post('/search/smart/facets', async (req) => {
    const b = await readJson(req);
    const q = params(b);
    const scope = [HITS, { qhits: JSON.stringify(await smartHits(b, MAX_HITS)) }];
    const w = where(q, [], ...scope);
    const timeBuckets = all(
      w,
      (f) => `SELECT strftime('%Y-%m-01', m.datetaken, 'unixepoch') AS timeBucket, count(DISTINCT n.id) AS count ${f}
        GROUP BY timeBucket ORDER BY timeBucket DESC`,
    );
    return {
      ...facets(q, ...scope),
      cities: suggest(q, 'city', ...scope),
      cameraModels: suggest(q, 'camera-model', ...scope),
      timeBuckets,
      total: timeBuckets.reduce((s, t) => s + t.count, 0),
    };
  });

  A.get('/search/suggestions', (req, _, q) => {
    const p = new URLSearchParams(q);
    p.delete('type');
    return suggest(p, q.get('type'));
  });
  A.get('/search/suggestions/filters', (req, _, q) => facets(q));

  /** Newest photo of each city. */
  A.get('/search/cities', () => {
    const w = where(new URLSearchParams({ visibility: 'timeline', withCoordinates: 'true' }));
    const addr = addresses(`SELECT n.id ${w.from}`, w.args);
    const cities = new Map();
    for (const { id } of all(w, (f) => `SELECT DISTINCT n.id, m.datetaken ${f} ORDER BY m.datetaken DESC, n.id DESC`)) {
      const city = split(addr.get(id) ?? []).city;
      if (city && !cities.has(city)) cities.set(city, id);
    }
    return [...cities.values()].map((id) => ctx.assetDto(id));
  });

  /** Admin areas by name; located at the photos taken there, else the centre of the area's bounding box. */
  A.get('/search/places', (req, _, q) => {
    const name = q.get('name')?.trim();
    if (!name) return [];
    let rows;
    try {
      rows = db
        .q(
          `SELECT osm_id, name, other_names FROM planet WHERE name LIKE :p OR other_names LIKE :o
           ORDER BY lower(name) = lower(:q) DESC, admin_level DESC, name LIMIT 20`,
        )
        .all({ p: `${name}%`, o: `%"${name}%`, q: name });
    } catch {
      return [];
    }
    const at = db.q(
      `SELECT avg(m.lat) AS lat, avg(m.lon) AS lon, min(m.id) AS file FROM places p JOIN media m ON m.id = p.fileid
       WHERE p.osm_id = ? AND m.lat IS NOT NULL`,
    );
    const box = (id) => {
      try {
        return db
          .q(
            `SELECT (t.minlat + t.maxlat) / 2 AS lat, (t.minlon + t.maxlon) / 2 AS lon
             FROM planet_geom g JOIN planet_rtree t ON t.id = g.id WHERE g.osm_id = ?
             ORDER BY (t.maxlat - t.minlat) * (t.maxlon - t.minlon) DESC LIMIT 1`,
          )
          .get(id);
      } catch {
        return null;
      }
    };
    return rows.flatMap((r) => {
      const label = tr(r);
      const pt = at.get(r.osm_id);
      const loc = pt?.file ? pt : box(r.osm_id);
      if (loc?.lat == null) return [];
      const names = pt?.file ? (addresses(':f', { f: pt.file }).get(pt.file) ?? []) : [];
      const up = names.slice(names.indexOf(label) + 1);
      return [
        {
          name: label,
          latitude: loc.lat,
          longitude: loc.lon,
          ...(up.length > 1 && { admin1name: up[0] }),
          ...(up.length && { admin2name: up.at(-1) }),
        },
      ];
    });
  });

  const markers = (w) => {
    const addr = addresses(`SELECT n.id ${w.from}`, w.args);
    return all(w, (f) => `SELECT DISTINCT n.id, m.lat, m.lon ${f}`).map((r) => ({
      id: toUuid('asset', r.id),
      lat: r.lat,
      lon: r.lon,
      ...(addr.has(r.id) ? split(addr.get(r.id)) : NO_ADDR),
    }));
  };

  // Single user: partners and shared albums add nothing
  A.get('/map/markers', (req, _, q) => {
    const p = new URLSearchParams({ withCoordinates: 'true' });
    if (q.get('isArchived') !== 'true') p.set('visibility', 'timeline');
    if (q.get('isFavorite')) p.set('isFavorite', q.get('isFavorite'));
    const after = Date.parse(q.get('fileCreatedAfter')) / 1000 || -Infinity;
    const before = Date.parse(q.get('fileCreatedBefore')) / 1000 || Infinity;
    return markers(where(p, [], ' AND m.epoch >= :qfa AND m.epoch < :qfb', { qfa: after, qfb: before }));
  });

  A.get('/gallery/map/markers', (req, _, q) => {
    const p = new URLSearchParams(q);
    p.set('withCoordinates', 'true');
    if (!p.has('visibility')) p.set('visibility', 'timeline');
    return markers(where(p));
  });
}
