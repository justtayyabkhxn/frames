import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';

const GB = 1024 ** 3;
const sh = (cmd, args) => {
  const r = spawnSync(cmd, args, { windowsHide: true, encoding: 'utf8', timeout: 10_000 });
  return r.status === 0 ? r.stdout : '';
};
const vendorOf = (name) =>
  /nvidia|geforce|quadro|rtx/i.test(name)
    ? 'nvidia'
    : /amd|radeon/i.test(name)
      ? 'amd'
      : /intel/i.test(name)
        ? 'intel'
        : /apple/i.test(name)
          ? 'apple'
          : 'other';

/** GPUs as { name, vendor, vram (bytes, 0 if unknown/shared) }. */
function detectGpus() {
  const nvidia = sh('nvidia-smi', ['--query-gpu=name,memory.total', '--format=csv,noheader,nounits'])
    .trim()
    .split('\n')
    .filter(Boolean)
    .map((l) => {
      const [name, mib] = l.split(',').map((s) => s.trim());
      return { name, vendor: 'nvidia', vram: Number(mib) * 1024 ** 2 || 0 };
    });
  let others = [];
  if (process.platform === 'win32') {
    const out = sh('powershell.exe', [
      '-NoProfile',
      '-Command',
      'Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }',
    ]);
    others = out
      .split(/\r?\n/)
      .map((s) => s.trim())
      .filter(Boolean)
      .map((name) => ({ name, vendor: vendorOf(name), vram: 0 }));
  } else if (process.platform === 'darwin') {
    others = [{ name: 'Apple GPU', vendor: 'apple', vram: 0 }];
  } else {
    const ids = { '0x10de': 'nvidia', '0x1002': 'amd', '0x8086': 'intel' };
    const read = (f) => fs.readFileSync(f, 'utf8').trim();
    try {
      others = fs
        .readdirSync('/sys/class/drm')
        .filter((d) => /^card\d+$/.test(d))
        .map((d) => ids[read(`/sys/class/drm/${d}/device/vendor`)] ?? 'other')
        .map((vendor) => ({ name: vendor, vendor, vram: 0 }));
    } catch {}
  }
  return [...nvidia, ...others.filter((g) => !(g.vendor === 'nvidia' && nvidia.length))];
}

/** Video decoders to try, best first, for the GPUs present. */
function hwaccelCandidates(gpus) {
  const v = new Set(gpus.map((g) => g.vendor));
  if (process.platform === 'darwin') return ['videotoolbox'];
  const list = [];
  if (v.has('nvidia')) list.push('cuda');
  if (process.platform === 'win32' && (v.has('amd') || v.has('intel') || v.has('nvidia'))) list.push('d3d11va');
  if (process.platform === 'linux' && (v.has('amd') || v.has('intel'))) list.push('vaapi');
  return list;
}

/** First hardware decoder whose device ffmpeg can actually open, or null; FRAMES_HWACCEL=off disables it. */
export function probeHwaccel(ffmpeg, gpus) {
  if (process.env.FRAMES_HWACCEL === 'off') return null;
  for (const hw of hwaccelCandidates(gpus)) {
    const r = spawnSync(
      ffmpeg,
      [
        '-v',
        'error',
        '-init_hw_device',
        `${hw}=hw`,
        '-f',
        'lavfi',
        '-i',
        'nullsrc=s=64x64',
        '-frames:v',
        '1',
        '-f',
        'null',
        '-',
      ],
      {
        windowsHide: true,
        timeout: 10_000,
      },
    );
    if (r.status === 0) return hw;
  }
  return null;
}

/**
 * Work limits per tier: each pool runs `min` jobs whenever memory allows and grows towards `max`
 * while free RAM covers another job. Memory binds first: the AI engine keeps ~2-3 GB of models resident.
 */
