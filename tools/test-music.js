#!/usr/bin/env node
// Checks the music side of the relay (relay/music.js) with no network and no relay running:
// which track gets picked, how a video title becomes a search, and how audio is split.
'use strict';

let failures = 0, ok = 0;
function check(cond, msg) {
  if (cond) { ok++; } else { failures++; console.log(' - ' + msg); }
}
function eq(a, b, msg) { check(a === b, msg + ' (got: ' + JSON.stringify(a) + ')'); }

// ---------------------------------------------------------------- audio chunks
// The math that keeps the sound from crackling: DFPWM uses 1 bit per sample and CC's playAudio
// takes at most 128*1024 samples, so the chunk is 16*1024 bytes. If this test breaks, either the
// music stutters or the speaker refuses the buffer.
const music = require('../relay/music.js');
const fsx = require('fs');
const pathx = require('path');

eq(music.CHUNK, 16 * 1024, 'a chunk must be 16 KiB');
eq(music.CHUNK * 8, 128 * 1024, 'a chunk must be exactly the playAudio maximum');
eq(music.RATE, 48000, 'the CC speaker plays at 48 kHz');

// The SoundCloud pick. The cases are real results from 2026-12-24.
const sc = (title, uploader, duration, format_id = 'hls_aac_160k') => ({ title, uploader, duration, format_id });
const sweden = [
  sc('Sweden', 'C418', 30, 'http_mp3_1_0_preview'),
  sc('C418 - Sweden (Slowed)', 'melih efe', 317),
  sc('wormfood (c418)', 'tazparis', 94),
  sc('C418 - Sweden', 'Robin Sturegren', 48),
];
eq(music.pickTrack(sweden, 'c418 sweden')?.uploader, 'Robin Sturegren', 'it should skip previews, altered versions and other songs');
eq(music.pickTrack(sweden, 'c418 sweden slowed')?.uploader, 'melih efe', 'asking for slowed gets slowed');
eq(music.pickTrack(sweden, 'c418 swedem')?.uploader, 'melih efe', 'with no exact name, the first full track wins');
eq(music.pickTrack([null, sweden[0], sc('One hour', 'x', 3600), { title: 'no format' }], 'sweden'), null,
  'only previews, too long or no format: there is nothing to play');

// The link title becomes a search term. Real YouTube titles.
eq(music.titleToQuery('Red Hot Chili Peppers - Californication (Official Music Video) [HD]', 'x'),
  'Red Hot Chili Peppers - Californication', 'the title decoration should go');
eq(music.titleToQuery('Luis Fonsi - Despacito ft. Daddy Yankee', 'LuisFonsiVEVO'), 'Luis Fonsi - Despacito', 'the guest should go');
eq(music.titleToQuery('One More Time (Official Video)', 'Daft Punk - Topic'), 'Daft Punk One More Time', 'with no artist in the title, the channel goes in');
eq(music.titleToQuery('C418 - Sweden (Slowed)', 'x'), 'C418 - Sweden (Slowed)', 'the requested version should stay');

// A made-up file, to exercise the split without yt-dlp or ffmpeg. Two and a half chunks: covers the
// start, the middle and the remainder.
fsx.mkdirSync(music.CACHE_DIR, { recursive: true });
const idFalso = 'aaaaaaaaaaaaaaaa';
const fakeFile = pathx.join(music.CACHE_DIR, idFalso + '.dfpwm');
const total = music.CHUNK * 2 + 100;
const content = Buffer.alloc(total);
for (let i = 0; i < total; i++) content[i] = i % 256;
fsx.writeFileSync(fakeFile, content);
try {
  const b1 = music.chunk(idFalso, 1);
  const b2 = music.chunk(idFalso, 2);
  const b3 = music.chunk(idFalso, 3);
  eq(b1 && b1.length, music.CHUNK, 'first chunk has the wrong size');
  eq(b2 && b2.length, music.CHUNK, 'second chunk has the wrong size');
  eq(b3 && b3.length, 100, 'the last chunk must be just the remainder');
  check(b1[0] === 0 && b1[1] === 1, 'the first chunk does not start at the beginning of the file');
  check(b2[0] === content[music.CHUNK], 'the second chunk does not start where the first ended');
  check(music.chunk(idFalso, 4) === null, 'past the end it must return null; that is how the app knows it is over');
  check(music.chunk(idFalso, 0) === null, 'chunk zero does not exist (counting starts at 1)');
  // A malformed id must not become a file path.
  check(music.chunk('../../etc/passwd', 1) === null, 'an invalid id should be refused');
  check(music.chunk('not-hex', 1) === null, 'a malformed id should be refused');
} finally {
  fsx.unlinkSync(fakeFile);
}

console.log(`music: ${ok} ok, ${failures} failures`);
process.exit(failures === 0 ? 0 : 1);
