#!/usr/bin/env node
// Generates the Mosaic OS icons as .nfp (one file pixel = one sub-pixel on screen).
//
//   node tools/icons.js                    regenerates the system icons from the art below
//   node tools/icons.js --from <folder>    converts PNGs from a folder (icon library)
//
// The art is kept as text right here, on purpose: in a 12x12 icon every dot is a drawing decision,
// and converting from a large PNG always blurs. The --from mode is for bringing in a whole library
// at once and touching up what came out badly.
//
// Each character is a hexadecimal CC colour digit; space = transparent. With the Mosaic palette
// (kernel/palette.lua):
//   0 white #FFFFFF   7 dark gray #808080   8 light gray #C0C0C0   f black #000000
//   b navy #000080   3 light blue #1084D0   9 teal #008080
//   1 orange  4 yellow  5 lime  d green  e red  a purple  c brown  2 magenta  6 pink
'use strict';
const fs = require('fs');
const path = require('path');

const OUT = path.resolve(__dirname, '..', 'os', 'share', 'icons');

// 12 x 12. Every row must have exactly 12 characters.
const ART = {
  folder: [
    '            ',
    '   ffff     ',
    '  f4444f    ',
    '  f444444fff',
    '  f44444444f',
    '  f44444444f',
    '  f44444444f',
    '  f44444444f',
    '  ffffffffff',
    '            ',
    '            ',
    '            ',
  ],
  file: [
    '            ',
    '  fffffffff ',
    '  f0000000f ',
    '  f0fff000f ',
    '  f0000000f ',
    '  f0fffff0f ',
    '  f0000000f ',
    '  f0fffff0f ',
    '  f0000000f ',
    '  f0fff000f ',
    '  fffffffff ',
    '            ',
  ],
  image: [
    '            ',
    '  fffffffff ',
    '  f3333333f ',
    '  f3343333f ',
    '  f3333333f ',
    '  f333333df ',
    '  f33dddddf ',
    '  f3ddddddf ',
    '  fdddddddf ',
    '  fdddddddf ',
    '  fffffffff ',
    '            ',
  ],
  disk: [
    '            ',
    '  fffffffff ',
    '  f7708077f ',
    '  f7708077f ',
    '  f7708077f ',
    '  f7777777f ',
    '  f7000007f ',
    '  f7000007f ',
    '  f7077707f ',
    '  f7000007f ',
    '  fffffffff ',
    '            ',
  ],
  drive: [
    '            ',
    '            ',
    '  fffffffff ',
    '  f8888888f ',
    '  f8fffff8f ',
    '  f8888888f ',
    '  f88888d8f ',
    '  fffffffff ',
    '   7777777  ',
    '            ',
    '            ',
    '            ',
  ],
  terminal: [
    '            ',
    ' 8888888888 ',
    ' 8ffffffff8 ',
    ' 8f0ff0fff8 ',
    ' 8fff0ffff8 ',
    ' 8f0ffffff8 ',
    ' 8ffffffff8 ',
    ' 8888888888 ',
    '   777777   ',
    '  77777777  ',
    '            ',
    '            ',
  ],
  files: [
    '            ',
    ' ffff       ',
    'f4444f      ',
    'f444444fffff',
    'f4444444444f',
    'f4444444444f',
    'f4444444444f',
    'f4444444444f',
    'f4444444444f',
    'ffffffffffff',
    '            ',
    '            ',
  ],
  editor: [
    '            ',
    '  ffffffff  ',
    '  f000000f  ',
    '  f0ffff0f  ',
    '  f000000f  ',
    '  f0ffff0f  ',
    '  f000000f  ',
    '  f0ffff0f  ',
    '  f000000f  ',
    '  ffffffff  ',
    '            ',
    '            ',
  ],
  // Master on top, a bus, three nodes below: the shape says "one leads, many answer", which is
  // exactly how the cluster works.
  cluster: [
    '            ',
    '    9999    ',
    '    9ff9    ',
    '    9999    ',
    '     ff     ',
    '  fffffffff ',
    '  f   f   f ',
    ' 999 999 999',
    ' 9f9 9f9 9f9',
    ' 999 999 999',
    '            ',
    '            ',
  ],
  // A machine chassis seen from the front, with its screen on.
  turtle: [
    '            ',
    '   777777   ',
    '  77ffff77  ',
    '  7f0000f7  ',
    '  7f0dd0f7  ',
    '  7f0dd0f7  ',
    '  7f0000f7  ',
    '  77ffff77  ',
    '   777777   ',
    '   7    7   ',
    '            ',
    '            ',
  ],
  netcenter: [
    '            ',
    '    8888    ',
    '    8ff8    ',
    '    8888    ',
    '     ff     ',
    '  ffffffff  ',
    '  f      f  ',
    ' 8888  8888 ',
    ' 8ff8  8ff8 ',
    ' 8888  8888 ',
    '            ',
    '            ',
  ],
  periph: [
    '            ',
    '  f f f f   ',
    ' ffffffffff ',
    ' f88888888f ',
    ' f8ffffff8f ',
    ' f8f7777f8f ',
    ' f8f7777f8f ',
    ' f8ffffff8f ',
    ' f88888888f ',
    ' ffffffffff ',
    '  f f f f   ',
    '            ',
  ],
  taskman: [
    '            ',
    'ffffffffffff',
    'f0000000000f',
    'f0000000000f',
    'f00e0000000f',
    'f00e00d0000f',
    'f00e00d00b0f',
    'f00e00d00b0f',
    'f00e00d00b0f',
    'ffffffffffff',
    '            ',
    '            ',
  ],
  settings: [
    '            ',
    '   f    f   ',
    '  ffffffff  ',
    ' fff8888fff ',
    ' f88888888f ',
    'ff888ff888ff',
    'ff888ff888ff',
    ' f88888888f ',
    ' fff8888fff ',
    '  ffffffff  ',
    '   f    f   ',
    '            ',
  ],
  help: [
    '            ',
    '   bbbbbb   ',
    '  bbbbbbbb  ',
    ' bbb0000bbb ',
    ' bbbbbb0bbb ',
    ' bbbbb00bbb ',
    ' bbbb00bbbb ',
    ' bbbbbbbbbb ',
    ' bbbb00bbbb ',
    '  bbbbbbbb  ',
    '   bbbbbb   ',
    '            ',
  ],
  reactor: [
    '            ',
    ' ffffffffff ',
    ' f77777777f ',
    ' f75555557f ',
    ' f75444457f ',
    ' f75411457f ',
    ' f75444457f ',
    ' f75555557f ',
    ' f77777777f ',
    ' ffffffffff ',
    '            ',
    '            ',
  ],
  notes: [
    '            ',
    '  ffffffff  ',
    '  f444444f  ',
    '  f4ffff4f  ',
    '  f444444f  ',
    '  f4ffff4f  ',
    '  f444444f  ',
    '  f4ffff4f  ',
    '  f444444f  ',
    '  ffffffff  ',
    '            ',
    '            ',
  ],
  calc: [
    '            ',
    ' ffffffffff ',
    ' f88888888f ',
    ' f80000000f ',
    ' f88888888f ',
    ' f8f7f7f7f8 ',
    ' f88888888f ',
    ' f8f7f7f7f8 ',
    ' f88888888f ',
    ' ffffffffff ',
    '            ',
    '            ',
  ],
  clock: [
    '            ',
    '   ffffff   ',
    '  f000000f  ',
    ' f00000000f ',
    ' f000f0000f ',
    ' f000f0000f ',
    ' f000ff000f ',
    ' f00000000f ',
    '  f000000f  ',
    '   ffffff   ',
    '            ',
    '            ',
  ],
  remote: [
    '            ',
    '  ffffffff  ',
    '  f888888f  ',
    '  f8ffff8f  ',
    '  f8f00f8f  ',
    '  f8ffff8f  ',
    '  f888888f  ',
    '  f8e88e8f  ',
    '  f888888f  ',
    '  ffffffff  ',
    '            ',
    '            ',
  ],
  pkg: [
    '            ',
    '     ff     ',
    '     ff     ',
    '   ffffff   ',
    '    ffff    ',
    '     ff     ',
    '            ',
    ' cccccccccc ',
    ' c11111111c ',
    ' cccccccccc ',
    '            ',
    '            ',
  ],
  paint: [
    '            ',
    '  ffffffff  ',
    '  f0eeee0f  ',
    '  f0e11e0f  ',
    '  f0e44e0f  ',
    '  f0e55e0f  ',
    '  f0ebbe0f  ',
    '  f0eeee0f  ',
    '  ffffffff  ',
    '     ff     ',
    '     ff     ',
    '            ',
  ],
  music: [
    ' ffffffffff ',
    ' f22222222f ',
    ' f22000002f ',
    ' f22000002f ',
    ' f22022202f ',
    ' f22022202f ',
    ' f22022202f ',
    ' f20022002f ',
    ' f20022002f ',
    ' f20022002f ',
    ' f22222222f ',
    ' ffffffffff ',
  ],
  browser: [
    ' ffffffffff ',
    ' fbbbbbbbbf ',
    ' fbbbbbbbbf ',
    ' f00000000f ',
    ' f0dd0fff0f ',
    ' f0dd00000f ',
    ' f0dd0fff0f ',
    ' f00000000f ',
    ' f0ffffff0f ',
    ' f00000000f ',
    ' f0ffff000f ',
    ' ffffffffff ',
  ],
  geo: [
    ' ffffffffff ',
    ' fddddddddf ',
    ' fddddddddf ',
    ' fccccccccf ',
    ' fccccccccf ',
    ' fccccccccf ',
    ' f77777777f ',
    ' f77337744f ',
    ' f77337744f ',
    ' f77777777f ',
    ' f77777777f ',
    ' ffffffffff ',
  ],
  install: [
    '    ffff    ',
    '    fddf    ',
    '    fddf    ',
    '  fffddfff  ',
    '   fddddf   ',
    '    fddf    ',
    ' ffffffffff ',
    ' fccc44cccf ',
    ' fccc44cccf ',
    ' fccccccccf ',
    ' fccccccccf ',
    ' ffffffffff ',
  ],
  lua: [
    '            ',
    '   bbbbbb   ',
    '  bbbbbbbb  ',
    ' bbbb00bbbb ',
    ' bbb0000bbb ',
    ' bbb0000bbb ',
    ' bbbb00bbbb ',
    ' bbbbbbbbbb ',
    '  bbbbbbbb  ',
    '   bbbbbb   ',
    '            ',
    '            ',
  ],
  // Fallback: a user app, or any app without its own icon.
  app: [
    '            ',
    '  ffffffff  ',
    '  f888888f  ',
    '  f8f00f8f  ',
    '  f80ff08f  ',
    '  f80ff08f  ',
    '  f8f00f8f  ',
    '  f888888f  ',
    '  ffffffff  ',
    '            ',
    '            ',
    '            ',
  ],
};