const TIERS = {
  low: {
    ffmpegJobs: [2, 4],
    ffmpegThreads: 2,
    videoJobs: [1, 3],
    aiBatch: [2, 8],
    aiCpuShare: 0.5,
    fetchTimeout: 180,
    warmSearch: false,
    reserveMb: 900,
  },
  medium: {
    ffmpegJobs: [4, 8],
    ffmpegThreads: 3,
    videoJobs: [2, 4],
    aiBatch: [4, 16],
    aiCpuShare: 0.75,
    fetchTimeout: 90,
    warmSearch: true,
    reserveMb: 1200,
  },
  high: {
    ffmpegJobs: [8, 12],
    ffmpegThreads: 4,
    videoJobs: [4, 6],
    aiBatch: [8, 32],
    aiCpuShare: 0.75,
    fetchTimeout: 60,
    warmSearch: true,
    reserveMb: 1500,
  },
};

const tierFor = (ramGb) => (ramGb < 12 ? 'low' : ramGb < 24 ? 'medium' : 'high');

let cached;
/** Detected hardware and the limits derived from it; FRAMES_PROFILE=low|medium|high overrides the tier. */
export function resources() {
  if (cached) return cached;
  const ram = os.totalmem();
  const cpus = os.availableParallelism?.() ?? os.cpus().length;
  const gpus = detectGpus();
  const forced = process.env.FRAMES_PROFILE;
  const tier = TIERS[forced] ? forced : tierFor(ram / GB);
  const t = TIERS[tier];
  const clamp = (n) => Math.max(1, Math.min(n, cpus));
  const range = ([min, max]) => ({ min: clamp(min), max: clamp(max) });
  cached = {
    ram,
    cpus,
    gpus,
    tier,
    hwaccel: null, // set by findFfmpeg once it knows which ffmpeg to probe
    ffmpegJobs: range(t.ffmpegJobs),
    ffmpegThreads: clamp(t.ffmpegThreads),
    videoJobs: range(t.videoJobs),
    reserve: t.reserveMb * 1024 ** 2,
    ai: {
      batch: { min: t.aiBatch[0], max: t.aiBatch[1] },
      reserveMb: t.reserveMb,
      threads: Math.max(2, Math.floor(cpus * t.aiCpuShare)),
      fetchTimeout: t.fetchTimeout,
      warmSearch: t.warmSearch,
    },
  };
  return cached;
}

/** Memory one more ffmpeg job can take: measured ~0.5 GB decoding 4K HEVC with 2 threads. */
export const FFMPEG_JOB = 600 * 1024 ** 2;

export function describe(r) {
  const gpu = r.gpus.map((g) => g.name + (g.vram ? ` ${(g.vram / GB).toFixed(0)} GB` : '')).join(', ') || 'none found';
  return [
    `${(r.ram / GB).toFixed(1)} GB RAM, ${r.cpus} CPU threads, GPU: ${gpu}`,
    `${r.tier} profile: ${r.ffmpegJobs.min}-${r.ffmpegJobs.max} ffmpeg jobs x ${r.ffmpegThreads} threads, ` +
      `video decode: ${r.hwaccel ?? 'CPU'}, AI batch ${r.ai.batch.min}-${r.ai.batch.max}, all scaled to free RAM`,
  ];
}

/**
 * Concurrency limiter that follows free memory: up to `min` jobs run while the system keeps `reserve`
 * bytes free, and more (up to `max`) while it also has `perJob` spare for each extra one. One job always
 * may run, so work progresses. Urgent jobs (what the user is looking at) go ahead of background work.
 */
export function pool({ min, max }, reserve = 0, perJob = 0) {
  let active = 0;
  let timer = null;
  const queue = [];
  const room = () => {
    if (active === 0) return true;
    const free = os.freemem() - reserve;
    return free > 0 && (active < min || (active < max && free > perJob));
  };
  const next = () => {
    while (queue.length) {
      if (!room()) {
        if (active < max) timer ??= setTimeout(() => ((timer = null), next()), 500);
        return;
      }
      active++;
      const { fn, resolve, reject } = queue.shift();
      fn()
        .then(resolve, reject)
        .finally(() => {
          active--;
          next();
        });
    }
  };
  return (fn, { urgent = false } = {}) =>
    new Promise((resolve, reject) => {
      queue[urgent ? 'unshift' : 'push']({ fn, resolve, reject });
      next();
    });
}
