#!/usr/bin/env node
// Runs Mosaic OS inside CraftOS-PC (a real CC:Tweaked implementation), without opening a window.
//
//   node tools/craftos.js test          kernel self-check on the real ROM
//   node tools/craftos.js boot [secs]   boots the real OS and shows the final screen
//   node tools/craftos.js exec "<lua>"  runs a Lua snippet and shows the screen
//   node tools/craftos.js run <file>    runs a .lua from the host inside the computer
//   node tools/craftos.js bench         measures the compositor, icons and kernel
//
// Every command accepts --size WxH (default 51x19, the advanced computer). The target is 80x30,
// which needs a change in the server's computercraft-server.toml; 51x19 must keep working. NOTE:
// only graphics mode (shot) honours the size. Headless CraftOS-PC ignores defaultWidth and
// computerWidth and always runs 51x19, so test and bench measure at that size.
//
// Difference from tools/test.js (our own emulator in JS): here the original ROM, shell, edit/paint
// and window API run. In exchange, CraftOS-PC 2.8+ ships a newer ROM than the target (Minecraft
// 1.16.5 / CC:T ~1.101), so it does NOT catch APIs that are too new nor Lua 5.2 syntax;
// tools/lint.js does. To test on the exact in-game ROM, use --rom with the lua/ folder extracted
// from the mod jar.
'use strict';
const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const os = require('os');

const ROOT = path.resolve(__dirname, '..');
const CANDIDATES = [
  process.env.CRAFTOS,
  'C:\\Program Files\\CraftOS-PC\\CraftOS-PC_console.exe',
  'C:\\Program Files (x86)\\CraftOS-PC\\CraftOS-PC_console.exe',
  path.join(process.env.LOCALAPPDATA || '', 'Programs', 'CraftOS-PC', 'CraftOS-PC_console.exe'),
  '/usr/bin/craftos',
  '/usr/local/bin/craftos',
];

function findCraftos() {
  for (const c of CANDIDATES) if (c && fs.existsSync(c)) return c;
  console.error('CraftOS-PC not found. Install it from https://www.craftos-pc.cc/ or point the');
  console.error('CRAFTOS variable at the executable (CraftOS-PC_console.exe on Windows).');
  process.exit(2);
}

const EXE = findCraftos();
const DATA = path.join(os.tmpdir(), 'mosaic-craftos');
const COMPUTER = path.join(DATA, 'computer', '0');

// Wipes the computer on every run so the test always starts from zero.
function resetComputer() {
  fs.rmSync(COMPUTER, { recursive: true, force: true });
  fs.mkdirSync(COMPUTER, { recursive: true });
  // /os is mounted from the repository folder itself, so whatever the OS writes to /os/var
  // (seeded.json, logs) lands in the repo and does NOT die with the computer. Without this clean-up
  // the next run starts on stale state: that is how the desktop once came up empty.
  fs.rmSync(path.join(ROOT, 'os', 'var'), { recursive: true, force: true });
  writeSize();
}

// Headless output is a terminal dump on every screen change: its tail is the final state.
function lastScreen(raw, lines) {
  const clean = raw.replace(/\r/g, '').split('\n').map((l) => l.replace(/\s+$/, ''));
  while (clean.length && clean[clean.length - 1] === '') clean.pop();
  return clean.slice(-(lines || 19)).join('\n');
}

function run(args, timeoutMs) {
  const res = spawnSync(EXE, ['--headless', '-d', DATA, ...args], {
    encoding: 'utf8', timeout: timeoutMs || 120000, input: '',
    windowsHide: true,
  });
  return { out: (res.stdout || '') + (res.stderr || ''), status: res.status };
}

const mounts = (rw) => [
  // The test helpers (fake peripherals) live in tools/test and are loaded by path from inside CC.
  // Our own emulator already mounts that as /test; without the same here, run.lua would get "File
  // not found" only on CraftOS.
  '--mount-ro', `/test=${path.join(ROOT, 'tools', 'test')}`,
  rw ? '--mount-rw' : '--mount-ro', `/os=${path.join(ROOT, 'os')}`,
];

