import { notFound } from './http.mjs';
import { createTiles } from './map-tiles.mjs';
import { createPlaces } from './places-data.mjs';

/** Offline place names (addresses, places search data) and the basemap tiles Gallery and the Android app draw. */
export function registerMap(router, ctx) {
  const places = createPlaces(ctx);
  const tiles = createTiles(ctx, places);

  const tile = (req, res, params) => {
    const [z, x, y] = [params.z, params.x, params.y].map(Number);
    if (![z, x, y].every(Number.isInteger) || z < 0 || z > 20) throw notFound();
    const { buf, maxAge } = tiles.get(z, x, y);
    res.writeHead(200, {
      'Content-Type': 'image/png',
      'Content-Length': buf.length,
      'Cache-Control': `private, max-age=${maxAge}`,
    });
    res.end(buf);
  };
  router.add('GET', '/api/map/tiles/:z/:x/:y.png', tile);
  // Shipped Android builds ask here
  router.add('GET', '/apps/memories/api/map/tiles/:z/:x/:y.png', tile);

  ctx.placesGis = () => (places.ready() ? 1 : -1);
  ctx.addressOf = (fileid) => places.addressOf(fileid);
  const tick = () =>
    places
      .setup()
      .then(places.sync)
      .catch((e) => console.warn(`Places sync failed (will retry): ${e.message}`));
  ctx.onIndexed = () => void tick();

  setTimeout(tick, 2000).unref();
  setInterval(tick, 60_000).unref();
}
