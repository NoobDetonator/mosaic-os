#!/usr/bin/env node
// Opens an app in the emulator and shows its screen (top, and then scrolled to the end).
//   node tools/debug.js os/apps/files.lua
// (execFileSync because the emulator output is lost when it calls process.exit on a pipe.)
'use strict';
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const emu = path.join(__dirname, 'emu', 'emu.js');
const dump = path.join(__dirname, 'emu', 'sandbox', 'dbg.txt');

// Git Bash rewrites "/os/apps/x.lua" as a Windows path; this recovers the useful part.
let target = (process.argv[2] || '').split(String.fromCharCode(92)).join('/');
const m = target.match(/(?:^|[/])(os[/].*)$/);
if (m) target = '/' + m[1];
else if (target && target[0] !== '/') target = '/' + target;

// An argument like "36x10" sets the screen size, handy to check the layout on a small monitor or
// pocket without the game.
const rest = process.argv.slice(3);
const size = [];
const clicks = [];
for (const a of rest) {
  const m2 = a.match(/^(\d+)x(\d+)$/);
  if (m2) size.push('--width', m2[1], '--height', m2[2]);
  else clicks.push(a);
}

let stderr = '';
try {
  execFileSync('node', [emu, '--script', ('/test/debug.lua ' + target + ' ' + clicks.join(' ')).trim(), ...size], { encoding: 'utf8' });
} catch (e) {
  stderr = e.stderr || '';
}
const w = (s) => fs.writeSync(1, s);
if (fs.existsSync(dump)) w(fs.readFileSync(dump, 'utf8').replace(/[ \t]+$/gm, ''));
else w('no /dbg.txt: the emulator died before writing it\n');
if (stderr.trim()) w('--- stderr ---\n' + stderr + '\n');