const cmd = process.argv[2] || 'test';
// Positional arguments, skipping options and their values. Without this the value of --size became
// the `shot` output file name.
const positional = [];
for (let i = 3; i < process.argv.length; i++) {
  if (process.argv[i] === '--size' || process.argv[i] === '--rom') { i++; continue; }
  if (process.argv[i].startsWith('--')) continue;
  positional.push(process.argv[i]);
}
const arg = positional[0] || null;

// Terminal size: CraftOS-PC reads it from config/global.json in its data folder.
const sizeArg = process.argv.indexOf('--size');
const SIZE = sizeArg > 0 && process.argv[sizeArg + 1]
  ? process.argv[sizeArg + 1].toLowerCase().split('x').map(Number)
  : [51, 19];
// `extra` goes into global.json along with the size. The `live` mode uses it to allow the local
// address: CraftOS-PC also blocks local IPs by default (http_blacklist), like the in-game CC:T does
// with its $private rule.
function writeSize(extra) {
  const dir = path.join(DATA, 'config');
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, 'global.json'),
    JSON.stringify({ defaultWidth: SIZE[0], defaultHeight: SIZE[1], ...(extra || {}) }, null, 2));
  // Size per computer. Not even this works headless, but graphics mode obeys it.
  fs.writeFileSync(path.join(dir, '0.json'),
    JSON.stringify({ computerWidth: SIZE[0], computerHeight: SIZE[1], isColor: true }, null, 2));
}

