#!/usr/bin/env node
// Checks the layout of every app at the screen sizes that exist in the game.
//   node tools/layout.js            report only (exits with 1 if there is a problem)
//   node tools/layout.js shots      also writes text screens to tools/shots/layout-<size>.txt
'use strict';
const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const EMU = path.join(__dirname, 'emu', 'emu.js');
const SANDBOX = path.join(__dirname, 'emu', 'sandbox');
const SHOTS = path.join(__dirname, 'shots');
const photos = process.argv[2] === 'shots';
// The stock advanced computer, the project target, and the pocket computer.
const SCREENS = [[51, 19], [80, 30], [26, 20]];

let failed = 0;
for (const [w, h] of SCREENS) {
  const r = spawnSync('node', [EMU, '--script', '/test/layout.lua' + (photos ? ' shots' : ''),
    '--width', String(w), '--height', String(h), '--max-events', '100000'], { encoding: 'utf8' });
  const output = path.join(SANDBOX, 'layout.txt');
  if (!fs.existsSync(output)) {
    console.log(`Layout ${w}x${h}: no result reached\n${(r.stdout + r.stderr).slice(-1500)}`);
    failed = 1;
    continue;
  }
  const text = fs.readFileSync(output, 'utf8').trim();
  console.log(text);
  if (!/ 0 problems$/.test(text)) failed = 1;
  if (photos) {
    fs.mkdirSync(SHOTS, { recursive: true });
    fs.copyFileSync(path.join(SANDBOX, 'shots.txt'), path.join(SHOTS, `layout-${w}x${h}.txt`));
  }
}
process.exit(failed);
