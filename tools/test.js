#!/usr/bin/env node
// Runs the kernel self-check on the emulator and shows the result.
//
// The OTHER suite, /test/regression.lua, does NOT run here: it lives in `craftos.js test`. This
// emulator's JSON serialiser uses `string.format("%d", ...)`, and fengari (Lua 5.3) refuses floats
// there, while the game's CC (5.1) accepts them.
//
// (execFileSync because the emulator output is lost when the process calls process.exit on a pipe.)
'use strict';
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const emu = path.join(__dirname, 'emu', 'emu.js');
const extra = process.argv.slice(2);
const w = (s) => fs.writeSync(1, s);

// `mark` is the line that proves the suite reached the end. Without it the script aborted halfway,
// and that is NOT success even if the emulator exits with 0.
function runIt(script, mark) {
  let status = 0, stdout = '', stderr = '';
  try {
    stdout = execFileSync('node', [emu, '--script', script, '--show', ...extra], { encoding: 'utf8' });
  } catch (e) {
    status = e.status === undefined ? 1 : e.status;
    stdout = e.stdout || '';
    stderr = e.stderr || '';
  }
  w(stdout.replace(/[ \t]+$/gm, '') + '\n');
  if (stderr.trim()) w('--- stderr ---\n' + stderr + '\n');
  if (!stdout.includes(mark)) {
    w(`(suite ${script} reached no result)\n`);
    return 1;
  }
  return status;
}

const failed = runIt('/test/run.lua', 'Kernel self-check:');

const crash = path.join(__dirname, 'emu', 'sandbox', 'os_var', 'log', 'crash.log');
if (fs.existsSync(crash)) {
  w('--- crash.log ---\n' + fs.readFileSync(crash, 'utf8') + '\n');
}
process.exit(failed);
