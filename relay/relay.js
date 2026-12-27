#!/usr/bin/env node
// Mosaic OS relay: the bridge between the Minecraft computers and you (or an AI).
//
//   node relay.js                 port 8765, token generated into .token
//   PORT=9000 node relay.js       another port
//   TOKEN=secret node relay.js    fixed token
//
// Computers connect to    ws://<ip>:<port>/ws/computer
// The web dashboard is at http://<ip>:<port>/
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { WebSocketServer } = require('ws');
const music = require('./music.js');

// The relay once died with code 4 and NO message, after three computers kept dropping and
// reconnecting. Without a trace there is nothing to fix, so the reason is printed before the
// process goes away.
//
// It still exits, on purpose: living on after an unhandled exception means running on state nobody
// can vouch for. Restarting is up to whoever started the relay.
for (const event of ['uncaughtException', 'unhandledRejection']) {
  process.on(event, (error) => {
    console.error(`\n[relay] ${event}:`, (error && error.stack) || error);
    process.exit(1);
  });
}

const PORT = parseInt(process.env.PORT || '8765', 10);
const HOST = process.env.HOST || '0.0.0.0';
const TOKEN_FILE = path.join(__dirname, '.token');
const TIMEOUT = parseInt(process.env.TIMEOUT || '20000', 10);

function loadToken() {
  if (process.env.TOKEN) return process.env.TOKEN;
  if (fs.existsSync(TOKEN_FILE)) return fs.readFileSync(TOKEN_FILE, 'utf8').trim();
  const token = crypto.randomBytes(12).toString('hex');
  fs.writeFileSync(TOKEN_FILE, token + '\n');
  return token;
}
const TOKEN = loadToken();

/** computerId -> { ws, info, connectedAt, lastSeen, address } */
const computers = new Map();
/** requestId -> { resolve, reject, timer } */
const pending = new Map();
/** SSE clients */
const listeners = new Set();
const eventLog = [];
let nextRequestId = 1;

function broadcast(type, payload) {
  const line = `data: ${JSON.stringify({ type, ...payload, at: Date.now() })}\n\n`;
  for (const res of listeners) {
    try { res.write(line); } catch (e) { listeners.delete(res); }
  }
  eventLog.push({ type, ...payload, at: Date.now() });
  while (eventLog.length > 500) eventLog.shift();
}

function ask(id, message, timeoutMs) {
  const computer = computers.get(String(id));
  if (!computer) return Promise.reject(new Error(`computer ${id} is not connected`));
  const reqId = nextRequestId++;
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      pending.delete(reqId);
      reject(new Error('the computer did not answer in time'));
    }, timeoutMs || TIMEOUT);
    pending.set(reqId, { resolve, reject, timer, ws: computer.ws });
    computer.ws.send(JSON.stringify({ ...message, id: reqId }));
  });
}

// ---------------------------------------------------------------- HTTP
function json(res, code, body) {
  const data = JSON.stringify(body);
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Access-Control-Allow-Origin': '*' });
  res.end(data);
}

function authorized(req) {
  const header = req.headers.authorization || '';
  const bearer = header.replace(/^Bearer\s+/i, '');
  const url = new URL(req.url, 'http://x');
  return bearer === TOKEN || url.searchParams.get('token') === TOKEN;
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '', size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > 1024 * 1024) { reject(new Error('body too large')); return; }
      data += c;
    });
    req.on('error', reject);
    req.on('aborted', () => reject(new Error('request interrupted')));
    req.on('end', () => resolve(data));
  });
}