function checkArt(name, rows) {
  if (rows.length !== 12) throw new Error(`${name}: ${rows.length} rows, expected 12`);
  rows.forEach((r, i) => {
    if (r.length !== 12) throw new Error(`${name}: row ${i + 1} has ${r.length} characters, expected 12`);
    if (!/^[0-9a-f ]*$/.test(r)) throw new Error(`${name}: row ${i + 1} has an invalid character: ${r}`);
  });
}

// ---------------------------------------------------------------- PNG -> .nfp
// The Mosaic palette (kernel/palette.lua). Converting against the stock CC palette would give wrong
// colours: seven slots differ.
const MOSAIC_PALETTE = {
  '0': [0xff, 0xff, 0xff], '1': [0xf2, 0xb2, 0x33], '2': [0xe5, 0x7f, 0xd8], '3': [0x10, 0x84, 0xd0],
  '4': [0xde, 0xde, 0x6c], '5': [0x7f, 0xcc, 0x19], '6': [0xf2, 0xb2, 0xcc], '7': [0x80, 0x80, 0x80],
  '8': [0xc0, 0xc0, 0xc0], '9': [0x00, 0x80, 0x80], 'a': [0xb2, 0x66, 0xe5], 'b': [0x00, 0x00, 0x80],
  'c': [0x7f, 0x66, 0x4c], 'd': [0x57, 0xa6, 0x4e], 'e': [0xcc, 0x4c, 0x4c], 'f': [0x00, 0x00, 0x00],
};

