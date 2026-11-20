import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { resources } from './resources.mjs';
import { APP_ROOT, cacheEnv, TOOLS } from './tools.mjs';

// The bundled Python must not load another Python's standard library or packages (also for setup-ai.mjs)
delete process.env.PYTHONHOME;
delete process.env.PYTHONPATH;

export const LENS_DIR = path.join(APP_ROOT, 'lens');
export const PYTHON_DIR = path.join(TOOLS, 'python');
export const PYTHON = path.join(PYTHON_DIR, process.platform === 'win32' ? 'python.exe' : path.join('bin', 'python3'));
export const MODELS_DIR = path.join(TOOLS, 'models');
/** Written by setup-ai.mjs once Python, packages and models are all in place; holds aiStamp(). */
export const READY_MARKER = path.join(PYTHON_DIR, '.frames-ai-ready');

/** The first search loads the search-only models, which can take minutes on a busy machine. */
export const SEARCH_TIMEOUT = 5 * 60_000;

/** Pinned checkpoints (see lens/README.md); shared by setup and runtime. */
export const PINS = {
  EMBEDDING_MODEL_ID: 'google/siglip2-base-patch16-256',
  EMBEDDING_MODEL_REVISION: '3f9f96cb90da5dbc758b01813f2f6f1aee24c1ab',
  SENTENCE_MODEL_ID: 'intfloat/multilingual-e5-small',
  SENTENCE_MODEL_REVISION: '614241f622f53c4eeff9890bdc4f31cfecc418b3',
  SCHEMA_MODEL_ID: 'fastino/gliner2.5-multi-v1',
  SCHEMA_MODEL_REVISION: 'a221b77a8baf4a613b8f8652661d41fa10a5641e',
  // InsightFace buffalo_l (SCRFD-10G + ArcFace R50); weights are non-commercial research use only
  FACE_DET_URL: 'https://huggingface.co/immich-app/buffalo_l/resolve/main/detection/model.onnx',
  FACE_DET_SHA: '5838f7fe053675b1c7a08b633df49e7af5495cee0493c7dcf6697200b85b5b91',
  FACE_REC_URL: 'https://huggingface.co/immich-app/buffalo_l/resolve/main/recognition/model.onnx',
  FACE_REC_SHA: '4c06341c33c2ca1f86781dab0e829f88ad5b64be9fba56e56bc9ebdefc619e43',
};

/** What setup-ai.mjs sets up for: the model pins and lens' packages. An update that changes them sets up again. */
export const aiStamp = () =>
  createHash('sha256')
    .update(JSON.stringify(PINS))
    .update(fs.readFileSync(path.join(LENS_DIR, 'pyproject.toml'), 'utf8').replaceAll('\r', ''))
    .digest('hex');

/** setup-ai.mjs finished for this version of Frames. */
export function aiInstalled() {
  try {
    return fs.readFileSync(READY_MARKER, 'utf8') === aiStamp();
  } catch {
    return false;
  }
}

/** Environment for the lens daemon (and for the model fetch during setup). */
export function lensEnv({ url, token, qdrantPath, offline = true }) {
  const { ai } = resources();
  const env = process.env;
  return {
    ...process.env,
    ...PINS,
    LENS_LOCAL: '1',
    NEXTCLOUD_URL: url,
    NC_USER: 'frames',
    NC_TOKEN: token,
    QDRANT_PATH: qdrantPath,
    MODEL_CACHE_DIR: MODELS_DIR,
    SCAN_INTERVAL: '600',
    // Sized to this machine (resources.mjs); an explicit environment value wins
    INDEX_BATCH_SIZE: env.INDEX_BATCH_SIZE ?? String(ai.batch.min),
    INDEX_BATCH_MAX: env.INDEX_BATCH_MAX ?? String(ai.batch.max),
    MEM_RESERVE_MB: env.MEM_RESERVE_MB ?? String(ai.reserveMb),
    TORCH_NUM_THREADS: env.TORCH_NUM_THREADS ?? String(ai.threads),
    FETCH_TIMEOUT: env.FETCH_TIMEOUT ?? String(ai.fetchTimeout),
    WARM_SEARCH: env.WARM_SEARCH ?? (ai.warmSearch ? '1' : '0'),
    PYTHONNOUSERSITE: '1',
    PYTHONUTF8: '1',
    ...cacheEnv(),
    // The daemon only calls Frames on 127.0.0.1: never through the user's (or Windows') proxy
    ...(offline && { HF_HUB_OFFLINE: '1', TRANSFORMERS_OFFLINE: '1', NO_PROXY: '127.0.0.1,localhost' }),
  };
}

