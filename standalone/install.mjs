// First-run installer, run by server.mjs before Frames starts: whatever is missing gets set up, in order,
// with live progress. Each step is a standalone script (also runnable by hand) and is skipped once done.
// FRAMES_SKIP_SETUP=1 skips every step (checks that start Frames while the sources are being edited).
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { aiInstalled } from './lib/ai-lens.mjs';
import { PLANET_ZIP } from './lib/places-data.mjs';
import { APP_ROOT, GALLERY_BUILD, TOOLS } from './lib/tools.mjs';
import { c, elapsed, info, ok, progress, runLive, step, warn } from './lib/ui.mjs';

const has = (...p) => fs.existsSync(path.join(...p));
const mtime = (p) => fs.statSync(p, { throwIfNoEntry: false })?.mtimeMs ?? 0;
// What build-gallery.mjs builds from: gallery\ without installed packages and build output (as sync-gallery skips)
const OUTPUT = new Set([
  'node_modules',
  'build',
  '.svelte-kit',
  'coverage',
  'merged',
  'test-results',
  'playwright-report',
]);
export const newest = (dir) => {
  let t = 0;
  for (const e of fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }) : [])
    if (!OUTPUT.has(e.name)) t = Math.max(t, (e.isDirectory() ? newest : mtime)(path.join(dir, e.name)));
  return t;
};
const built = () => mtime(path.join(GALLERY_BUILD, 'index.html'));
// gallery plus the Frames overlay that sync-gallery.mjs copies into it
const sources = () =>
  Math.max(
    newest(path.join(GALLERY_BUILD, '..', '..')),
    newest(path.join(import.meta.dirname, 'gallery-files')),
    mtime(path.join(import.meta.dirname, 'gallery-overlay.mjs')),
  );

const STEPS = [
  {
    title: 'Portable tools',
    note: 'exiftool, ffmpeg, offline place names · 200 MB',
    done: () => has(TOOLS, 'exiftool', 'exiftool.exe') && has(TOOLS, 'ffmpeg', 'bin', 'ffmpeg.exe') && has(PLANET_ZIP),
    script: 'setup.mjs',
  },
  {
    title: 'Web interface',
    note: 'UI libraries and the app build · a few minutes',
    // A git pull or a newer copy of Frames updates the sources; the build (not in git) is redone when older
    done: () => built() > 0 && built() >= sources(),
    get optional() {
      return built() > 0 && 'Frames keeps the previous interface and rebuilds it on the next start.';
    },
    script: 'build-gallery.mjs',
  },
  {
    title: 'AI engine and models',
    note: 'Python, PyTorch, face and search models · 4.5 GB',
    done: aiInstalled,
    script: 'setup-ai.mjs',
    optional: 'People and smart search will be set up the next time you start Frames.',
  },
];

/** Run the missing steps; `folderStep` adds the photo-folder question as the last numbered step. */
export async function install({ folderStep = false } = {}) {
  const todo = process.platform === 'win32' && !process.env.FRAMES_SKIP_SETUP ? STEPS.filter((s) => !s.done()) : [];
  const total = todo.length + (folderStep ? 1 : 0);
  if (todo.length) {
    const first = todo.length === STEPS.length;
    console.log(
      `  ${c.bold(first ? 'First-time setup' : 'Setup')}  ${c.dim('everything stays inside this Frames folder')}\n`,
    );
    for (const s of STEPS) {
      const done = !todo.includes(s);
      console.log(
        `   ${done ? c.green('√') : c.cyan('·')} ${done ? c.dim(s.title) : c.bold(s.title.padEnd(22))} ${c.dim(done ? 'ready' : s.note)}`,
      );
    }
    if (folderStep)
      console.log(`   ${c.cyan('·')} ${c.bold('Your photo folder'.padEnd(22))} ${c.dim('one question at the end')}`);
    console.log(`\n  ${c.dim('Needs internet now; works offline afterwards. Finished steps are kept.')}`);
  }
  const log = path.join(TOOLS, 'install.log');
  fs.mkdirSync(TOOLS, { recursive: true });
  const t0 = Date.now();
  const summary = [];
  for (const [i, s] of todo.entries()) {
    progress(`setting up ${i + 1}/${total}`, 3);
    step(i + 1, total, s.title);
    info(s.note);
    const t = Date.now();
    try {
      await runLive(process.execPath, ['--no-warnings', path.join(import.meta.dirname, s.script)], { log });
      ok(`${c.bold(s.title)} ready ${c.dim(`in ${elapsed(Date.now() - t)}`)}`);
      summary.push(`${c.green('√')} ${s.title.padEnd(22)} ${c.dim(elapsed(Date.now() - t))}`);
    } catch (e) {
      if (!s.optional) throw Object.assign(e, { step: s.title });
      warn(`${e.message}\n${s.optional}`);
      summary.push(`${c.yellow('!')} ${s.title.padEnd(22)} ${c.dim('retried next start')}`);
    }
  }
  progress();
  if (todo.length) {
    console.log(`\n  ${c.green('√')} ${c.bold('Setup finished')} ${c.dim(`in ${elapsed(Date.now() - t0)}`)}\n`);
    for (const l of summary) console.log(`     ${l}`);
  }
  if (folderStep) step(total, total, 'Your photo folder');
  if (process.platform === 'win32' && !process.env.FRAMES_SKIP_SETUP) shortcuts();
}

/** A .cmd can't have an icon: once, add Frames shortcuts with the Frames icon here and on the Desktop. */
function shortcuts() {
  const lnk = path.join(APP_ROOT, 'Frames.lnk');
  if (fs.existsSync(lnk)) return;
  const ps =
    "$s = New-Object -ComObject WScript.Shell; $desk = [Environment]::GetFolderPath('Desktop'); " +
    "foreach ($p in @($env:F_LNK) + @(if ($desk) { Join-Path $desk 'Frames.lnk' })) { $l = $s.CreateShortcut($p); " +
    "$l.TargetPath = $env:F_CMD; $l.WorkingDirectory = $env:F_DIR; $l.IconLocation = $env:F_ICO; " +
    "$l.Description = 'Frames photo library'; $l.Save() }";
  try {
    execFileSync('powershell', ['-NoProfile', '-NonInteractive', '-Command', ps], {
      env: {
        ...process.env,
        F_LNK: lnk,
        F_CMD: path.join(APP_ROOT, 'frames.cmd'),
        F_DIR: APP_ROOT,
        F_ICO: path.join(import.meta.dirname, 'branding', 'frames.ico'),
      },
      stdio: 'ignore',
      windowsHide: true,
      timeout: 15_000,
    });
  } catch {}
}