// ---------------------------------------------------------------- live
// A real Mosaic to PLAY WITH, not to photograph: graphics window, a speaker that makes sound,
// monitors, and the relay on. The closest to the game without the game.
//
//   node tools/craftos.js live [--size 80x30]
//
// Three things must be set up for music to play here, the same three as in Minecraft:
//   1. CraftOS-PC blocks local IPs by default (http_blacklist), like CC:T's $private;
//   2. the computer needs a speaker attached (periphemu);
//   3. the OS needs the relay address in its settings.
if (cmd === 'live') {
  const { spawn } = require('child_process');
  const PORT = parseInt(process.env.PORT || '8765', 10);
  const relayDir = path.join(ROOT, 'relay');
  const tokenFile = path.join(relayDir, '.token');

  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const ping = async () => {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/api/ping`);
      return r.ok;
    } catch (_) { return false; }
  };

  (async () => {
    // Uses a relay that is already running and starts one only if there is none. A second one would
    // give "port in use", an error that explains nothing.
    let myRelay = null;
    if (await ping()) {
      console.log(`relay: already running on port ${PORT}`);
    } else {
      if (!fs.existsSync(path.join(relayDir, 'node_modules'))) {
        console.error('Run `cd relay && npm install` first.');
        process.exit(2);
      }
      myRelay = spawn(process.execPath, ['relay.js'], {
        cwd: relayDir, env: { ...process.env, PORT: String(PORT) },
        stdio: ['ignore', 'ignore', 'inherit'],
      });
      for (let i = 0; i < 30 && !(await ping()); i++) await wait(300);
      if (!(await ping())) { console.error('the relay did not start'); process.exit(1); }
      console.log(`relay: started one on port ${PORT} (it dies with this window)`);
    }

    const token = fs.existsSync(tokenFile) ? fs.readFileSync(tokenFile, 'utf8').trim() : '';

    resetComputer();
    // Empty http_blacklist: without it the computer cannot reach the relay on 127.0.0.1, exactly
    // the $private trap of the game.
    writeSize({ http_blacklist: [], http_whitelist: ['*'], http_enable: true, http_websocket_enabled: true });
    fs.copyFileSync(path.join(ROOT, 'startup.lua'), path.join(COMPUTER, 'startup.lua'));

    const OUT = path.join(DATA, 'out');
    fs.rmSync(OUT, { recursive: true, force: true });
    fs.mkdirSync(OUT, { recursive: true });
    // periphemu is an emulator extension (forbidden in os/), which is why it lives out here.
    fs.writeFileSync(path.join(OUT, 'peripherals.lua'), [
      'if not periphemu then return end',
      'pcall(periphemu.create, "left", "speaker")',
      '-- Monitors to try the taskbar\'s "To <monitor>" menu. In graphics mode each one',
      '-- opens its own window; in headless mode CraftOS-PC refuses to create them.',
      'pcall(periphemu.create, "top", "monitor")',
      'pcall(periphemu.create, "right", "monitor")',
    ].join('\n'));

    // CC's .settings is a LUA table (textutils.serialize), not JSON: `{"a":"b"}` does not load, and
    // it fails silently, leaving the OS with no relay at all.
    fs.writeFileSync(path.join(COMPUTER, '.settings'), [
      '{',
      `  ["mosaic.relay.url"] = "ws://127.0.0.1:${PORT}/ws/computer",`,
      `  ["mosaic.relay.token"] = "${token.replace(/"/g, '')}",`,
      '  ["mosaic.sound.enabled"] = true,',
      '  ["mosaic.sound.volume"] = 1,',
      '  ["mosaic.autostart"] = {',
      '    "/out/peripherals.lua",',
      '  },',
      '}',
      '',
    ].join('\n'));

    // `--check` does the same setup but runs headless and verifies it instead of opening the
    // window. It keeps the setup from rotting quietly: if the .settings format changes or musicd
    // stops seeing the relay, this complains.
    if (process.argv.includes('--check')) {
      fs.writeFileSync(path.join(OUT, 'check.lua'), [
        'sleep(2)',   // let the peripherals and services come up',
        'local L = {}',
        'local function say(k, v) L[#L + 1] = k .. "=" .. tostring(v) end',
        'say("relay.url", settings.get("mosaic.relay.url"))',
        'say("speaker", peripheral.find("speaker") ~= nil)',
        'local st = mosaic.musicStatus and mosaic.musicStatus()',
        'say("musicd", st ~= nil)',
        'say("musicd.relay", st and st.relay)',
        'say("musicd.hasSound", st and st.hasSound)',
        'local doc, err = mosaic.lib("httpx").gatewayJSON("/api/deps")',
        'say("relay.deps", doc and (tostring(doc.ok) .. " missing:" .. table.concat(doc.missing or {}, ",")) or ("ERROR " .. tostring(err)))',
        'local h = fs.open("/out/live.txt", "w") h.write(table.concat(L, "\\n")) h.close()',
        'os.shutdown()',
      ].join('\n'));
      fs.writeFileSync(path.join(COMPUTER, '.settings'),
        fs.readFileSync(path.join(COMPUTER, '.settings'), 'utf8')
          .replace('"/out/peripherals.lua",', '"/out/peripherals.lua",\n    "/out/check.lua",'));
      run([...mounts(true), '--mount-rw', `/out=${OUT}`], 60000);
      const rel = path.join(OUT, 'live.txt');
      if (myRelay) myRelay.kill();
      if (!fs.existsSync(rel)) { console.error('the OS did not get to check anything'); process.exit(1); }
      const text = fs.readFileSync(rel, 'utf8');
      console.log(text);
      const bad = /=(false|nil)|ERROR/.test(text);
      process.exit(bad ? 1 : 0);
    }

    console.log('');
    console.log('  Mosaic live on CraftOS-PC');
    console.log('  ---------------------------------------------');
    console.log(`  relay:       http://127.0.0.1:${PORT}/`);
    console.log('  speaker:     left      monitors: top, right');
    console.log('  sound:       open Music, paste a link or type a name');
    console.log('  monitor:     right-click a taskbar button');
    console.log('');
    console.log('  Close the CraftOS-PC window to quit.');
    console.log('');

    const gui = EXE.replace('_console', '');
    const child = spawn(gui, ['-d', DATA, ...mounts(true), '--mount-rw', `/out=${OUT}`],
      { stdio: 'inherit' });
    child.on('close', () => { if (myRelay) myRelay.kill(); process.exit(0); });
  })();
  return;
}

