// Terminal look of Frames' launcher and installer: gradient banner, step headers, live progress, and the card
// pinned at the bottom of the console window (redrawn in place, logs scroll above it).
// Child processes report downloads as "Progress <done> of <total>" lines (pip's --progress-bar raw format);
// runLive() turns those into bars, so every download looks the same whoever does it.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { emitKeypressEvents } from 'node:readline';
import { format, stripVTControlCharacters } from 'node:util';
import { showKey } from './lan.mjs';

const tty = process.stdout.isTTY;
/** A console that allows cursor movement: card, keys, window title. Piped output and TERM=dumb get plain lines. */
export const live = tty && process.env.TERM !== 'dumb';
// Node's color depth honors NO_COLOR, FORCE_COLOR=0 and TERM=dumb
const color = tty && process.stdout.hasColors();
const esc = (code) => (s) => (color ? `\x1b[${code}m${s}\x1b[0m` : String(s));
export const c = {
  dim: esc('2'),
  bold: esc('1'),
  green: esc('38;2;80;250;123'),
  cyan: esc('38;2;0;229;255'),
  pink: esc('38;2;255;92;205'),
  yellow: esc('38;2;255;214;102'),
  red: esc('38;2;255;85;85'),
};
const rgb = ([r, g, b], s) => (color ? `\x1b[38;2;${r};${g};${b}m${s}` : s);
const mix = (a, b, t) => a.map((x, i) => Math.round(x + (b[i] - x) * t));
const GRADIENT = [
  [0, 229, 255],
  [124, 92, 255],
  [255, 92, 205],
];
const shade = (t) => (t < 0.5 ? mix(GRADIENT[0], GRADIENT[1], t * 2) : mix(GRADIENT[1], GRADIENT[2], t * 2 - 1));
const gradient = (line, width) =>
  [...line].map((ch, i) => (ch === ' ' ? ch : rgb(shade(i / width), ch))).join('') + (color ? '\x1b[0m' : '');

// Characters a console draws two columns wide (CJK, full-width forms, emoji)
const WIDE = /[ᄀ-ᅟ⺀-〾ぁ-꓏가-힣豈-﫿︰-﹏＀-｠￠-￦\u{1f300}-\u{1f64f}\u{1f900}-\u{1f9ff}\u{20000}-\u{3fffd}]/u;
export const width = (s) => [...stripVTControlCharacters(s)].reduce((w, ch) => w + (WIDE.test(ch) ? 2 : 1), 0);
/** A styled line cut to n columns; escape sequences pass through uncounted. */
export function clip(s, n) {
  let w = 0;
  let out = '';
  // eslint-disable-next-line no-control-regex
  for (const part of s.split(/(\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\))/))
    if (part[0] === '\x1b') out += part;
    else
      for (const ch of part) {
        if ((w += WIDE.test(ch) ? 2 : 1) > n) return out + (out.includes('\x1b') ? '\x1b[0m' : '');
        out += ch;
      }
  return out;
}

export const BANNER = fs.readFileSync(path.join(import.meta.dirname, '..', 'banner.txt'), 'utf8').replace(/\s+$/, '');

export function banner() {
  if (process.env.FRAMES_BANNER_SHOWN) return;
  const lines = BANNER.split(/\r?\n/);
  const width = Math.max(...lines.map((l) => l.length));
  console.log(`\n${lines.map((l) => `  ${c.bold(gradient(l, width))}`).join('\n')}\n`);
  console.log(
    `  ${c.green(c.bold('photos  ·  people  ·  places'))}   ${c.dim('your whole library, offline on this PC')}\n`,
  );
}

/** ` ━━ left ━━━━━━ right`, at most 79 columns. */
export const rule = (left, right = '', w = Math.min(78, (process.stdout.columns || 80) - 1)) => {
  const head = ` ${c.pink('━━')} ${left} `;
  const tail = right ? ` ${c.dim(right)}` : '';
  return `${head}${c.pink('━'.repeat(Math.max(4, w - width(head) - width(tail))))}${tail}`;
};

