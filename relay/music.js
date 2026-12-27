// Music: from the link to the DFPWM chunk the in-game speaker plays.
//
// Chain: yt-dlp searches and downloads the audio, ffmpeg converts it to DFPWM, and the relay serves
// the file in 16 KiB chunks. The chunk size is not a choice: DFPWM uses 1 bit per sample and CC's
// `speaker.playAudio` takes at most 128*1024 samples per call, which is exactly 16*1024 bytes,
// about 2.7 s of sound.
//
// Measured on CraftOS-PC: decoding one such chunk takes 38 ms on the in-game computer, about 1.4%
// CPU while playing. That is why the whole chunk goes at once.
'use strict';
const { spawn, execFile } = require('child_process');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const CACHE_DIR = process.env.MOSAIC_CACHE || path.join(__dirname, 'cache');
const CHUNK = 16 * 1024;
const RATE = 48000;
const MAX_SECONDS = parseInt(process.env.MOSAIC_MAX_SECONDS || '1800', 10);
const YOUTUBE_LOGIN = /sign in to confirm|login required/i;
const YOUTUBE_SEARCH = 'ytsearch1:';

// yt-dlp and ffmpeg are outside programs and may simply not be installed. The relay does not die
// because of that: the other routes keep working and this one says what is missing.
let deps = null;

function version(cmd, args) {
  return new Promise((resolve) => {
    execFile(cmd, args, { timeout: 8000, windowsHide: true }, (err, stdout) => {
      resolve(err ? null : String(stdout).split('\n')[0].trim().slice(0, 60));
    });
  });
}

async function dependencies(reload) {
  if (deps && !reload) return deps;
  const [ytdlp, ffmpeg] = await Promise.all([
    version('yt-dlp', ['--version']),
    version('ffmpeg', ['-version']),
  ]);
  deps = {
    ytdlp, ffmpeg,
    ok: Boolean(ytdlp && ffmpeg),
    missing: [!ytdlp && 'yt-dlp', !ffmpeg && 'ffmpeg'].filter(Boolean),
  };
  return deps;
}

function depsError(d) {
  return {
    error: 'missing ' + d.missing.join(' and ') + ' on the computer that runs the relay',
    missing: d.missing,
  };
}

// YouTube refuses the download depending on the "client" yt-dlp pretends to be, and which one works
// changes over time. Measured on 2026-09-04: the default, `tv` and `ios` got HTTP 403; `web_safari`
// and `mweb` downloaded.
//
// If everything stops again, the fix is this variable, not the code:
//   MOSAIC_YT_CLIENTS=default,web_safari,mweb,tv node relay.js
//
// One client PER ATTEMPT, not a comma-separated list: with a list yt-dlp picks the format with one
// client and downloads with another, and the 403 comes back. Measured: the list failed where
// `web_safari` alone worked.
const YT_CLIENTS = (process.env.MOSAIC_YT_CLIENTS || 'web_safari,mweb,default').split(',');
const clientArgs = (cli) => ['--extractor-args', 'youtube:player_client=' + cli];

// YouTube hides the audio address behind a JavaScript challenge, and yt-dlp needs an interpreter to
// solve it. Without one the SEARCH works and the title shows up; only the download fails, with HTTP
// 403, which points the hunt at player_client by mistake.
//
// yt-dlp only enables deno by itself, but the relay already IS node, and node works as the runtime.
// process.execPath is the node running this right now, so there is nothing to install and no PATH
// to fix. Checked on 2026-09-05, Windows paths included: yt-dlp splits RUNTIME:PATH at the first
// colon, so "C:\..." goes through whole.
const ARGS_JS = ['--js-runtimes', 'node:' + process.execPath];

function idFor(q) { return crypto.createHash('sha1').update(q).digest('hex').slice(0, 16); }
function fileOf(id) { return path.join(CACHE_DIR, id + '.dfpwm'); }
function metaFor(id) { return path.join(CACHE_DIR, id + '.json'); }