if (cmd === 'bench') {
  resetComputer();
  // The report goes to a file, not the screen: it outgrew the 19 terminal lines and the last
  // measurements scrolled away unnoticed.
  const OUT = path.join(DATA, 'out');
  fs.rmSync(OUT, { recursive: true, force: true });
  fs.mkdirSync(OUT, { recursive: true });
  run([...mounts(true), '--mount-rw', `/out=${OUT}`,
    '--script', path.join(ROOT, 'tools', 'test', 'bench.lua')]);
  const rel = path.join(OUT, 'bench.txt');
  if (!fs.existsSync(rel)) {
    console.error('The bench wrote no /out/bench.txt; it probably broke before the report.');
    process.exit(1);
  }
  const text = fs.readFileSync(rel, 'utf8');
  console.log(text);
  // Keeps the last measurement, to diff one optimisation against another.
  const dest = positional[1] || path.join(ROOT, 'docs', 'bench-latest.txt');
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, text);
  process.exit(0);
}

if (cmd === 'test') {
  // TWO suites, and both always run:
  //   run.lua         the kernel, the libs and the apps opening
  //   regression.lua  cases that broke once (sha1, transactional update)
  //
  // The regression suite runs ONLY here, not on the JS emulator: that emulator's JSON serialiser
  // cannot take fengari's `%d`. It was orphaned for a while, with no command running it, while
  // covering the most dangerous part of the OS: the update that swaps files underneath it.
  function suite(script, timeout) {
    resetComputer();
    fs.copyFileSync(path.join(ROOT, 'startup.lua'), path.join(COMPUTER, 'startup.lua'));
    const { out, status } = run([...mounts(true), '--script', path.join(ROOT, 'tools', 'test', script)], timeout);
    const result = out.replace(/\r/g, '').split('\n')
      .map((l) => l.replace(/\s+$/, ''))
      .filter((l) => /self-check:|^\s+- /.test(l));
    // Lines repeat on every frame; we keep the last occurrence of each.
    const seen = new Set();
    let unique = [];
    for (const l of result.reverse()) if (!seen.has(l.trim())) { seen.add(l.trim()); unique.unshift(l.trim()); }
    // Headless dumps the screen on every change, so the SAME sentence shows up half typed several
    // times, all on the SAME output line:
    //   "Regression   Regression self-check:   Regression self-check: 26 ok, 0 failures"
    // That is why filtering repeated lines is not enough: we take the last complete occurrence
    // inside the line.
    const FULL_LINE = /[A-Za-z]+ self-check: \d+ ok, \d+ failures/g;
    unique = unique.map((l) => {
      const m = l.match(FULL_LINE);
      return m ? m[m.length - 1] : l;
    });
    if (unique.length) { console.log(unique.join('\n')); return status || 0; }
    // Without the self-check line the test aborted before the end (syntax error, missing file,
    // stuck computer). That is NOT success: exiting with 0 here once let a red commit through.
    console.log(`(${script} reached no result; final screen:)`);
    console.log(lastScreen(out));
    return 1;
  }
  // run.lua gets generous time: the clock is real here, and the tests that wait for a service
  // heartbeat (music) cost real seconds, not virtual steps as in the emulator.
  const a = suite('run.lua', 300000);
  const b = suite('regression.lua', 120000);
  process.exit(a || b);
}

// Boots the OS and takes a real PNG screenshot (CraftOS-PC pixels, font and colours). Needs
// graphics mode: a window opens for a few seconds and closes by itself.
function bootAndShoot(actions, secs, outFile) {
  resetComputer();
  fs.copyFileSync(path.join(ROOT, 'startup.lua'), path.join(COMPUTER, 'startup.lua'));
  const SHOTS = path.join(DATA, 'screenshots');
  fs.rmSync(SHOTS, { recursive: true, force: true });
  const OUT = path.join(DATA, 'out');
  fs.rmSync(OUT, { recursive: true, force: true });
  fs.mkdirSync(OUT, { recursive: true });
  fs.cpSync(path.join(ROOT, 'examples', 'todo'), OUT, { recursive: true });
  fs.writeFileSync(path.join(OUT, 'snap.lua'), [
    'mosaic.minimize()',
    `sleep(${secs})`,
    ...actions,
    // term.screenshot is a CraftOS-PC extension; it captures the real screen, not the redirect.
    'local shoot = term.screenshot or (term.native and term.native().screenshot)',
    'if shoot then pcall(shoot) end',
    'sleep(1)',
    'os.shutdown()',
  ].join('\n'));
  fs.writeFileSync(path.join(COMPUTER, '.settings'),
    '{\n  ["mosaic.autostart"] = {\n    "/out/snap.lua",\n  },\n}\n');

  spawnSync(EXE.replace('_console', ''), ['-d', DATA, ...mounts(true), '--mount-rw', `/out=${OUT}`], {
    encoding: 'utf8', timeout: (secs + 30) * 1000, input: '', windowsHide: true,
  });

  if (!fs.existsSync(SHOTS)) return null;
  const files = fs.readdirSync(SHOTS).filter((f) => /\.(png|bmp|webp)$/.test(f)).sort();
  if (!files.length) return null;
  const src = path.join(SHOTS, files[files.length - 1]);
  const dest = outFile || path.join(ROOT, 'tools', 'shots', files[files.length - 1]);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.copyFileSync(src, dest);
  return dest;
}