/** The "Frames is running" panel of a start without a console card (piped output): where to open it. */
export function readyPanel({ title, local, ips, port, key, root }) {
  const row = (label, value) => console.log(`   ${c.dim(label.padEnd(14))}${value}`);
  console.log(`\n${rule(`${c.green('●')} ${c.bold(title)}`)}\n`);
  row('On this PC', c.cyan(local));
  if (key) {
    row('On your phone', ips[0] ? c.cyan(`http://${ips[0]}:${port}`) : c.dim('no network address found'));
    for (const ip of ips.slice(1)) row('', c.dim(`http://${ip}:${port}`));
    row('Pairing code', c.bold(c.yellow(showKey(key))));
    console.log(`\n   ${c.dim("Phone can't connect? Allow Node.js on private networks in Windows Firewall.")}`);
  } else row('On your phone', c.dim('off (started with --local)'));
  console.log();
  row('Photo folder', root);
  console.log(`   ${c.dim('Other folder: --dir "D:\\Photos" · This PC only: --local · Stop: Ctrl+C')}\n`);
}

export const step = (n, total, title) => console.log(`\n${rule(`${c.cyan(`[${n}/${total}]`)} ${c.bold(title)}`)}`);
export const ok = (msg) => console.log(`   ${c.green('√')} ${msg}`);
export const info = (msg) => console.log(`   ${c.dim('·')} ${c.dim(msg)}`);
export const warn = (msg) => console.log(`   ${c.yellow('!')} ${msg.replace(/\n\s*/g, '\n     ')}`);