function run(cmd, args, opts) {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { windowsHide: true, ...opts });
    let out = '', err = '';
    if (p.stdout) p.stdout.on('data', (d) => { out += d; });
    if (p.stderr) p.stderr.on('data', (d) => { if (err.length < 8000) err += d; });
    p.on('error', reject);
    p.on('close', (code) => (code === 0 ? resolve(out) : reject(new Error(err.trim().split('\n').pop() || (cmd + ' exited with ' + code)))));
  });
}

function ytDlpError(action, error) {
  if (YOUTUBE_LOGIN.test(error.message)) {
    return 'YouTube refused. Type the song name.';
  }
  return 'yt-dlp ' + action + ': ' + error.message;
}

// Accepts a link or a search term. `ytsearch1:` makes yt-dlp search and take the first hit.
function targetOf(q) {
  const t = String(q || '').trim();
  if (!t) return null;
  return /^https?:\/\//i.test(t) ? t : YOUTUBE_SEARCH + t;
}

// Jobs in progress: id -> { state, title, error }.
//
// Preparing a song takes 20 to 60 seconds (measured: 21 s just for yt-dlp to find it), and a CC:T
// HTTP request dies at 30. So the request does NOT wait: it starts the job, answers "preparing"
// right away, and the app asks again. Once it is ready, the same question returns the song.
const jobs = new Map();

function audioData(bytes) {
  // The video length may differ from the track ffmpeg wrote.
  return { bytes, duration: bytes * 8 / RATE, chunks: Math.ceil(bytes / CHUNK) };
}

function metaReady(id) {
  if (!fs.existsSync(fileOf(id)) || !fs.existsSync(metaFor(id))) return null;
  try {
    const meta = JSON.parse(fs.readFileSync(metaFor(id), 'utf8'));
    return { ...meta, id, ...audioData(fs.statSync(fileOf(id)).size), state: 'ready' };
  } catch (_) { return null; }
}

function words(text) {
  return String(text || '').normalize('NFKD').toLowerCase().replace(/\p{M}/gu, '')
    .match(/[\p{L}\p{N}]+/gu) || [];
}

function findCached(query, titleOnly = false) {
  const lookup = words(query);
  if (!lookup.length || !fs.existsSync(CACHE_DIR)) return null;
  const name = lookup.join(' ');
  const exact = new Map();
  const partials = new Map();
  for (const file of fs.readdirSync(CACHE_DIR)) {
    if (!/^[0-9a-f]{16}\.json$/.test(file)) continue;
    const track = metaReady(file.slice(0, -5));
    if (!track || track.bytes === 0) continue;
    const title = words(track.title);
    const author = words(track.author);
    const key = title.join(' ') + '/' + author.join(' ');
    if (title.join(' ') === name) {
      exact.set(key, track);
    } else if (!titleOnly && lookup.some((p) => title.includes(p))) {
      const all = new Set([...title, ...author]);
      if (lookup.every((p) => all.has(p))) partials.set(key, track);
    }
  }
  const candidates = exact.size ? exact : partials;
  return candidates.size === 1 ? candidates.values().next().value : null;
}

async function lookupTitle(target) {
  const json = await run('yt-dlp', ['--ignore-config', '--flat-playlist', '--simulate',
    '--skip-download', '--dump-single-json', '--socket-timeout', '8', '--retries', '0', target]);
  const title = JSON.parse(json).entries?.[0]?.title;
  return typeof title === 'string' ? title.trim().slice(0, 120) : '';
}

// Words that mark an altered version. They only break ties: whoever types "remix" gets a remix.
const VERSIONS = ['remix', 'slowed', 'sped', 'speed', 'reverb', 'edit', 'cover', 'nightcore', 'karaoke', 'live',
  'bootleg', 'boost', 'boosted', 'mashup', 'flip', 'instrumental'];

// Official profiles usually release only a 30 s sample, which yt-dlp marks with "preview".
function pickTrack(inputs, query) {
  const lookup = words(query);
  const suitable = (inputs || []).filter((e) => e && e.format_id
    && !e.format_id.includes('preview') && e.duration <= MAX_SECONDS);
  const original = suitable.find((e) => {
    const name = words(e.title + ' ' + e.uploader);
    return lookup.every((p) => name.includes(p))
      && !VERSIONS.some((v) => name.includes(v) && !lookup.includes(v));
  });
  return original || suitable[0] || null;
}

