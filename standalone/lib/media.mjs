import { badRequest, HttpError, notFound, sendFile } from './http.mjs';
import { Vod } from './media-vod.mjs';

/** HLS video streaming; shipped Android builds play videos from here. */
export function registerMedia(router, ctx) {
  const vod = ctx.ff ? new Vod(ctx) : null;

  router.add('GET', '/apps/memories/api/video/transcode/:client/:fileid/:file', async (req, res, params, url) => {
    const n = ctx.lib.mustNode(params.fileid);
    if (!n.mime?.startsWith('video/')) throw badRequest('Not a video');
    if (!vod) throw new HttpError(503, 'ffmpeg not available');
    const { file } = params;
    const p = url.searchParams;
    const codecs = (p.get('codecs') ?? '').split(',').filter(Boolean);
    if (file.endsWith('.m3u8')) {
      const query = p.get('codecs') ? `?${new URLSearchParams({ codecs: p.get('codecs') })}` : '';
      res.writeHead(200, { 'Content-Type': 'application/vnd.apple.mpegurl', 'Cache-Control': 'no-store' });
      return res.end(await vod.playlist(n, codecs, file, query));
    }
    let m;
    if ((m = /^([a-z0-9]+)-init\.mp4$/.exec(file)))
      return sendFile(req, res, await vod.init(n, codecs, m[1]), { type: 'video/mp4', cache: 'no-store' });
    if ((m = /^([a-z0-9]+)-(\d+)\.m4s$/.exec(file)))
      return sendFile(req, res, await vod.segment(n, codecs, m[1], Number(m[2])), {
        type: 'video/iso.segment',
        cache: 'no-store',
      });
    throw notFound();
  });
}
