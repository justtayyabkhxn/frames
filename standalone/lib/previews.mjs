import fs from 'node:fs';
import path from 'node:path';
import { resources } from './resources.mjs';
import { exiftool } from './tools.mjs';

const FIT = [256, 512, 1024, 2048, 4096];
const SQUARE = [64, 128, 256, 512, 1024];
const BASE = 1024;
const SCREEN = 2048;

/** Cache key of the tier serving request (x, y); non-positive sizes mean the largest screen preview. */
export function previewKey(x, y, square) {
  const need = Math.max(x, y);
  const tiers = square ? SQUARE : FIT;
  const t = tiers.find((s) => s >= (need > 0 ? need : SCREEN)) ?? tiers.at(-1);
  return `${square ? 's' : 'f'}${t}`;
}

const fitFilter = (t) => `scale=w=min(${t}\\,iw):h=min(${t}\\,ih):force_original_aspect_ratio=decrease`;
const sqFilter = (t) => `scale=w=${t}:h=${t}:force_original_aspect_ratio=increase,crop=${t}:${t}`;

/** Concurrency limiter. */
export function limiter(n) {
  let active = 0;
  const queue = [];
  const next = () => {
    if (active >= n || !queue.length) return;
    active++;
    const { fn, resolve, reject } = queue.shift();
    fn()
      .then(resolve, reject)
      .finally(() => {
        active--;
        next();
      });
  };
  return (fn) => new Promise((resolve, reject) => (queue.push({ fn, resolve, reject }), next()));
}

export class Previews {
  constructor({ dir, ff, et }) {
    this.dir = dir;
    this.ff = ff;
    this.et = et;
    this.limit = limiter(resources().ffmpegJobs.max);
    this.pending = new Map();
    // id -> when its file last failed to decode: retried after a while (an offline file comes back), not per request
    this.failed = new Map();
  }

  file(id, key) {
    return path.join(this.dir, String(id).slice(-2), `${id}-${key}.jpg`);
  }

  /** Delete every cached preview of one id or an array of ids (one folder listing per bucket, however many). */
  remove(ids) {
    for (const [bucket, list] of Map.groupBy([ids].flat().map(String), (id) => id.slice(-2))) {
      for (const id of list) this.failed.delete(id);
      const d = path.join(this.dir, bucket);
      if (!fs.existsSync(d)) continue;
      const want = new Set(list.map((id) => `${id}-`));
      for (const f of fs.readdirSync(d))
        if (want.has(f.slice(0, f.indexOf('-') + 1)))
          try {
            fs.rmSync(path.join(d, f), { force: true });
          } catch {} // open elsewhere (Windows won't delete it): skipped, and overwritten by the next generate
    }
  }

  /** ffmpeg args to read one frame of `src` (a bit into videos, avoiding black first frames). */
  input(src, video, hw = true) {
    return ['-v', 'error', '-y', ...this.ff.input(src, { video, seek: video ? 1 : undefined, hw })];
  }

  /** Index-time generation: base (fit 1024) + timeline sizes in one decode; `urgent` when a viewer waits on it. */
  async generate(id, src, video, urgent = false) {
    if (!this.ff) return false;
    fs.mkdirSync(path.dirname(this.file(id, 'b')), { recursive: true });
    const outs = [
      ['base', fitFilter(BASE)],
      ['f512', fitFilter(512)],
      ['s256', sqFilter(256)],
    ];
    const graph =
      `[0:v]split=${outs.length}${outs.map((_, i) => `[i${i}]`).join('')};` +
      outs.map(([, f], i) => `[i${i}]${f}[o${i}]`).join(';');
    const args = (s, v, hw) => [
      ...this.input(s, v, hw),
      '-filter_complex',
      graph,
      ...outs.flatMap(([k], i) => ['-map', `[o${i}]`, '-frames:v', '1', '-q:v', '3', this.file(id, k)]),
    ];
    const ff = (a) => this.ff.run(a, { urgent });

    let r = await ff(args(src, video));
    if (r.code !== 0 && video) r = await ff(args(src, true, false)); // GPU decoder refused this codec
    if (r.code !== 0 && video) r = await ff(args(src, false)); // shorter than 1s
    if (r.code !== 0 && !video) {
      // RAW / unsupported HEIC: use the camera's embedded preview
      const tmp = this.file(id, 'embedded');
      for (const tag of ['-JpgFromRaw', '-PreviewImage', '-ThumbnailImage']) {
        const { out } = await exiftool(this.et, ['-b', tag, src]);
        if (!out.length) continue;
        fs.writeFileSync(tmp, out);
        r = await ff(args(tmp, false));
        if (r.code === 0) break;
      }
      fs.rmSync(tmp, { force: true });
    }
    if (r.code !== 0) for (const [k] of outs) fs.rmSync(this.file(id, k), { force: true });
    return r.code === 0;
  }

  /** Path of a cached preview for request (x, y, a), generating it if needed. */
  async get(id, src, video, x, y, square) {
    const key = previewKey(x, y, square);
    const t = Number(key.slice(1));
    const out = this.file(id, key);
    if (fs.existsSync(out)) return out;
    if (Date.now() - (this.failed.get(String(id)) ?? 0) < 10 * 60_000) return null;

    const job = `${id}-${key}`;
    if (!this.pending.has(job)) {
      this.pending.set(
        job,
        this.limit(async () => {
          const base = this.file(id, 'base');
          if (!fs.existsSync(base)) await this.generate(id, src, video, true);
          if (fs.existsSync(out)) return;
          const from = t <= BASE && fs.existsSync(base) ? base : src;
          const useVideo = from === src && video;
          fs.mkdirSync(path.dirname(out), { recursive: true });
          const r = await this.ff.run(
            [
              ...this.input(from, useVideo),
              '-vf',
              square ? sqFilter(t) : fitFilter(t),
              '-frames:v',
              '1',
              '-q:v',
              '3',
              out,
            ],
            { urgent: true },
          );
          // Original not decodable by ffmpeg (RAW/HEIC): best effort from base
          if (r.code !== 0 && from !== base && fs.existsSync(base)) fs.copyFileSync(base, out);
          if (!fs.existsSync(out)) this.failed.set(String(id), Date.now());
        }).finally(() => this.pending.delete(job)),
      );
    }
    await this.pending.get(job);
    return fs.existsSync(out) ? out : null;
  }
}