const freePort = () =>
  new Promise((resolve, reject) => {
    const s = net.createServer().listen(0, '127.0.0.1', () => {
      const { port } = s.address();
      s.close(() => resolve(port));
    });
    s.on('error', reject);
  });

/** The lens daemon as a child process; it exits on its own when our stdin pipe closes. */
export class LensDaemon {
  state = 'stopped';
  error = '';

  constructor({ appUrl, token, dataDir, log = console.warn }) {
    Object.assign(this, { appUrl, token, dataDir, log });
  }

  static available() {
    return fs.existsSync(READY_MARKER) && fs.existsSync(PYTHON) && fs.existsSync(MODELS_DIR);
  }

  /** Resolves true once the daemon answers; false (with `error`) when it can't start. Never rejects. */
  async start() {
    const logPath = path.join(this.dataDir, 'lens', 'lens.log');
    try {
      this.port = await freePort();
      this.base = `http://127.0.0.1:${this.port}`;
      const qdrantPath = path.join(this.dataDir, 'lens', 'qdrant');
      fs.mkdirSync(qdrantPath, { recursive: true });
      const logFile = fs.openSync(logPath, 'a');
      this.state = 'starting';
      this.proc = spawn(
        PYTHON,
        [
          '-m',
          'uvicorn',
          'app:app',
          '--app-dir',
          LENS_DIR,
          '--host',
          '127.0.0.1',
          '--port',
          String(this.port),
          '--log-level',
          'warning',
        ],
        {
          cwd: LENS_DIR,
          env: lensEnv({ url: this.appUrl, token: this.token, qdrantPath }),
          stdio: ['pipe', logFile, logFile],
          windowsHide: true,
        },
      );
    } catch (e) {
      // e.g. Smart App Control or an antivirus blocking python.exe (spawn EPERM), or an unwritable data folder
      return this.fail(`AI engine could not start: ${e.message}`);
    }
    const died = (why) => this.state !== 'stopped' && this.fail(why);
    this.proc.on('error', (e) => died(`AI engine could not start: ${e.message}`));
    this.proc.on('exit', (code) => died(`AI engine exited (code ${code}); see ${logPath}`));
    process.once('exit', () => this.stop());
    for (let i = 0; i < 600 && this.state === 'starting'; i++) {
      await new Promise((r) => setTimeout(r, 1000));
      const h = await this.get('/v1/health').catch(() => null);
      if (h?.status === 'ok' && this.state === 'starting') this.state = 'ready';
    }
    if (this.state === 'starting') this.fail(`AI engine did not start in 10 minutes; see ${logPath}`);
    return this.state === 'ready';
  }

  fail(error) {
    Object.assign(this, { state: 'error', error });
    this.log(error);
    return false;
  }

  stop() {
    this.state = 'stopped';
    this.proc?.kill();
  }

  async req(method, p, body, timeout = 60_000) {
    const res = await fetch(this.base + p, {
      method,
      headers: { Authorization: `Bearer ${this.token}`, ...(body && { 'Content-Type': 'application/json' }) },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(timeout),
    });
    if (!res.ok) throw new Error(`lens ${method} ${p}: ${res.status} ${await res.text()}`);
    return res.json();
  }
  get = (p, timeout) => this.req('GET', p, undefined, timeout);
  post = (p, body, timeout) => this.req('POST', p, body, timeout);
}
