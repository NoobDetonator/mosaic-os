# Mosaic OS

A windowed operating system for [CC:Tweaked](https://tweaked.cc), written in plain Lua 5.1 — no
Basalt, no Pine3D, no external dependencies at all. Target: **Minecraft 1.16.5 / All The Mods 6**
(CC:Tweaked ~1.95–1.101, Advanced Peripherals 0.7.x).

![version](https://img.shields.io/badge/version-0.2.0%20"Tessera"-blue)
![lua](https://img.shields.io/badge/Lua-5.1-000080)
![tests](https://img.shields.io/badge/self--check-564%20checks-008080)

![Desktop](docs/img/desktop.png)

## Project status

**Everything here was built and tested in [CraftOS-PC](https://www.craftos-pc.cc/), not inside
Minecraft.** CraftOS-PC is a real CC:Tweaked implementation outside the game — real ROM, shell,
`edit`, `paint` and the real `window` API — so it catches integration bugs a homemade emulator
would miss. But it is not the game.

What that means in practice:

- **There may be problems inside Minecraft that never show up here.** The in-game computer is
  slower, runs Cobalt instead of CraftOS-PC's Lua, and shares time with the server. Measured: the
  3D engine runs **40× slower in-game** than in the benchmark.
- **CraftOS-PC 2.8+ ships a newer ROM than 1.16.5 does** (Lua 5.2, CC:T 1.109+). It will not flag
  the use of too-new APIs — that job belongs to `tools/lint.js`, which is the authority on target
  compatibility.
- **Peripherals cannot be tested here.** Disk drives, chat boxes, player detectors and ME
  bridges only prove themselves in-game. Their code exists and guards against absence,
  but "doesn't break without the peripheral" is not the same as "works with it".

None of that is a reason not to use it — it's a reason to report. A problem found in-game becomes a
fix in the next update, which is exactly what the **Update OS** app is for.

## Install

On the in-game computer (it must be an **advanced computer** for mouse and colour, and the `http`
API must be enabled on the server):

```
wget run https://raw.githubusercontent.com/NoobDetonator/mosaic-os/master/install.lua
reboot
```

The installer saves any pre-existing `/startup.lua` as `/startup.old.lua` before overwriting it.

The system is 93 files and takes 560 KB of the computer's 977 KB.

### Updating

Through the **Update OS** app inside the system, or from the command line again:

```
wget run https://raw.githubusercontent.com/NoobDetonator/mosaic-os/master/install.lua
```

Both compare file by file and download only what changed. Updates are **transactional**: if a write
fails halfway through, the original file comes back. They only touch `/os` — programs you installed
(`/apps`) and your files (`/home`) stay as they are.

### Always on

CC turns a running computer back on when the server restarts or its chunk loads again. On top of that:

- **Settings → Startup** picks the programs that open with the computer. If one crashes it opens again,
  waiting 5 s, then 10, up to a minute. Closing it is final until the next start.
- The background services and the desktop come back the same way.
- If Mosaic itself crashes, the computer restarts after 15 s (any key stays in the shell).
- An update cut in half by a restart is undone on the next start.

Nothing runs in an unloaded chunk, so a computer that must never stop needs its chunk force-loaded.

### If something breaks

Create the file `/os/safemode` (`edit /os/safemode`, save it empty) to make `startup.lua` skip the
boot and drop you in the ROM shell. Delete the file to go back to normal.

## Installing and making programs

![Install](docs/img/install.png)

The **Install** app takes a link (or the whole `wget run …` command the author published), a file
dragged from your PC onto the window (CC:T 1.101+), or whatever is already lying around on the
computer. In the Terminal, `wget` and `pastebin` ask whether what they downloaded should become a
program, so installs from the command line end up in the same place.

A program is one `.lua` file with a header:

```lua
-- @name    To-do
-- @version 1.0
-- @about   A list of what still needs doing
-- @window  40x14
-- @icon    todo.nfp
-- @files   todo.nfp
-- @link    https://raw.githubusercontent.com/…/todo.lua
```

A program that should always run adds `-- @startup yes`, and Install offers to open it with the computer.

That is the whole packaging format. The header gives it a name, an icon, a window size and a place
to update from; there is no installer to write.

![Example program](docs/img/todo.png)

- [Writing programs](os/docs/04-your-programs.md) — from "New program" on the desktop to publishing
- [The interface of a program](os/docs/04b-interface.md) — every widget, anchors, tabs, colours and
  the layout standard the built-in apps follow
- [`examples/todo`](examples/todo) — a complete program to copy, installable by its link

Both guides ship with the system, in the **Help** app. Every code block in them is compiled by the
test suite, and the complete ones are opened.

## What's inside

### Desktop and files

The desktop **is a folder** (`/home/desktop`): what lives there is what shows on screen. A shortcut
is an ordinary `.lnk` file, so creating, renaming and deleting an icon is just touching files.
Programs live in the Programs folder, which opens as an icon window.

![Programs folder](docs/img/programs.png)

The file manager has a sidebar of Places and Disks, with floppies appearing on their own when
inserted. Cut, copy and paste are shared across windows.

![Files](docs/img/files.png)

### Calculator

Four modes. The arithmetic mode has its own parser — real precedence, implicit multiplication
(`2pi radius`), factorial, degrees or radians, and variables — with history you can walk with the
up arrow, and a button keypad on F2.

![Calculator](docs/img/calc.png)

Function plotting with axes, ticks, automatic scaling, panning and zooming:

![Plot](docs/img/calcgraph.png)

Block shapes with the count and the drawing of what you're about to build — circle, sphere, dome,
cone, diamond and more, solid or hollow — plus a 3D preview:

![Blocks in 3D](docs/img/calc3d.png)

### Kernel

A process scheduler built on cooperative coroutines, a window manager with z-order,
drag/resize and a taskbar, and a widget toolkit of its own (`form`, `button`, `textbox`, `list`,
`iconview`, `status`, `checkbox`, `dropdown`, `group`, `progress`, modals) with anchored layout and full
keyboard navigation.

See [docs/architecture.md](docs/architecture.md) for how the pieces fit together.

### Libraries

| | |
|---|---|
| `expr` | expression parser (tokeniser + recursive descent) |
| `plot` | function plotting with axes and scaling |
| `mcmath` | block shapes, stacks and containers |
| `mesh` / `three` | 3D meshes, camera and a scanline rasteriser with z-buffer |
| `pixel` | sub-pixel canvas (2×3 per cell) |
| `vector` | 2D vector rasteriser |
| `icons` | 12×12 `.nfp` icons |
| `hal` | peripherals, using Advanced Peripherals 0.7 names |
| `netx` / `cluster` | rednet request/reply, roles, groups and the node table |
| `update` | SHA-1, transactional install and rollback |
| `programs` | your programs: header, install by link or drag, update, remove |
| `audio` | speakers, system sounds and DFPWM streaming |
| `fsx`, `strutil`, `httpx`, `log` | files, text, HTTP and logging |
| `shortcut`, `clip`, `props`, `fileops` | shortcuts, clipboard and file operations |
| `migrate` | moves files and settings from older versions to today's names |

### 3D

An engine of its own: meshes with chainable transforms, generators (cube, plane, grid,
voxels), orbit and free-flight cameras, near-plane clipping, and a scanline rasteriser with a
z-buffer drawing into sub-pixels. Written by studying [Pine3D](https://github.com/Xella37/Pine3D)'s
architecture without depending on it.

**~877k triangles/second in CraftOS-PC — but only ~21k/s in the actual game.** That 40× gap is the
single most important number in this repository: the benchmark runs as a native process on a PC,
not as Cobalt inside a Minecraft server. Every optimisation has a prediction, a measurement and a
verdict in [docs/3d-performance.md](docs/3d-performance.md) — including the predictions of mine
that the measurement refuted.

It is what draws the 3D view of the calculator, and any program can use it.

### Sound and music

System sounds (open, close, error, boot) and a music player with a queue that accepts a YouTube
link **or just the song's name**. The queue lives in a service, not in the window: closing the
player does not stop the music.

Needs a speaker next to the computer, and the relay running on your PC with `yt-dlp` and `ffmpeg` —
the in-game computer does not download video, it receives already-converted audio chunks.

![Music](docs/img/music.png)

### Wall screens

Any app can move to a monitor and take the whole wall: right-click its button in the taskbar. One
computer serves several walls, instead of one computer per wall.

The app re-lays itself out for the new size, a touch on the monitor becomes a click, and if someone
breaks the block the app returns to the desktop instead of hanging.

![Send to monitor](docs/img/monitor.png)

### Cluster: several computers as one system

A CC computer is small — 1 MB of disk and a time budget the game cuts off at seven seconds.
Changing language does not lift that: the limit belongs to the mod. The way to grow without
depending on anything outside the game is **more computers**.

One of them is the master; the rest are nodes, organised into **groups** (`north-mine`, `farm`) so
one fleet's orders don't land on another. The panel shows type, version, how long ago each one
spoke, and turtle fuel — and **Update** makes a node (or a whole group) match the master, which is
the only one that needs internet.

![Cluster panel](docs/img/cluster.png)

**Nodes speak first; the master never polls.** That isn't style: when nobody is nearby the chunk
unloads and the computer **does not pause** — it loses everything and returns to an empty shell. A
node that comes back simply resumes its heartbeat. For the same reason the master's table goes to
disk.

A turtle is a computer that walks: install Mosaic on it, equip a modem, and it joins the fleet.

Protocol details are in [docs/cluster.md](docs/cluster.md).

### Networking

`netd` talks to other Mosaic computers over rednet; `relay` connects by websocket to a Node server
outside the game.

**Relay (`relay/`)** — an optional Node server running on your PC: a web dashboard to watch and
control the in-game computers, an HTTP API, the music converter, and an MCP server (`mcp.js`) that lets Claude Code drive the in-game computer directly. See
[relay/README.md](relay/README.md).

![About](docs/img/about.png)

## Development

```bash
cd tools && npm install     # luaparse + fengari
node tools/lint.js          # Lua 5.1 syntax + APIs too new for 1.16.5
node tools/test.js          # kernel self-check in the built-in CC emulator
node tools/layout.js        # opens every app at three screen sizes, reports what doesn't fit
node tools/icons.js         # regenerate the icons (text art lives inside the script)
node tools/manifest.js      # regenerate the manifest.json the installer uses

cd relay && npm install && node relay.js   # http://localhost:8765
node tools/test-relay.js                   # relay integration test
node tools/test-music.js                   # song search, title cleaning, audio chunking
```

With [CraftOS-PC](https://www.craftos-pc.cc/) installed you can run against the real CC
implementation without opening a window:

```bash
node tools/craftos.js test          # both suites, on the real ROM
node tools/craftos.js boot          # boot the OS and print the composed screen
node tools/craftos.js shot calc     # open an app through the registry and photograph it
node tools/craftos.js bench         # measure compositor, icons, vectors and a 3D frame
node tools/craftos.js live          # a Mosaic you can actually use: sound, relay, monitors
```

Every screenshot in this README came from `shot`. It has ready-made scenarios that click and type
before taking the picture — a photo of an empty screen proves nothing.

[docs/testing.md](docs/testing.md) explains what each harness catches and, more importantly, what
each one *cannot* catch.

The coding rules (what's forbidden because of Lua 5.1 and old CC:T) and the traps already
discovered live in [CLAUDE.md](CLAUDE.md) — worth reading before opening a PR.

## Layout

```
startup.lua          entry point, lives at the computer's root
install.lua          installer / updater
manifest.json        file list + hashes (generated)
os/boot.lua          brings up settings, wm, kernel and daemons
os/kernel/           proc (scheduler), wm (windows), ui (widgets), draw, theme, palette
os/lib/              libraries (see the table above)
os/net/              relay (websocket), netd (rednet), musicd (music queue)
os/apps/             applications
os/docs/             the manual the Help app reads
os/share/            .nfp icons and vector drawings
examples/            a complete program to copy
relay/               Node server + dashboard + MCP
tools/               lint, emulator, tests, bench, manifest generator
docs/                developer documentation
docs/img/            screenshots used in this README
```

## Documentation

For developers:

- [Architecture](docs/architecture.md) — kernel, compositor, processes, widgets, libraries
- [Testing](docs/testing.md) — the harnesses and the blind spots of each
- [Cluster](docs/cluster.md) — the rednet protocol, roles, groups and software distribution
- [3D performance](docs/3d-performance.md) — every optimisation with prediction, measurement, verdict
- [Relay](relay/README.md) — the Node server, its HTTP API and the music pipeline

For users, read inside the system by the **Help** app — [`os/docs/`](os/docs):

- [Getting started](os/docs/01-getting-started.md)
- [The apps](os/docs/02-apps.md)
- [Network and relay](os/docs/03-network-and-relay.md)
- [Writing programs](os/docs/04-your-programs.md) and [The interface of a program](os/docs/04b-interface.md)
- [Files and shortcuts](os/docs/05-files-and-shortcuts.md)
- [Calculator](os/docs/06-calculator.md)
- [Status and limits](os/docs/07-status-and-limits.md)
- [Sound and music](os/docs/10-sound-and-music.md)
- [Screens and monitors](os/docs/11-screens-and-monitors.md)
- [Cluster](os/docs/13-cluster.md)

## Licence

[MIT](LICENSE).
