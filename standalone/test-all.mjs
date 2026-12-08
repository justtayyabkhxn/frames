// Run every standalone self-check with this Node: node standalone/test-all.mjs
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const files = fs.readdirSync(import.meta.dirname).filter((f) => f === 'test.mjs' || f.endsWith('-test.mjs'));
let failed = 0;
for (const f of files) {
  const t = Date.now();
  const r = spawnSync(process.execPath, [path.join(import.meta.dirname, f)], { encoding: 'utf8' });
  const pass = r.status === 0;
  if (!pass) failed++;
  console.log(`${pass ? 'pass' : 'FAIL'}  ${f}  ${((Date.now() - t) / 1000).toFixed(1)}s`);
  if (!pass) console.log((r.stdout + r.stderr).trim().replace(/^/gm, '    '));
}
console.log(`${files.length - failed}/${files.length} passed`);
process.exit(failed ? 1 : 0);