if (cmd === 'shot') {
  // Installs the example program the same way as someone dragging the files in.
  const installExample = [
    'local pr, fx = mosaic.lib("programs"), mosaic.lib("fsx")',
    'local r = mosaic.require("apps.registry")',
    'local function file(n) return { name = n, data = fx.readBinary("/out/" .. n) } end',
    'assert(pr.install(assert(pr.prepare(file("todo.lua"), nil, { file("todo.nfp") }))))',
    'mosaic.emit("apps_changed") sleep(0.5)',
  ];
  const special = {
    install: [...installExample, 'fx.write("/garden.lua", "print(1)")',
      'r.open(r.byId("install")) sleep(1.5)'],
    todo: [...installExample,
      'fx.writeJSON("/home/todo.json", { { text = "Refill the furnaces", done = true },',
      '  { text = "Plant wheat on floor 2", done = false }, { text = "Sort the chest by the door", done = false } })',
      'r.open(r.byId("user:to-do")) sleep(1.5)'],
    pointer: ['mosaic.togglePointer()', 'local p = mosaic.pointer()', 'p.x, p.y = 20, 8', 'sleep(1)'],
    // Right-click on the desktop and then "About", to photograph the dialog with the logo. It picks
    // by keyboard (End goes to the last item) instead of clicking a fixed row, because the menu
    // length changes. Row 15 is empty desktop at both 51x19 and 80x30.
    about: ['os.queueEvent("mouse_click", 2, 30, 15)', 'sleep(1)',
            'os.queueEvent("key", keys["end"], false)', 'sleep(0.5)',
            'os.queueEvent("key", keys.enter, false)', 'sleep(2)'],
    // Start menu open plus a right-click on one of its programs. The height comes from the terminal
    // itself so the scenario works at 51x19 and 80x30. The Programs folder, to check every icon at
    // once.
    programs: ['mosaic.require("apps.registry").openFile("/home/programs")', 'sleep(2)'],
    // The calculator with real history: types some math before the shot, or it would be just an
    // empty window. `calcpad` opens the button keypad with F2.
    calc: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'local function enter(s) for i = 1, #s do os.queueEvent("char", s:sub(i, i)) end os.queueEvent("key", keys.enter, false) sleep(0.6) end',
                'enter("2(3+4)")', 'enter("radius = 12")', 'enter("2pi radius")',
                'enter("5!+sqrt(81)")', 'enter("1/0")', 'sleep(0.5)'],
    calcpad: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'local function enter(s) for i = 1, #s do os.queueEvent("char", s:sub(i, i)) end os.queueEvent("key", keys.enter, false) sleep(0.6) end',
                'enter("2(3+4)")', 'enter("radius = 12")', 'enter("2pi radius")',
                'enter("5!+sqrt(81)")', 'enter("1/0")', 'sleep(0.5)',
                'os.queueEvent("key", keys.f2, false)', 'sleep(1.2)'],
    // Blocks tab. The click goes to the tab row of the calculator window, found through
    // mosaic.list() instead of a fixed coordinate: windows open in a cascade.
    calcblocks: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'for _, p in ipairs(mosaic.list()) do if p.title == "Calculator" then',
                '  os.queueEvent("mouse_click", 1, p.x + 10, p.y + p.h) end end',
                'sleep(1.5)'],
    // Graph tab. Same trick as calcblocks, with the button further right.
    calcgraph: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'for _, p in ipairs(mosaic.list()) do if p.title == "Calculator" then',
                '  os.queueEvent("mouse_click", 1, p.x + 20, p.y + p.h) end end',
                'sleep(2)'],
    calcchests: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'for _, p in ipairs(mosaic.list()) do if p.title == "Calculator" then',
                '  os.queueEvent("mouse_click", 1, p.x + 31, p.y + p.h) end end',
                'sleep(2)'],
    // Blocks in 3D: opens the tab, picks a sphere and ticks the 3D box.
    calc3d: ['local r = mosaic.require("apps.registry") r.open(r.byId("calc"))', 'sleep(1.5)',
                'for _, p in ipairs(mosaic.list()) do if p.title == "Calculator" then',
                '  os.queueEvent("mouse_click", 1, p.x + 10, p.y + p.h)',
                '  sleep(1)',
                // opens the shape list and picks Sphere (6th row), which looks better in 3D
                '  os.queueEvent("mouse_click", 1, p.x + 10, p.y + 1)',
                '  sleep(1)',
                '  os.queueEvent("mouse_click", 1, p.x + 10, p.y + 7)',
                '  sleep(1)',
                '  os.queueEvent("mouse_click", 1, p.x + 43, p.y + 1) end end',
                'sleep(3)'],
    // The window menu with fake monitors. Real monitors do not exist in headless CraftOS-PC and do
    // not show in the graphics-mode screenshot, but the MENU appears on the computer screen, and
    // that is what we want to show.
    monitor: ['local fp = dofile("/test/fake-periph.lua")',
                'fp.monitor("monitor_0", 30, 10)',
                'fp.monitor("monitor_1", 60, 20)',
                'fp.install()',
                'mosaic.launchWith({ title = "Clock", w = 24, h = 8 }, "/os/apps/clock.lua")',
                'sleep(2)',
                // Right-click on the taskbar button, found by title: the button shrinks as windows
                // open.
                'local _, H = mosaic.screenSize()',
                'for _, s in ipairs(mosaic.wm.slots) do',
                '  if s.p.title == "Clock" then os.queueEvent("mouse_click", 2, s.x1 + 1, H) end end',
                'sleep(2)'],
    // The cluster panel with a fake fleet: starting five real computers for one screenshot is not
    // worth it, and the fake already covers what the screen must draw (more than one group, turtles
    // with and without fuel, a node offline).
    cluster: ['dofile("/test/fake-cluster.lua").install(mosaic)',
                'local r = mosaic.require("apps.registry") r.open(r.byId("cluster"))',
                'sleep(2.5)'],
    // The player with a fake queue. Without this the shot would be an empty window: the real relay
    // would take 30 s and depend on the internet.
    music: ['local fp = dofile("/test/fake-periph.lua")',
                'fp.speaker("speaker_0")',
                'local h = fp.http()',
                'local n = 0',
                'h.respond("/api/music", function()',
                '  n = n + 1',
                '  local names = { "C418 - Sweden", "C418 - Wet Hands", "Lena Raine - Pigstep" }',
                '  local durs = { 216, 90, 148 }',
                '  return string.format(',
                '    [[{"id":"abc000000000000%d","title":"%s","author":"C418","duration":%d,"chunks":%d}]],',
                '    n, names[n] or "Track", durs[n] or 100, math.ceil((durs[n] or 100) / 2.73))',
                'end)',
                'h.respond("/api/audio/", string.rep("\\170", 16 * 1024))',
                'fp.install()',
                'settings.set("mosaic.relay.url", "ws://127.0.0.1:8765/ws/computer")',
                'settings.set("mosaic.relay.token", "x")',
                'local r = mosaic.require("apps.registry") r.open(r.byId("music"))',
                'sleep(1)',
                'for _ = 1, 3 do os.queueEvent("mosaic:music_cmd", "add", "track") sleep(1.2) end',
                'sleep(1.5)'],
    startctx: ['local _, H = mosaic.screenSize()',
               'os.queueEvent("mouse_click", 1, 3, H)', 'sleep(1)',
               'os.queueEvent("mouse_click", 2, 5, 5)', 'sleep(1.5)'],
  };
  // Opens through the registry when the app has an entry there: that is how the user opens it, with
  // the right title and window size.
  const actions = special[arg] || (arg ? [
    'local r = mosaic.require("apps.registry")',
    `local a = r.byId("${arg}")`,
    `if a then r.open(a) else mosaic.launch("/os/apps/${arg}.lua") end`,
    'sleep(2)',
  ] : []);
  if (arg && !special[arg] && !fs.existsSync(path.join(ROOT, 'os', 'apps', `${arg}.lua`))) {
    console.error(`no such app: os/apps/${arg}.lua`);
    process.exit(2);
  }
  const file = bootAndShoot(actions, arg ? 2 : 3, positional[1]);
  if (!file) {
    console.error('CraftOS-PC wrote no screenshot. It needs graphics mode (it does not work headless).');
    process.exit(1);
  }
  console.log(file);
  process.exit(0);
}