// oEmbed is the public API sites use to embed a video: it gives title and channel with no login.
async function videoFromLink(url) {
  const r = await fetch('https://www.youtube.com/oembed?format=json&url=' + encodeURIComponent(url),
    { signal: AbortSignal.timeout(8000) });
  return r.ok ? r.json() : null;
}

// "Artist - Song (Official Video) [HD] ft. Someone" -> "Artist - Song". The parenthesis stays when
// it names the version, and the channel goes in when the title has no artist.
function titleToQuery(title, channel) {
  const cleaned = title
    .replace(/\([^)]*\)|\[[^\]]*\]/g, (m) => (words(m).some((p) => VERSIONS.includes(p)) ? m : ' '))
    .replace(/\s(ft|feat)\b.*$/i, '').replace(/\s+/g, ' ').trim();
  if (/\s[-–—]\s/.test(cleaned)) return cleaned;
  return (channel || '').replace(/\s*(- Topic|VEVO|Official)$/i, '') + ' ' + cleaned;
}

async function searchSoundCloud(query) {
  const json = await run('yt-dlp', ['--dump-single-json', '--no-warnings',
    '--ignore-no-formats-error', '--socket-timeout', '8', 'scsearch10:' + query]);
  return pickTrack(JSON.parse(json).entries, query);
}

// Finds the file yt-dlp just wrote. Its extension is the format it picked (webm, m4a, opus...),
// which is only known afterwards.
function findDownloaded(id) {
  for (const name of fs.readdirSync(CACHE_DIR)) {
    if (name.startsWith(id + '.dl.')) return path.join(CACHE_DIR, name);
  }
  return null;
}

async function prepare(id, target) {
  const job = jobs.get(id);
  fs.mkdirSync(CACHE_DIR, { recursive: true });

  let info;
  try {
    // The lookup uses the DEFAULT client. Pinning one here broke with "Requested format is not
    // available": not every client sees every format, and for finding the video and reading title
    // and duration the default sees the most. Only the download varies.
    const raw = await run('yt-dlp',
      ['--dump-single-json', '--no-playlist', '--no-warnings', ...ARGS_JS, target]);
    info = JSON.parse(raw);
    if (Array.isArray(info.entries)) {
      info = info.entries[0];
      if (!info) {
        job.state = 'error'; job.error = 'No video found on YouTube.';
        return;
      }
    }
  } catch (e) {
    const byName = target.startsWith(YOUTUBE_SEARCH);
    const refused = YOUTUBE_LOGIN.test(e.message);
    const video = refused && !byName ? await videoFromLink(target).catch(() => null) : null;
    if (!refused || !(byName || video?.title)) {
      job.state = 'error';
      job.error = ytDlpError('lookup failed', e);
      return;
    }
    // A search by name may return the title even when YouTube refuses the video.
    const title = byName ? await lookupTitle(target).catch(() => '') : '';
    const track = byName ? title && findCached(title, true)
      : findCached(video.title + ' ' + video.author_name);
    if (track) {
      job.track = track;
      job.state = 'ready';
      return;
    }
    // When YouTube asks for a login, it does so for almost every video: the search moves to another
    // site.
    const query = byName ? target.slice(YOUTUBE_SEARCH.length) : titleToQuery(video.title, video.author_name);
    info = await searchSoundCloud(query).catch(() => null);
    if (!info) {
      job.state = 'error'; job.error = 'YouTube asks for a login and SoundCloud found nothing.';
      return;
    }
  }

  job.title = String(info.title || '').slice(0, 120);
  const duration = Math.round(Number(info.duration) || 0);
  if (duration > MAX_SECONDS) {
    job.state = 'error';
    job.error = 'too long (' + Math.round(duration / 60) + ' min); the limit is ' + Math.round(MAX_SECONDS / 60);
    return;
  }

  // Downloads from the concrete address instead of running `ytsearch1:` again: searching twice
  // costs another 20 seconds and may land on a different video than the one announced.
  const concrete = info.webpage_url || info.original_url || target;
  const dest = fileOf(id);
  const partial = dest + '.partial';
  let downloaded = null;
  try {
    job.state = 'downloading';
    // An intermediate file instead of a pipe: yt-dlp's `-o -` delivers a fragmented format, and
    // ffmpeg cannot read that from an unseekable pipe ("Invalid data found when processing input").
    // Each client is a full attempt: YouTube returns the 403 on the download, not on the lookup, so
    // the only way to know is to try.
    let last;
    for (const cli of YT_CLIENTS) {
      try {
        await run('yt-dlp', ['-f', 'bestaudio/best', '--no-playlist', '--no-warnings', '--quiet',
          '-o', path.join(CACHE_DIR, id + '.dl.%(ext)s'), ...ARGS_JS, ...clientArgs(cli), concrete]);
        downloaded = findDownloaded(id);
        if (downloaded) break;
        last = new Error('yt-dlp left no file (client ' + cli + ')');
      } catch (e) {
        last = e;
        // Clears the partial leftover before the next attempt, or findDownloaded would pick up
        // garbage.
        const middle = findDownloaded(id);
        if (middle) { try { fs.unlinkSync(middle); } catch (_) { /* already gone */ } }
      }
    }
    if (!downloaded) throw last || new Error('no audio available');

    job.state = 'converting';
    // DFPWM is 1 bit per sample, mono, 48 kHz: what the CC speaker plays. ffmpeg gained the format
    // in 5.1; older versions fail here and the message goes up to the app.
    await run('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-i', downloaded,
      '-ac', '1', '-ar', String(RATE), '-f', 'dfpwm', '-y', partial]);
    fs.renameSync(partial, dest);
  } catch (e) {
    try { fs.unlinkSync(partial); } catch (_) { /* did not exist */ }
    job.error = job.state === 'downloading' ? ytDlpError('download failed', e) : 'conversion failed: ' + e.message;
    job.state = 'error';
    return;
  } finally {
    if (downloaded) { try { fs.unlinkSync(downloaded); } catch (_) { /* already gone */ } }
  }

  const size = fs.statSync(dest).size;
  const meta = {
    id,
    title: job.title || 'untitled',
    author: String(info.uploader || info.channel || '').slice(0, 80),
    ...audioData(size),
  };
  fs.writeFileSync(metaFor(id), JSON.stringify(meta));
  job.state = 'ready';
}