function computerList() {
  return [...computers.entries()].map(([id, c]) => ({
    id: Number(id), label: c.info.label, os: c.info.os, host: c.info.host,
    screen: c.info.screen, address: c.address,
    connectedAt: c.connectedAt, lastSeen: c.lastSeen,
  }));
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const route = url.pathname;

  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'Authorization, Content-Type',
      'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    });
    return res.end();
  }

  // Public ping: used by the "Test" button in the OS Settings.
  if (route === '/api/ping') return json(res, 200, { ok: true, name: 'mosaic-relay', computers: computers.size });

  if (route === '/' || route === '/index.html') {
    const file = path.join(__dirname, 'public', 'index.html');
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    return res.end(fs.readFileSync(file));
  }

  // Serves the repository's /os so an in-game computer can pull a changed file without going
  // through GitHub. Development only: in the game the normal path is still the "Update OS" app,
  // which checks sha1 against the manifest.
  //
  //   http.get("http://<relay>/dev/<token>/lib/audio.lua")
  //
  // The token goes in the path because that is less to get wrong from inside the game than a
  // header. The path is resolved against os/ and checked afterwards: without that, "../../.." would
  // read the whole disk.
  const dev = route.match(/^\/dev\/([^/]+)\/(.+)$/);
  if (dev) {
    if (dev[1] !== TOKEN) return json(res, 401, { error: 'invalid token' });
    const base = path.resolve(__dirname, '..', 'os');
    const file = path.resolve(base, dev[2]);
    if (!file.startsWith(base + path.sep) || !fs.existsSync(file)) {
      return json(res, 404, { error: 'not found' });
    }
    if (!fs.statSync(file).isFile()) return json(res, 404, { error: 'not found' });
    res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
    return res.end(fs.readFileSync(file));
  }

  if (!route.startsWith('/api/')) return json(res, 404, { error: 'not found' });
  if (!authorized(req)) return json(res, 401, { error: 'invalid or missing token' });

  try {
    if (route === '/api/computers' && req.method === 'GET') return json(res, 200, computerList());

    // What is installed on this machine. The app asks before promising anything.
    if (route === '/api/deps' && req.method === 'GET') {
      return json(res, 200, await music.dependencies(url.searchParams.get('reload') === '1'));
    }

    if (route === '/api/music' && req.method === 'GET') {
      const q = url.searchParams.get('q');
      if (!q) return json(res, 400, { error: 'missing ?q=' });
      const meta = await music.resolve(q);
      return json(res, meta.error ? 502 : 200, meta);
    }

    // A raw audio chunk. Outside json() on purpose: it is bytes, not text.
    const bl = route.match(/^\/api\/audio\/([0-9a-f]{16})\/(\d+)$/);
    if (bl && req.method === 'GET') {
      const buf = music.chunk(bl[1], parseInt(bl[2], 10));
      if (!buf) return json(res, 404, { error: 'there is no such chunk' });
      res.writeHead(200, {
        'Content-Type': 'application/octet-stream',
        'Content-Length': buf.length,
        'Access-Control-Allow-Origin': '*',
      });
      return res.end(buf);
    }

    if (route === '/api/events') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache', Connection: 'keep-alive',
        'Access-Control-Allow-Origin': '*',
      });
      res.write(`data: ${JSON.stringify({ type: 'hello', computers: computerList() })}\n\n`);
      listeners.add(res);
      req.on('close', () => listeners.delete(res));
      return;
    }

    const m = route.match(/^\/api\/computers\/(\d+)\/(.+)$/);
    if (!m) return json(res, 404, { error: 'unknown route' });
    const [, id, action] = m;
    const body = req.method === 'GET' || req.method === 'DELETE' ? {} : JSON.parse((await readBody(req)) || '{}');

    const simple = {
      exec: () => ask(id, { type: 'exec', code: body.code }, body.timeout),
      shell: () => ask(id, { type: 'shell', cmd: body.cmd, cols: body.cols, rows: body.rows, timeout: body.timeout }, (body.timeout || 10) * 1000 + 5000),
      screen: () => ask(id, { type: 'screenshot' }),
      info: () => ask(id, { type: 'info' }),
      ps: () => ask(id, { type: 'ps' }),
      kill: () => ask(id, { type: 'kill', pid: body.pid }),
      launch: () => ask(id, { type: 'launch', path: body.path, args: body.args }),
      notify: () => ask(id, { type: 'notify', text: body.text, secs: body.secs }),
      inject: () => ask(id, { type: 'inject', name: body.name, args: body.args }),
      ls: () => ask(id, { type: 'fs.list', path: url.searchParams.get('path') || '/' }),
      reboot: () => ask(id, { type: 'reboot' }),
      shutdown: () => ask(id, { type: 'shutdown' }),
    };

    if (action === 'file') {
      const p = url.searchParams.get('path');
      if (!p) return json(res, 400, { error: '?path= is required' });
      if (req.method === 'GET') return json(res, 200, await ask(id, { type: 'fs.read', path: p }));
      if (req.method === 'PUT') return json(res, 200, await ask(id, { type: 'fs.write', path: p, content: body.content !== undefined ? body.content : '' }));
      if (req.method === 'DELETE') return json(res, 200, await ask(id, { type: 'fs.delete', path: p }));
      return json(res, 405, { error: 'method not supported' });
    }

    if (simple[action]) return json(res, 200, await simple[action]());
    return json(res, 404, { error: 'unknown action: ' + action });
  } catch (err) {
    return json(res, 502, { error: err.message });
  }
});