// Boots the real OS, runs `actions` (Lua) and returns the composed screen. It cannot come from the
// headless dump: the clock redraws every second and the end of the output becomes just the taskbar.
// So the OS takes the picture itself, through an autostart app.
function bootAndSnap(actions, secs) {
  resetComputer();
  fs.copyFileSync(path.join(ROOT, 'startup.lua'), path.join(COMPUTER, 'startup.lua'));
  const OUT = path.join(DATA, 'out');
  fs.rmSync(OUT, { recursive: true, force: true });
  fs.mkdirSync(OUT, { recursive: true });
  fs.writeFileSync(path.join(OUT, 'snap.lua'), [
    'mosaic.minimize()',
    `sleep(${secs})`,
    ...actions,
    'local h = fs.open("/out/screen.txt", "w")',
    'h.write(mosaic.screenshotText())',
    'h.close()',
    'os.shutdown()',
  ].join('\n'));
  fs.writeFileSync(path.join(COMPUTER, '.settings'),
    '{\n  ["mosaic.autostart"] = {\n    "/out/snap.lua",\n  },\n}\n');
  run([...mounts(true), '--mount-rw', `/out=${OUT}`], (secs + 25) * 1000);
  const shot = path.join(OUT, 'screen.txt');
  if (!fs.existsSync(shot)) {
    console.error('The OS did not get to take the screenshot. Run "node tools/craftos.js test".');
    process.exit(1);
  }
  return fs.readFileSync(shot, 'utf8').replace(/[ \t]+$/gm, '');
}