async function resolve(q) {
  const target = targetOf(q);
  if (!target) return { error: 'empty request' };
  const id = idFor(target);

  // Converted before: no need to pay for the download and conversion again.
  const ready = metaReady(id);
  if (ready) { jobs.delete(id); return ready; }

  if (!jobs.has(id) && target.startsWith(YOUTUBE_SEARCH)) {
    const track = findCached(target.slice(YOUTUBE_SEARCH.length));
    if (track) return track;
  }

  const d = await dependencies();
  if (!d.ok) return depsError(d);

  const job = jobs.get(id);
  if (job) {
    if (job.track) { jobs.delete(id); return job.track; }
    if (job.state === 'error') { jobs.delete(id); return { error: job.error }; }
    return { id, state: job.state, title: job.title || '', wait: true };
  }

  const fresh = { state: 'searching', title: '', error: null, when: Date.now() };
  jobs.set(id, fresh);
  // Starts the job and answers right away. The `catch` is here because an uncaught error would
  // bring down the whole relay, not just this song.
  prepare(id, target).catch((e) => { fresh.state = 'error'; fresh.error = String((e && e.message) || e); });
  return { id, state: 'searching', title: '', wait: true };
}

// The nth chunk, counting from 1. Returns null past the end; that is how the app knows the song is
// over without trusting the announced duration.
function chunk(id, n) {
  if (!/^[0-9a-f]{16}$/.test(String(id))) return null;
  const file = fileOf(id);
  if (!fs.existsSync(file)) return null;
  const start = (n - 1) * CHUNK;
  const size = fs.statSync(file).size;
  if (n < 1 || start >= size) return null;
  const fd = fs.openSync(file, 'r');
  try {
    const buf = Buffer.alloc(Math.min(CHUNK, size - start));
    fs.readSync(fd, buf, 0, buf.length, start);
    return buf;
  } finally {
    fs.closeSync(fd);
  }
}

module.exports = { resolve, chunk, dependencies, pickTrack, titleToQuery, CHUNK, RATE, CACHE_DIR };
