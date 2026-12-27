#!/usr/bin/env node
// Relay integration test: starts the server, connects a fake computer that speaks the same protocol
// as os/net/relay.lua, and exercises the HTTP API end to end.
'use strict';
const { spawn } = require('child_process');
const { createHash } = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const WebSocket = require('../relay/node_modules/ws');

const PORT = 8791;
const TOKEN = 'test-token';
const BASE = `http://127.0.0.1:${PORT}`;
const relayPath = path.join(__dirname, '..', 'relay', 'relay.js');

let failures = 0, passed = 0;
const w = (s) => fs.writeSync(1, s + '\n');
function check(cond, msg) {
  if (cond) passed++;
  else { failures++; w(' - ' + msg); }
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function api(route, options = {}) {
  const res = await fetch(BASE + '/api' + route, {
    ...options,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + TOKEN, ...options.headers },
  });
  return { status: res.status, body: await res.json().catch(() => null) };
}

// Fake computer: answers as os/net/relay.lua would.
function fakeComputer(id) {
  const ws = new WebSocket(`ws://127.0.0.1:${PORT}/ws/computer`, { headers: { Authorization: 'Bearer ' + TOKEN } });
  ws.on('open', () => ws.send(JSON.stringify({ type: 'hello', id, label: 'test', os: 'Mosaic OS 0.1.0', host: 'emu' })));
  ws.on('message', (raw) => {
    const msg = JSON.parse(raw.toString());
    const reply = (ok, value) => ws.send(JSON.stringify(ok ? { id: msg.id, ok: true, result: value } : { id: msg.id, ok: false, error: value }));
    switch (msg.type) {
      case 'exec': return reply(true, { output: 'hello', returns: [String(id)] });
      case 'info': return reply(true, { id, label: 'test', free: 12345 });
      case 'screenshot': return reply(true, { w: 3, h: 1, lines: [{ text: 'abc', fg: '000', bg: 'fff' }] });
      case 'fs.read': return reply(true, { path: msg.path, content: 'contents', size: 8 });
      case 'fs.write': return reply(true, { path: msg.path, size: (msg.content || '').length });
      case 'fs.list': return reply(true, { path: msg.path, entries: [{ name: 'os', path: '/os', isDir: true, size: 0 }] });
      case 'ps': return reply(true, [{ id: 1, title: 'Terminal', focused: true }]);
      case 'notify': return reply(true, true);
      case 'kill': return reply(false, 'process not found');
      default: return reply(false, 'unknown command: ' + msg.type);
    }
  });
  return ws;
}

(async () => {
  const cache = fs.mkdtempSync(path.join(os.tmpdir(), 'mosaic-relay-test-'));
  const music = 'test song';
  const id = createHash('sha1').update('ytsearch1:' + music).digest('hex').slice(0, 16);
  const audioPath = path.join(cache, id + '.dfpwm');
  const metaPath = path.join(cache, id + '.json');
  const bytes = 16 * 1024 + 100;
  fs.writeFileSync(audioPath, Buffer.alloc(bytes, 0xaa));
  fs.writeFileSync(metaPath, JSON.stringify({
    id, title: 'Acústica track (live)', author: 'Test band', duration: 40, bytes: 0, chunks: 1,
  }));
  const relay = spawn('node', [relayPath], {
    env: { ...process.env, HOST: '127.0.0.1', PORT: String(PORT), TOKEN, MOSAIC_CACHE: cache },
    stdio: 'ignore',
  });
  try {
    await sleep(900);

    const ping = await api('/ping');
    check(ping.status === 200 && ping.body.ok === true, 'the relay ping failed');

    const meta = await api('/music?q=' + encodeURIComponent(music));
    check(meta.status === 200 && meta.body.state === 'ready', 'the cached song did not become ready');
    check(meta.body?.duration === bytes / 6000 && meta.body.bytes === bytes && meta.body.chunks === 2,
      'song duration and chunks must come from the cached DFPWM');

    const byTitle = await api('/music?q=' + encodeURIComponent('ACUSTICA TRACK band'));
    check(byTitle.status === 200 && byTitle.body?.id === id && byTitle.body.state === 'ready',
      'searching by title and artist must reuse the cached audio');

    const last = await fetch(`${BASE}/api/audio/${id}/2`, { headers: { Authorization: `Bearer ${TOKEN}` } });
    check(last.status === 200 && Buffer.from(await last.arrayBuffer()).equals(Buffer.alloc(100, 0xaa)),
      'the last chunk must carry only the remaining bytes');

    const noAuth = await fetch(BASE + '/api/computers');
    check(noAuth.status === 401, 'the API accepted a request without a token');

    const empty = await api('/computers');
    check(Array.isArray(empty.body) && empty.body.length === 0, 'the list should start empty');

    const pc = fakeComputer(7);
    await sleep(500);

    const list = await api('/computers');
    check(list.body.length === 1 && list.body[0].id === 7, 'the computer did not show up in the list');
    check(list.body[0].label === 'test', 'the computer label did not arrive');

    const exec = await api('/computers/7/exec', { method: 'POST', body: JSON.stringify({ code: 'return 1' }) });
    check(exec.status === 200 && exec.body.output === 'hello', 'exec did not return the output');
    check(exec.body.returns[0] === '7', 'exec did not return the return value');

    const info = await api('/computers/7/info');
    check(info.body.free === 12345, 'info did not arrive');

    const screen = await api('/computers/7/screen');
    check(screen.body.lines[0].text === 'abc', 'the screenshot did not arrive');

    const read = await api('/computers/7/file?path=/x.lua');
    check(read.body.content === 'contents', 'reading a file failed');

    const write = await api('/computers/7/file?path=/y.lua', { method: 'PUT', body: JSON.stringify({ content: 'abc' }) });
    check(write.body.size === 3, 'writing a file failed');

    const ls = await api('/computers/7/ls?path=/');
    check(ls.body.entries[0].name === 'os', 'listing a folder failed');

    const ps = await api('/computers/7/ps');
    check(ps.body[0].title === 'Terminal', 'listing processes failed');

    const kill = await api('/computers/7/kill', { method: 'POST', body: JSON.stringify({ pid: 99 }) });
    check(kill.status === 502 && /not found/.test(kill.body.error), 'a computer error did not become an HTTP error');

    const missing = await api('/computers/99/exec', { method: 'POST', body: JSON.stringify({ code: 'x' }) });
    check(missing.status === 502 && /is not connected/.test(missing.body.error), 'a missing computer should give an error');

    // Game events arrive through the SSE stream
    const es = await fetch(BASE + '/api/events?token=' + TOKEN);
    const reader = es.body.getReader();
    await reader.read(); // hello
    pc.send(JSON.stringify({ type: 'event', name: 'redstone', args: [] }));
    const got = await Promise.race([
      reader.read().then((r) => new TextDecoder().decode(r.value)),
      sleep(2000).then(() => ''),
    ]);
    check(got.includes('game_event') && got.includes('redstone'), 'the game event did not reach the SSE stream');
    reader.cancel().catch(() => {});

    pc.close();
    await sleep(400);
    const after = await api('/computers');
    check(after.body.length === 0, 'the computer did not leave the list on disconnect');
  } catch (err) {
    failures++;
    w(' - exception: ' + err.message);
  } finally {
    relay.kill();
    fs.unlinkSync(audioPath);
    fs.unlinkSync(metaPath);
    fs.rmdirSync(cache);
  }

  w(`Relay integration: ${passed} ok, ${failures} failures`);
  process.exit(failures === 0 ? 0 : 1);
})();
