#!/usr/bin/env node
// Mosaic OS lint: Lua 5.1 syntax (luaparse) + forbidden APIs (newer than CC:T 1.101).
'use strict';
const fs = require('fs');
const path = require('path');
const luaparse = require('luaparse');

const ROOT = path.resolve(__dirname, '..');

// ponytail: regex, not semantic analysis. '//' and 5.2+ syntax are already caught by luaparse in
// 5.1 mode.
const FORBIDDEN = [
  [/\bgoto\b/, 'goto (Lua 5.2)'],
  [/\b_ENV\b/, '_ENV (Lua 5.2)'],
  [/\butf8\./, 'utf8 library (Lua 5.3)'],
  [/\bstring\.(pack|unpack|packsize)\b/, 'string.pack (Lua 5.3)'],
  [/\btable\.move\b/, 'table.move (Lua 5.3)'],
  [/\bcoroutine\.isyieldable\b/, 'coroutine.isyieldable (Lua 5.2)'],
  [/\bhttp\.(get|post|request|websocket|websocketAsync)\s*\{/, 'http.* table form (CC:T 1.105)'],
  [/\btextutils\.(serialiseJSON|serializeJSON)\s*\([^)]*,\s*\{/, 'serialiseJSON with an options table (CC:T 1.106)'],
  [/\btextutils\.(serialise|serialize)\s*\([^)]*,\s*\{/, 'serialise with options (CC:T 1.97)'],
  [/\bfs\.open\s*\([^,]+,\s*["'][rw]\+/, 'fs.open r+/w+ (CC:T 1.109)'],
  [/\bcolors\.fromBlit\b|\bcolours\.fromBlit\b/, 'colors.fromBlit (CC:T 1.106)'],
  [/\bexpect\.range\b/, 'cc.expect.range (CC:T 1.96)'],
  [/\bfs\.combine\s*\([^()]*,[^()]*,[^()]*\)/, 'fs.combine with >2 args (CC:T 1.95)'],
  [/\b(ws|socket|websocket)\.getResponseHeaders\s*\(/, 'Websocket.getResponseHeaders (CC:T 1.117)'],

  // Extensions that exist ONLY in CraftOS-PC, never in CC:Tweaked inside Minecraft. Development
  // runs on CraftOS-PC, so they would work here and vanish in the game. Graphics mode is the most
  // tempting: 306x171 pixels with 256 colours, against the game's 102x57 sub-pixels with 16.
  [/\bterm\.(setGraphicsMode|getGraphicsMode|setPixel|getPixel|drawPixels|getPixels)\b/,
    'graphics mode: a CraftOS-PC extension, not in the game\'s CC:T'],
  [/\bterm\.(setFrozen|getFrozen|screenshot|showMouse|relativeMouse)\b/,
    'a CraftOS-PC extension, not in the game\'s CC:T'],
  [/\bperiphemu\b|\bmounter\b/, 'periphemu/mounter: a CraftOS-PC extension'],
];

function walk(dir, out) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name === 'node_modules' || e.name === 'tools' || e.name.startsWith('.')) continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.name.endsWith('.lua')) out.push(p);
  }
  return out;
}

function stripComments(src) {
  // Strips line and block comments to avoid false positives.
  return src.replace(/--\[(=*)\[[\s\S]*?\]\1\]/g, '').replace(/--[^\n]*/g, '');
}

let errors = 0;
const files = walk(ROOT, []);
for (const file of files) {
  const rel = path.relative(ROOT, file);
  const src = fs.readFileSync(file, 'utf8');
  try {
    luaparse.parse(src, { luaVersion: '5.1', comments: false });
  } catch (e) {
    errors++;
    console.log(`${rel}:${e.line || '?'}: SYNTAX: ${e.message}`);
    continue;
  }
  const clean = stripComments(src).split('\n');
  clean.forEach((line, i) => {
    for (const [re, why] of FORBIDDEN) {
      if (re.test(line)) {
        errors++;
        console.log(`${rel}:${i + 1}: FORBIDDEN: ${why}\n    ${line.trim()}`);
      }
    }
  });
}
console.log(`${files.length} files, ${errors} problem(s).`);
process.exit(errors ? 1 : 0);