function nearest(r, g, b) {
  let best = 'f', bestD = Infinity;
  for (const [hex, [pr, pg, pb]] of Object.entries(MOSAIC_PALETTE)) {
    // Weighted distance: the eye is most sensitive to green.
    const d = 2 * (r - pr) ** 2 + 4 * (g - pg) ** 2 + 3 * (b - pb) ** 2;
    if (d < bestD) { bestD = d; best = hex; }
  }
  return best;
}

function pngToNfp(file, size) {
  let PNG;
  try {
    PNG = require('pngjs').PNG;
  } catch (e) {
    console.error('To convert PNGs install the dependency:  cd tools && npm install pngjs');
    process.exit(2);
  }
  const img = PNG.sync.read(fs.readFileSync(file));
  const rows = [];
  for (let y = 0; y < size; y++) {
    let line = '';
    for (let x = 0; x < size; x++) {
      // Samples the pixel at the centre of the matching block (nearest neighbour).
      const sx = Math.min(img.width - 1, Math.floor((x + 0.5) * img.width / size));
      const sy = Math.min(img.height - 1, Math.floor((y + 0.5) * img.height / size));
      const i = (img.width * sy + sx) << 2;
      const a = img.data[i + 3];
      line += a < 128 ? ' ' : nearest(img.data[i], img.data[i + 1], img.data[i + 2]);
    }
    rows.push(line);
  }
  return rows;
}

// ---------------------------------------------------------------- main
fs.mkdirSync(OUT, { recursive: true });
const args = process.argv.slice(2);
const fromIdx = args.indexOf('--from');

if (fromIdx >= 0) {
  const dir = args[fromIdx + 1];
  if (!dir || !fs.existsSync(dir)) {
    console.error('usage: node tools/icons.js --from <folder with PNGs>');
    process.exit(2);
  }
  const size = parseInt(args[args.indexOf('--size') + 1], 10) || 12;
  let n = 0;
  for (const f of fs.readdirSync(dir)) {
    if (!/\.png$/i.test(f)) continue;
    const name = f.replace(/\.png$/i, '').toLowerCase().replace(/[^a-z0-9_-]/g, '-');
    fs.writeFileSync(path.join(OUT, name + '.nfp'), pngToNfp(path.join(dir, f), size).join('\n') + '\n');
    n++;
  }
  console.log(`${n} icon(s) converted to ${path.relative(process.cwd(), OUT)} (${size}x${size})`);
  process.exit(0);
}

let count = 0;
for (const [name, rows] of Object.entries(ART)) {
  checkArt(name, rows);
  fs.writeFileSync(path.join(OUT, name + '.nfp'), rows.join('\n') + '\n');
  count++;
}
console.log(`${count} icons written to ${path.relative(process.cwd(), OUT)} (12x12 sub-pixels = 6x4 cells)`);