const MB = 1024 * 1024;
export const size = (n) => (n >= 1024 * MB ? `${(n / 1024 / MB).toFixed(2)} GB` : `${(n / MB).toFixed(1)} MB`);
export const elapsed = (ms) => {
  const s = Math.round(ms / 1000);
  const m = Math.floor(s / 60);
  if (s < 60) return `${s}s`;
  if (m < 60) return `${m}m${String(s % 60).padStart(2, '0')}s`;
  return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}m`;
};
// Only glyphs that both Cascadia (Windows Terminal) and Consolas (classic console) have
const SPIN = ['●··', '·●·', '··●', '·●·'];
export const spin = () => c.cyan(SPIN[Math.floor(Date.now() / 250) % SPIN.length]);
const fit = (s, n) => (s.length > n ? `${s.slice(0, Math.max(0, n - 1))}…` : s);

export function bar(pct, width = 26) {
  const full = Math.round(pct * width);
  return (
    [...Array(width)]
      .map((_, i) => (i < full ? rgb(shade(i / width), '█') : color ? '\x1b[38;2;70;70;90m░' : '░'))
      .join('') + (color ? '\x1b[0m' : '')
  );
}

let state = '|0|0';
/** Window title, and the taskbar and tab progress of Windows Terminal (0 off, 1 percent, 2 error, 3 pulsing). */
export function progress(text = '', mode = 0, pct = 0) {
  if (!live || `${text}|${mode}|${pct}` === state) return;
  state = `${text}|${mode}|${pct}`;
  process.title = text ? `Frames · ${text}` : 'Frames';
  // Classic consoles ignore it; elsewhere (TERM_PROGRAM: VS Code, WezTerm, mintty) OSC 9 can mean a notification
  if (process.platform === 'win32' && !process.env.TERM_PROGRAM) process.stdout.write(`\x1b]9;4;${mode};${pct}\x07`);
}
if (live) process.once('exit', () => (progress(), process.stdout.write('\x1b[?25h')));

let current = null;
/**
 * Lines pinned at the bottom of the console, redrawn in place: only changed lines are written, never into the
 * last column. While it is up, console output scrolls above it as "   14:09 · text" (! warnings, × errors).
 */
export function card(render, out = process.stdout) {
  let shown = [];
  let cols = 0;
  let logs = '';
  let queued = null;
  const orig = {};
  const time = () => new Date().toTimeString().slice(0, 5);
  const self = {
    task: '',
    paint() {
      const w = out.columns || 80;
      const h = out.rows || 24;
      const lines = [...render(w, h - 1), ...(self.task ? [self.task] : [])].slice(-(h - 1)).map((l) => clip(l, w - 1));
      let s = '';
      if (logs || w !== cols || lines.length !== shown.length) {
        // The rows the card took, at today's width: a resize may have reflowed it
        const up = shown.reduce((n, l) => n + Math.max(1, Math.ceil(width(l) / w)), 0) - 1;
        s = `\r${up > 0 ? `\x1b[${up}A` : ''}\x1b[0J${logs}${lines.join('\n')}`;
      } else
        for (const [i, l] of lines.entries())
          if (l !== shown[i]) {
            const n = lines.length - 1 - i;
            s += n ? `\x1b[${n}A\r${l}\x1b[K\x1b[${n}B` : `\r${l}\x1b[K`;
          }
      // Synchronized output (Windows Terminal draws each repaint at once; the classic console ignores it)
      if (s) out.write(`\x1b[?2026h\x1b[?25l${s}\x1b[?2026l`);
      [shown, cols, logs] = [lines, w, ''];
    },
    print(text) {
      logs += `${text}\n`;
      queued ??= setImmediate(() => ((queued = null), self.paint()));
    },
    /** Replace the card with its last lines and hand the console back. */
    stop(last = []) {
      clearInterval(timer);
      clearImmediate(queued);
      out.off?.('resize', self.paint);
      Object.assign(console, orig);
      render = () => last;
      self.task = '';
      cols = 0;
      self.paint();
      out.write(`${last.length ? '\n' : ''}\x1b[?25h`);
      current = null;
      self.paint = self.print = () => {};
    },
  };
  for (const [m, mark] of [
    ['log', c.dim('·')],
    ['info', c.dim('·')],
    ['warn', c.yellow('!')],
    ['error', c.red('×')],
  ]) {
    orig[m] = console[m];
    console[m] = (...a) =>
      self.print(
        `   ${c.dim(time())} ${mark} ${format(...a)
          .trimStart()
          .replace(/\n/g, '\n           ')}`,
      );
  }
  const timer = setInterval(self.paint, 250);
  out.on?.('resize', self.paint);
  current = self;
  self.paint();
  return self;
}

// Turns QuickEdit off in the classic console, where a click into the window pauses all output (and with it
// Frames). PowerShell opens CONIN$ itself and never reads our stdin, so raw input stays on.
const QUICK_EDIT_OFF = `$ProgressPreference = 'SilentlyContinue'; $k = Add-Type -Name Q -Namespace F -PassThru -MemberDefinition '[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr CreateFileW(string n, int a, int s, IntPtr p, int c, int f, IntPtr t); [DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out int m); [DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, int m);'; $h = $k::CreateFileW('CONIN$', 0xC0000000, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero); $m = 0; if ($k::GetConsoleMode($h, [ref]$m)) { $null = $k::SetConsoleMode($h, ($m -bor 0x1A0) -band -bnot 0x40) }`;
export const powershell = (script) => [
  '-NoProfile',
  '-NonInteractive',
  '-EncodedCommand',
  Buffer.from(script, 'utf16le').toString('base64'),
];

let onKey = null;
/**
 * Single keys, from raw console input: Ctrl+C arrives as a key, not as a signal to every program on the console,
 * so cmd.exe never asks "Terminate batch job (Y/N)?". Later calls swap the handler. False without a console.
 */
export function keys(fn) {
  if (!live || !process.stdin.isTTY) return false;
  if (!onKey) {
    emitKeypressEvents(process.stdin);
    process.stdin.setRawMode(true).on('keypress', (s, k) => onKey(s, k ?? {}));
    process.once('exit', () => process.stdin.setRawMode(false));
    if (process.platform === 'win32' && !process.env.WT_SESSION)
      spawn('powershell.exe', powershell(QUICK_EDIT_OFF), { stdio: 'ignore' })
        .on('error', () => {})
        .on('exit', reraw)
        .unref();
  }
  onKey = fn;
  return true;
}

/** Raw input again, after a program that shares this console may have changed its mode. */
export function reraw() {
  if (!process.stdin.isRaw) return;
  // Reading stops a tick after pause(); libuv skips setting the mode it thinks is on, so toggle it while not reading
  process.stdin.pause();
  setImmediate(() => (process.stdin.setRawMode(false).setRawMode(true), process.stdin.resume()));
}

const AI_STAGE = {
  reading: 'reading photos',
  objects: 'recognising objects & scenes',
  faces: 'finding faces',
  places: 'naming places',
};
/** What the AI engine is doing, in the web status pill's words. */
export const aiDoing = (ai) => AI_STAGE[ai.stage] ?? 'looking at photos';
export const n = (x = 0) => x.toLocaleString();
/** The QR code fits beside the dashboard's info. */
export const qrFits = (qr, cols, rows) => !!qr && cols >= width(qr[0]) + 58 && rows >= qr.length + 6;

/**
 * The running window's card, from a model: { title, busy, up, local, phone, code, lanOff, root, status (null: no
 * library rows), left, totals, phones, qr, keys }. Beside the QR code each detail gets its own line.
 */
export function dashboard(m, cols, rows) {
  const s = m.status;
  const ai = s?.ai ?? {};
  const qr = qrFits(m.qr, cols, rows) ? m.qr : null;
  const row = (label, value) => `${c.dim(label.padEnd(10))}${value}`;
  const status = (label, [what, ...more]) =>
    (qr ? [what, ...more.map(c.dim)] : [[what, ...more.map(c.dim)].join(c.dim(' · '))]).map((l, i) =>
      row(i ? '' : label, l),
    );
  const pct = s?.total ? s.done / s.total : 0;
  const library = !s
    ? []
    : s.phase === 'scanning'
      ? [`${spin()} scanning folders`, `${n(s.found)} found`]
      : s.phase === 'indexing'
        ? [
            `${bar(pct, 14)} ${c.bold(`${Math.round(pct * 100)}%`.padStart(4))}  ${n(s.done)} / ${n(s.total)} new`,
            ...(m.left ? [m.left] : []),
          ]
        : s.error
          ? [c.red(`× scan stopped: ${s.error}`)]
          : [`${c.green('√')} up to date`, ...(m.totals ? [m.totals] : [])];
  // The web status pill's words and done counts
  const aiRow = {
    starting: [`${spin()} starting`],
    indexing: [`${spin()} ${aiDoing(ai)}`, `${n(ai.indexed)} done · ${n(ai.faces)} faces`],
    ready: [`${c.green('√')} ready`, ...(ai.people ? [`${n(ai.people)} people`] : [])],
    error: [c.red(`× ${ai.error || 'stopped'}`)],
  }[ai.state] ?? [c.dim('off')];
  const info = [
    row('This PC', c.cyan(m.local)),
    row('Phone', m.phone ? c.cyan(m.phone) : c.dim(m.lanOff)),
    ...(m.code ? [row('Code', c.bold(c.yellow(m.code)))] : []),
    row('Folder', m.root ?? ''),
    ...(s ? [...status('Library', library), ...status('AI', aiRow)] : []),
    ...(m.phones?.length ? (qr ? m.phones : [m.phones.join('   ')]).map((p, i) => row(i ? '' : 'Phones', p)) : []),
  ];
  const tip = ['', c.dim('Scan the code with the Frames app'), c.dim("or your phone's camera (same Wi-Fi).")];
  const body = qr ? qr.map((q, i) => `   ${q}   ${[...info, ...tip][i - 1] ?? ''}`) : info.map((l) => `   ${l}`);
  const keys = m.keys.map(([k, v]) => (k ? `${c.bold(c.cyan(k))} ${c.dim(v)}` : c.dim(v))).join('  ');
  return [rule(`${m.busy ? spin() : c.green(' ● ')} ${c.bold(m.title)}`, m.up, cols - 1), ...body, '', `   ${keys}`];
}

/** One live status line: spinner + label, or a progress bar while a download reports "Progress a of b". */
export class Live {
  constructor() {
    this.label = '';
    this.prog = null;
    this.t0 = Date.now();
    this.frame = 0;
    if (live) this.timer = setInterval(() => this.draw(), 100);
  }
  text(line) {
    const m = /^Progress (\d+) of (\d+)/.exec(line);
    if (m) return this.progress(+m[1], +m[2]);
    const pct = /(\d{1,3})%\|/.exec(line); // tqdm (Hugging Face model downloads)
    if (pct) {
      this.prog = { pct: +pct[1] / 100, info: line.split('|').at(-1).trim() };
      return;
    }
    this.label = line.trim();
    this.prog = null;
  }
  progress(done, total) {
    const now = Date.now();
    const p = this.prog?.total === total ? this.prog : { total, start: now, startDone: done };
    const rate = (done - p.startDone) / Math.max(0.001, (now - p.start) / 1000);
    const eta = rate > 0 ? elapsed(((total - done) / rate) * 1000) : '…';
    this.prog = {
      ...p,
      pct: total ? done / total : 0,
      info: `${size(done)} / ${size(total)}  ${size(rate)}/s  ETA ${eta}`,
    };
    if (done >= total && total) {
      this.clear();
      ok(`${fit(this.label.replace(/^\s*Downloading\s+/, ''), 60)} ${c.dim(size(total))}`);
      this.prog = null;
    }
  }
  draw() {
    if (!live) return;
    const cols = process.stdout.columns || 100;
    const spin = c.cyan(SPIN[this.frame++ % SPIN.length]);
    const time = c.dim(elapsed(Date.now() - this.t0));
    const name = fit(this.label.replace(/^\s*Downloading\s+/, '').replace(/\s+\(.*\)$/, ''), 18).padEnd(18);
    const line = this.prog
      ? `   ${spin} ${name} ${bar(this.prog.pct, 20)} ${c.bold(`${String(Math.round(this.prog.pct * 100)).padStart(3)}%`)} ${c.dim(fit(this.prog.info ?? '', cols - 56))}`
      : `   ${spin} ${time} ${c.dim(fit(this.label, cols - 16))}`;
    // Under a card (a download while Frames runs) it is the card's task line
    if (current) current.task = line;
    else process.stdout.write(`\r\x1b[2K${clip(line, cols - 1)}`);
  }
  clear() {
    if (current) current.task = '';
    else if (live) process.stdout.write('\r\x1b[2K');
  }
  stop() {
    clearInterval(this.timer);
    this.clear();
  }
}

/** For setup scripts: a failure ends in one "Error: ..." line (which runLive reports), not a stack trace. */
export function cli() {
  process.on('uncaughtException', (e) => {
    console.error(`Error: ${e.message}`);
    process.exit(1);
  });
}

/**
 * Run a command with its output shown as one live line (and kept in `log`).
 * Resolves when it exits 0; otherwise rejects with its "Error: ..." line, or prints its last lines.
 */
export function runLive(cmd, args, { env, cwd, log, shell } = {}) {
  return new Promise((resolve, reject) => {
    const line = new Live();
    const out = log ? fs.createWriteStream(log, { flags: 'a' }) : null;
    const tail = [];
    const p = spawn(cmd, args, { env, cwd, shell, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
    for (const s of [p.stdout, p.stderr]) {
      let rest = '';
      // Decoded as one stream: a character split across two chunks stays whole
      s.setEncoding('utf8');
      s.on('data', (d) => {
        out?.write(d);
        const parts = (rest + d).split(/[\r\n]+/);
        rest = parts.pop();
        // eslint-disable-next-line no-control-regex
        for (const l of parts.map((x) => x.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '')).filter((x) => x.trim())) {
          if (l.trim().startsWith('√')) {
            // A finished item of the step stays on screen
            line.clear();
            console.log(`   ${c.green('√')}${l.trim().slice(1)}`);
            continue;
          }
          line.text(l);
          if (l.startsWith('Progress ')) continue;
          tail.push(l);
          if (tail.length > 8) tail.shift();
          if (!live) console.log(`   ${l}`);
        }
      });
    }
    p.on('error', (e) => (line.stop(), out?.end(), reject(e)));
    p.on('close', (code) => {
      line.stop();
      out?.end();
      if (code === 0) return resolve();
      let error = tail.findLast((l) => l.startsWith('Error: '))?.slice(7);
      // A tool (pip, pnpm) failed: its own last lines say why
      if (!error || error.startsWith('Command failed')) {
        console.log(
          c.dim(
            tail
              .filter((l) => !l.startsWith('Error: '))
              .map((l) => `     ${l}`)
              .join('\n'),
          ),
        );
        error = 'a setup command failed (see above)';
      }
      reject(new Error(`${error}${log ? `\nFull log: ${log}` : ''}`));
    });
  });
}

const why = (e) =>
  ({
    UND_ERR_CONNECT_TIMEOUT: 'the server did not answer',
    ENOTFOUND: 'no internet connection?',
    ECONNRESET: 'the connection dropped',
    ECONNREFUSED: 'the server refused the connection',
    UND_ERR_SOCKET: 'the connection dropped',
  })[e.cause?.code] ?? e.message;

const PARTS = 8;
const PARALLEL_FROM = 16 * MB;

/** One byte range of a parallel download, retried on its own; `add` gets the byte count (negative to undo). */
async function fetchPart(url, start, end, add) {
  for (let attempt = 1; ; attempt++) {
    let got = 0;
    try {
      const res = await fetch(url, {
        headers: { Range: `bytes=${start}-${end}` },
        signal: AbortSignal.timeout(30 * 60_000),
      });
      if (res.status !== 206) throw new Error(`HTTP ${res.status}`);
      const chunks = [];
      for await (const chunk of res.body) (chunks.push(chunk), (got += chunk.length), add(chunk.length));
      if (got !== end - start + 1) throw new Error('the connection dropped');
      return Buffer.concat(chunks);
    } catch (e) {
      add(-got);
      if (attempt === 4) throw e;
      await new Promise((r) => setTimeout(r, 3000 * attempt));
    }
  }
}

/**
 * Download into memory with retries (flaky mirrors and dropped connections are common), reporting
 * "Progress a of b" lines: drawn as a bar on a terminal, parsed by runLive otherwise. `quiet` skips the progress.
 */
export async function download(url, label = path.basename(new URL(url).pathname), { quiet = false } = {}) {
  const TRIES = 4;
  for (let attempt = 1; ; attempt++) {
    const line = live && !quiet ? new Live() : null;
    try {
      const res = await fetch(url, { signal: AbortSignal.timeout(30 * 60_000) });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const total = Number(res.headers.get('content-length')) || 0;
      const report = (done) => (line ? line.progress(done, total) : console.log(`Progress ${done} of ${total}`));
      if (line) line.label = `Downloading ${label}`;
      else if (!quiet) console.log(`Downloading ${label}`);
      let done = 0;
      let last = 0;
      const add = (n) => {
        done += n;
        // The final report comes once, after the whole file arrived
        if (!quiet && total && done < total && Date.now() - last > 150) (report(done), (last = Date.now()));
      };
      let buf;
      if (res.headers.get('accept-ranges') === 'bytes' && total > PARALLEL_FROM) {
        // CDNs (GitHub's included) cap each connection: fetch the parts side by side from the final (redirected) URL
        void res.body.cancel();
        const size = Math.ceil(total / PARTS);
        const ranges = [...Array(PARTS)].map((_, i) => [i * size, Math.min(total, (i + 1) * size) - 1]);
        buf = Buffer.concat(await Promise.all(ranges.map(([s, e]) => fetchPart(res.url, s, e, add))));
      } else {
        const chunks = [];
        for await (const chunk of res.body) (chunks.push(chunk), add(chunk.length));
        buf = Buffer.concat(chunks);
      }
      if (total && buf.length !== total) throw new Error('the connection dropped');
      if (!quiet && total) report(total);
      return buf;
    } catch (e) {
      if (attempt === TRIES) throw new Error(`Could not download ${label}: ${why(e)}`);
      const wait = 5 * attempt;
      console.log(`${label}: ${why(e)}; retrying in ${wait}s (try ${attempt + 1} of ${TRIES})`);
      await new Promise((r) => setTimeout(r, wait * 1000));
    } finally {
      line?.stop();
    }
  }
}