if (cmd === 'boot') {
  console.log(bootAndSnap([], parseInt(arg || '3', 10)));
  process.exit(0);
}

if (cmd === 'app') {
  if (!arg) {
    console.error('usage: node tools/craftos.js app <name>   (file name in os/apps, without .lua)');
    console.error('apps: ' + fs.readdirSync(path.join(ROOT, 'os', 'apps')).map((f) => f.replace('.lua', '')).join(' '));
    process.exit(2);
  }
  const app = `/os/apps/${arg}.lua`;
  if (!fs.existsSync(path.join(ROOT, 'os', 'apps', `${arg}.lua`))) {
    console.error(`does not exist: ${app}`);
    process.exit(2);
  }
  console.log(bootAndSnap([`mosaic.launch("${app}")`, 'sleep(2)'], 2));
  process.exit(0);
}

if (cmd === 'exec') {
  if (!arg) { console.error('usage: node tools/craftos.js exec "<lua code>"'); process.exit(2); }
  resetComputer();
  const { out, status } = run([...mounts(true), '--exec', arg]);
  console.log(lastScreen(out));
  process.exit(status || 0);
}

if (cmd === 'run') {
  if (!arg) { console.error('usage: node tools/craftos.js run <file.lua>'); process.exit(2); }
  resetComputer();
  const { out, status } = run([...mounts(true), '--script', path.resolve(arg)]);
  console.log(lastScreen(out));
  process.exit(status || 0);
}

console.error(`unknown command: ${cmd}\nuse: test | boot [seconds] | exec "<lua>" | run <file.lua>`);
process.exit(2);
