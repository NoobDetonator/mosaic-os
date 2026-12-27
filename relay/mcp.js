#!/usr/bin/env node
// MCP server: exposes the Minecraft computers as tools for Claude Code.
//
//   claude mcp add mosaic -- node <path>/relay/mcp.js
//
// Reaches the relay at MOSAIC_RELAY (default http://localhost:8765) with MOSAIC_TOKEN (default: the
// contents of relay/.token).
'use strict';
const fs = require('fs');
const path = require('path');
const { McpServer } = require('@modelcontextprotocol/sdk/server/mcp.js');
const { StdioServerTransport } = require('@modelcontextprotocol/sdk/server/stdio.js');
const { z } = require('zod');

const RELAY = process.env.MOSAIC_RELAY || 'http://localhost:8765';
const TOKEN_FILE = path.join(__dirname, '.token');
const TOKEN = process.env.MOSAIC_TOKEN
  || (fs.existsSync(TOKEN_FILE) ? fs.readFileSync(TOKEN_FILE, 'utf8').trim() : '');

async function api(route, options) {
  const res = await fetch(RELAY + '/api' + route, {
    ...options,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + TOKEN },
  });
  const data = await res.json().catch(() => ({ error: 'invalid answer from the relay' }));
  if (!res.ok) throw new Error(data.error || ('HTTP ' + res.status));
  return data;
}

const text = (value) => ({
  content: [{ type: 'text', text: typeof value === 'string' ? value : JSON.stringify(value, null, 2) }],
});

const server = new McpServer({ name: 'mosaic-os', version: '0.1.0' });

server.tool('list_computers', 'Lists the Minecraft computers connected to the relay.', {}, async () =>
  text(await api('/computers')));

server.tool('computer_info', 'Details of one computer: screen, free space, connected peripherals.',
  { id: z.number().describe('Computer ID') },
  async ({ id }) => text(await api(`/computers/${id}/info`)));

server.tool('exec_lua', 'Runs Lua code on the computer and returns what was printed and returned.',
  { id: z.number(), code: z.string().describe('Lua code, e.g. return os.getComputerLabel()') },
  async ({ id, code }) => text(await api(`/computers/${id}/exec`, { method: 'POST', body: JSON.stringify({ code }) })));

server.tool('run_shell', 'Runs a CraftOS shell command (ls, edit, programs) and returns its output.',
  { id: z.number(), cmd: z.string(), timeout: z.number().optional() },
  async ({ id, cmd, timeout }) => text(await api(`/computers/${id}/shell`, { method: 'POST', body: JSON.stringify({ cmd, timeout }) })));

server.tool('read_file', 'Reads a file from the computer.',
  { id: z.number(), path: z.string() },
  async ({ id, path: p }) => text(await api(`/computers/${id}/file?path=${encodeURIComponent(p)}`)));

server.tool('write_file', 'Writes (or overwrites) a file on the computer.',
  { id: z.number(), path: z.string(), content: z.string() },
  async ({ id, path: p, content }) => text(await api(`/computers/${id}/file?path=${encodeURIComponent(p)}`,
    { method: 'PUT', body: JSON.stringify({ content }) })));

server.tool('list_files', 'Lists the files in a folder of the computer.',
  { id: z.number(), path: z.string().default('/') },
  async ({ id, path: p }) => text(await api(`/computers/${id}/ls?path=${encodeURIComponent(p)}`)));

server.tool('delete_file', 'Deletes a file or folder from the computer.',
  { id: z.number(), path: z.string() },
  async ({ id, path: p }) => text(await api(`/computers/${id}/file?path=${encodeURIComponent(p)}`, { method: 'DELETE' })));

server.tool('screenshot', 'Captures the computer screen as text (one line per screen row).',
  { id: z.number() },
  async ({ id }) => {
    const s = await api(`/computers/${id}/screen`);
    return text(s.lines.map((l) => l.text.replace(/\s+$/, '')).join('\n'));
  });

server.tool('launch_app', 'Opens a program in a Mosaic OS window.',
  { id: z.number(), path: z.string().describe('e.g. /os/apps/files.lua') },
  async ({ id, path: p }) => text(await api(`/computers/${id}/launch`, { method: 'POST', body: JSON.stringify({ path: p }) })));

server.tool('list_processes', 'Lists the windows and services running on the computer.',
  { id: z.number() },
  async ({ id }) => text(await api(`/computers/${id}/ps`)));

server.tool('kill_process', 'Closes a window/process by id.',
  { id: z.number(), pid: z.number() },
  async ({ id, pid }) => text(await api(`/computers/${id}/kill`, { method: 'POST', body: JSON.stringify({ pid }) })));

server.tool('notify', 'Shows a notice on the computer screen.',
  { id: z.number(), text: z.string(), secs: z.number().optional() },
  async ({ id, text: t, secs }) => text(await api(`/computers/${id}/notify`, { method: 'POST', body: JSON.stringify({ text: t, secs }) })));

server.tool('send_input', 'Sends keys or text to the computer (as if you typed them).',
  {
    id: z.number(),
    event: z.enum(['char', 'key', 'paste', 'mouse_click']).describe('char=one letter, key=key code, paste=text, mouse_click=click'),
    args: z.array(z.any()).describe('event arguments, e.g. ["a"] or [257,false] or [1,10,5]'),
  },
  async ({ id, event, args }) => text(await api(`/computers/${id}/inject`, { method: 'POST', body: JSON.stringify({ name: event, args }) })));

async function main() {
  await server.connect(new StdioServerTransport());
}
main().catch((err) => {
  console.error('mosaic mcp:', err.message);
  process.exit(1);
});
