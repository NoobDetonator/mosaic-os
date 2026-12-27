#!/usr/bin/env node
// Generates manifest.json: version + list of installable files (os/**, startup.lua) with sha1.
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const ROOT = path.resolve(__dirname, '..');
const version = fs.readFileSync(path.join(ROOT, 'os', 'version.lua'), 'utf8').match(/version\s*=\s*"([^"]+)"/)[1];

// os/var is runtime state (seeded.json, logs), created at boot and gitignored here. Without
// skipping it the manifest would list whatever log happened to be there: the installer would get a
// 404, and an update would overwrite the user's own log.
const SKIP = new Set(['var']);

function walk(dir, out, rel) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (!rel && SKIP.has(e.name)) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out, true);
    else out.push(p);
  }
  return out;
}

const files = ['startup.lua', ...walk(path.join(ROOT, 'os'), []).map((p) => path.relative(ROOT, p))]
  .map((p) => p.split(path.sep).join('/'))
  .sort()
  .map((rel) => {
    const buf = fs.readFileSync(path.join(ROOT, rel));
    // CRLF here becomes a wrong hash THERE. .gitattributes keeps everything in LF, so
    // raw.githubusercontent serves LF, but the manifest is generated from the file on disk, and an
    // editor that writes CRLF produces a sha1 that will never match.
    if (buf.includes('\r\n')) {
      throw new Error(`${rel} has CRLF line endings; the installer will reject its hash. Convert it to LF.`);
    }
    const e = {
      path: rel,
      sha1: crypto.createHash('sha1').update(buf).digest('hex'),
      // The size goes into the manifest so the installer can check the space BEFORE starting,
      // instead of dying mid-list with "Out of space" and leaving the computer half installed.
      size: buf.length,
    };
    return e;
  });

const manifest = { name: 'Mosaic OS', version, files };
fs.writeFileSync(path.join(ROOT, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');

// The raw sum understates it: what counts is CC's own accounting, with its 500-byte floor.
const count = (list) => list.reduce((t, f) => t + Math.max(500, f.size), 0);
const kb = (n) => (n / 1024).toFixed(0) + ' KB';
console.log(`manifest.json: v${version}, ${files.length} files`);
console.log(`  ${kb(count(files))} on the in-game disk`);
console.log('  a CC computer has 977 KB (1,000,000 bytes) in total');

// The installer downloads every manifest path from raw.githubusercontent. A file that exists here
// but is not tracked gives a 404 there. Better to find out now than on the in-game computer.
try {
  const tracked = new Set(require('child_process')
    .execSync('git ls-files', { cwd: ROOT, encoding: 'utf8' }).split('\n'));
  const missing = files.map((f) => f.path).filter((p) => !tracked.has(p));
  if (missing.length) {
    console.error('\nWARNING: in the manifest but not in git (the installer would get a 404):');
    for (const p of missing) console.error('  ' + p);
    process.exitCode = 1;
  }
} catch (e) {
  // No git on this machine: carry on without the check.
}