// ---------------------------------------------------------------- WebSocket
const wss = new WebSocketServer({ server, path: '/ws/computer', maxPayload: 1024 * 1024 });

wss.on('connection', (ws, req) => {
  const header = req.headers.authorization || '';
  if (header.replace(/^Bearer\s+/i, '') !== TOKEN) {
    ws.close(1008, 'invalid token');
    console.log(`[relay] connection refused (token) from ${req.socket.remoteAddress}`);
    return;
  }
  let id = null;
  const address = req.socket.remoteAddress;

  ws.on('message', (raw) => {
    let msg;
    try { msg = JSON.parse(raw.toString()); } catch (e) { return; }

    if (!msg || typeof msg !== 'object' || Array.isArray(msg)) return;
    if (msg.type === 'hello') {
      if (id !== null || !Number.isSafeInteger(msg.id) || msg.id < 0) {
        ws.close(1008, 'invalid identity'); return;
      }
      const previous = computers.get(String(msg.id));
      if (previous) previous.ws.close(1008, 'connection replaced');
      id = String(msg.id);
      computers.set(id, { ws, info: msg, connectedAt: Date.now(), lastSeen: Date.now(), address });
      console.log(`[relay] computer #${id} (${msg.label || 'no name'}) connected from ${address}`);
      broadcast('connected', { computer: computerList().find((c) => String(c.id) === id) });
      return;
    }

    if (id === null || computers.get(id)?.ws !== ws) return;
    computers.get(id).lastSeen = Date.now();

    if (msg.type === 'event') {
      broadcast('game_event', { computer: Number(id), name: msg.name, args: msg.args });
      return;
    }

    const wait = pending.get(msg.id);
    if (!wait || wait.ws !== ws) return;
    clearTimeout(wait.timer);
    pending.delete(msg.id);
    if (msg.ok) wait.resolve(msg.result === undefined ? true : msg.result);
    else wait.reject(new Error(msg.error || 'error on the computer'));
  });

  ws.on('close', () => {
    for (const [requestId, wait] of pending) {
      if (wait.ws === ws) {
        clearTimeout(wait.timer); pending.delete(requestId);
        wait.reject(new Error('the computer disconnected'));
      }
    }
    if (id && computers.get(id) && computers.get(id).ws === ws) {
      computers.delete(id);
      console.log(`[relay] computer #${id} disconnected`);
      broadcast('disconnected', { computer: Number(id) });
    }
  });
  ws.on('error', () => {});
});

server.listen(PORT, HOST, () => {
  const nets = require('os').networkInterfaces();
  const ips = [];
  for (const list of Object.values(nets)) {
    for (const n of list || []) if (n.family === 'IPv4' && !n.internal) ips.push(n.address);
  }
  console.log('');
  console.log('  Mosaic OS - relay');
  console.log('  ─────────────────────────────────────────────');
  console.log(`  Dashboard:   http://localhost:${PORT}/`);
  console.log(`  Token:       ${TOKEN}`);
  console.log('');
  console.log('  In the game, open Settings > Relay and enter:');
  for (const ip of ips.length ? ips : ['<your-ip>']) {
    console.log(`     ws://${ip}:${PORT}/ws/computer`);
  }
  console.log(`     token: ${TOKEN}`);
  console.log('');
  console.log('  For a friend\'s server to reach your PC, use your Radmin/Hamachi IP');
  console.log('  (or forward the port on your router). Details in relay/README.md.');
  console.log('');
});
