# Mosaic OS — rules for AIs and developers

A windowed operating system for **CC:Tweaked** on **Minecraft 1.16.5 (All The Mods 6)**.
That means CC:Tweaked ~1.95–1.101 and **Lua 5.1 (Cobalt)**. Advanced Peripherals 0.7.x (camelCase names).

## Code rules (mandatory)

- **Everything in the repository is in English**: identifiers, comments, UI text, the in-game manual, docs
  and commit messages. The only Portuguese allowed is the list of old names in `os/lib/migrate.lua` and its test.
- **No accents or symbols outside ASCII in UI text and in `os/docs`**: the CC terminal draws byte by byte.
- **Strict Lua 5.1.** Forbidden: `goto`, `//`, `& | ~ << >>`, `_ENV`, `utf8.*`, `string.pack/unpack`, `table.move`,
  `coroutine.isyieldable`, `\u{}` escapes, `%g` in format, `math.tointeger/type/ult`. Bitwise: use `bit32`.
- `load(code, "=name", "t", env)` **always with an explicit env** (before 1.109 `load` uses the caller's env).
- **Forbidden CC:T APIs** (newer than 1.101):
  - The `timeout` field in `http.get/post/request{...}` (1.105) and the **table form of `http.websocket`/
    `websocketAsync`** (1.105) → use positional arguments everywhere. (The table form of `get`/`post`/`request`
    is from 1.80pr1.6 and would be allowed; positional everywhere is easier to check.)
  - `textutils.serialiseJSON(t, {opts})` (1.106+) → use `serialiseJSON(t)`; `textutils.serialise(t, {compact=})` (1.97).
  - `fs.open(p, "r+")`/`"w+"` (1.109); `fs.find` with `?` (1.106); `fs.combine` with more than 2 args; `fs.attributes().isReadOnly`.
  - `colors.fromBlit` (1.106) → `2 ^ tonumber(c, 16)`. `cc.expect.range` (1.96). `parallel.*` with a `spawn` arg (1.120).
  - Hashbang in programs (1.103). The `file_transfer` event (1.101) only as an extra.
  - `Websocket.getResponseHeaders` (1.117); second return of `Websocket.receive` (1.117). `turtle.getEquippedLeft/Right` (1.116).
- Advanced Peripherals 0.7 (1.16.5): `peripheral.find("chatBox")`, `"playerDetector"`, `"environmentDetector"`,
  `"energyDetector"`, `"meBridge"`, `"rsBridge"`, `"inventoryManager"`, `"redstoneIntegrator"`, `"blockReader"`,
  `"geoScanner"`, `"NBTStorage"`, `"colonyIntegrator"`, `"arController"`. **Never** snake_case (`chat_box`).
- No external dependencies (Basalt, Pine3D). `ui.lua` is the house toolkit.
- **Write Lua files with the Write tool, never with `cat <<EOF`.** The bash heredoc eats backslashes: it has
  happened three times. And **`tools/lint.js` does not catch an invalid string escape**: `luaparse` accepts it and
  the error only shows up in CraftOS-PC.
- Every module can be `require`d (`return M`). Apps in `os/apps/*.lua` export `main(...)` **or** are plain scripts.
- Processes are cooperative coroutines: **every loop must yield** (`os.pullEvent`, `sleep`) or the computer
  freezes (CC aborts in ~7 s).

## Architecture (summary)

```
startup.lua        -> undoes an interrupted update, runs /os/boot.lua; on an error restarts in 15 s (a key stays in the shell)
os/boot.lua        -> settings, migrate, package.path, wm.init(term.current()), proc.init, desktop + daemons, proc.run()
os/kernel/proc.lua -> scheduler: spawn/launch/resume/kill/terminate/setFocus/raise/list/step/run; multishell-compatible
os/kernel/wm.lua   -> offscreen canvas (window.create(root,1,1,W,H,false)), z-order, hitTest, drag/resize, taskbar, screenshot
os/kernel/ui.lua   -> widgets (form/label/button/textbox/list/checkbox/dropdown/progress) + msgbox/confirm/prompt modals
os/kernel/theme.lua-> named colours; a single theme, on purpose
os/kernel/get.lua  -> behind the wget/pastebin/install aliases in the Terminal: offers to add to Programs
os/lib/*           -> audio (speaker, sounds, DFPWM), clip, cluster (role/group/node table), expr, fileops, fsx,
                      hal (peripherals), httpx, icons (.nfp 12x12), log, mcmath, mesh + three (3D), migrate (old names),
                      netx (rednet + signature), pixel (teletext 2x3), plot, props, shortcut (.lnk), strutil,
                      programs (user programs in /apps: header, link, drag, update),
                      update (sha1 + transactional install), vector
os/net/*           -> relay.lua (websocket to the Node relay), netd.lua (rednet + cluster), musicd.lua (music queue)
os/docs/*          -> the manual the Help app reads (goes in the manifest)
os/apps/*          -> calc, clock, cluster, desktop, editor, files, folder, help, install, launcher, mirror, music,
                      netcenter, notes, periph, pkg, registry, remote, settings, taskman
examples/          -> a complete program to copy, cited by guides 04 and 04b
relay/             -> relay.js (WS + HTTP API + dashboard), music.js (yt-dlp + ffmpeg), mcp.js (tools for Claude Code)
docs/              -> developer documentation (architecture, testing, cluster, 3d-performance)
```

Kernel facts that are not obvious:
- `Window.redraw()`/`restoreCursor()` do nothing on an invisible window → app windows are copied to the canvas
  with `setVisible(true); setVisible(false)`.
- **The canvas does NOT reach the screen through `setVisible`.** The `window` API snapshots its parent's palette
  when created and re-pushes it on every `redraw()`; on the canvas that would be 16 `setPaletteColour` per frame,
  undoing the Win95 palette. `wm.render` compares each line with `wm.last` and only `root.blit`s what changed.
  Whoever touches `wm.resize` must clear `wm.last`, or stale lines stay on screen.
- The palette (`kernel/palette.lua`) is applied to `root` **before** `wm.init`, for the same reason.
  **The JS emulator reproduces none of this** — check with `node tools/craftos.js`.
- The WM root is `term.current()` captured at boot (not `term.native()`, because startup runs inside the ROM multishell).
- `term.redirect` is global: `proc.resume` does `prev = term.redirect(p.term) ... p.term = term.redirect(prev)`.
- **The X closes at once** (`proc.terminate`): it sends `terminate`, gives the program that single resume to
  clean up, and kills it. Without the `kill`, the ROM shell swallowed the event, wrote "Terminated" and the
  window stayed. "Terminated" on a requested close is not a crash and opens no error window.
- **`spec.keep` = comes back after an ERROR** (`comeBack`/`reopen` in `proc.lua`): desktop, services and whoever is in
  `mosaic.autostart` (app ids; a path also works). Closed by the person or ended on its own = final. It may be a function,
  asked at the moment of the crash. A kept program never holds the window with the error: nobody may be there to press a key.
- **`shell.run` does not raise**: it prints and returns `false`. `startup.lua` restarts the computer on that; the
  `pcall` that used to be there never caught anything. For the same reason the crash message comes from `_G.printError`.
- **CC only turns back on a computer that was on** (`TileComputerBase`: `fresh && on`), and only when the chunk loads.
- **A new frame only when a program wrote to its window** (`watchDraws` in `proc.lua`). Whoever changes the screen
  another way (title, focus, notice, `p.minimized`) must set `dirty`. Idle for 120 s: it was 264 frames, now zero.
- **New window: 70% of the screen, at least 46x14**, on the first cascade step no open window is using. A taskbar
  button keeps the opening order and never moves; what does not fit becomes `+N`, which opens Tasks.
- `terminate` ignores event filters and goes only to the focused process. `os.queueEvent` drops functions → ids only.
- External programs run through `os.run(env, "/rom/programs/shell.lua", cmd, ...)`; the env gets a compatible
  `multishell` so `shell.openTab`/`fg`/`bg` open windows.
- The "Terminal" app is not a file: it is the `action = "shell"` entry in `apps/registry.lua`.
- `ui.form` scrolls by itself: `Form:draw` shifts `w.y` while drawing and puts it back, and `Form:handle` adds
  `self.scroll` to the mouse y. No widget knows about scrolling. Only `list` and `text` (with `scrollable = true`)
  consume `mouse_scroll`.
- **Every screen has the same shape**: a button row on the last line (`ui.row`), a footer `ui.status { above = bar }`,
  content in the rest, and `empty = "..."` on the list. The title is already on the window bar: do not repeat it.
  Whoever changes the pattern changes `os/docs/04b-interface.md` too.
- **A dialog runs its own loop inside the app's coroutine**, so `ui.dialog` keeps the `timer`s that arrive and
  gives them back on close. Before that, Clock and Tasks froze after any question.
- **Initial focus goes to the content**, not to the first button, even though the row enters the form first.
- **User programs live in `/apps`, never in `/os`**: that is why an update loses nothing. Only `lib/programs` reads,
  installs and removes them; the origin is kept in `/apps/links.json`. The header (`-- @name` etc.) is the whole
  package format — do not create another manifest file.
- **`lib/migrate` runs at boot**, before the folders are created. It moves what old versions left with Portuguese
  names (folders in `/home`, shortcuts, `mosaic.som.*`, the `mestre` role) and deletes the old manual. A folder,
  setting or default shortcut that gets renamed again goes in there, with a test.
- **The ```lua blocks in guides 04 and 04b are tested**: they compile, fit in 48 columns (the Help width) and, if they
  have `f:run()`, are really opened. A new example needs no change to the test.
- A widget with `pinned = true` does not scroll nor count in the scrollable height: that is how fixed bars are made.
- **The desktop is the folder `/home/desktop`**, not a grid from the registry. The `ui.iconview` widget draws it,
  the same one as folder windows (`apps/folder.lua`). The actions and both context menus live in `lib/fileops`:
  no app should have its own copy.
- **Windows have no shadow.** `draw.edge` puts a single line only where the window touches another of the **same
  colour**, and only on an empty cell: the first version erased the "x" of the window behind.
- **A widget's `y` belongs to the form content, not to the screen.** Whoever opens a menu or dialog from a widget
  subtracts `form.scroll` (unless it is `pinned`), like `Dropdown:open`.
- **Notices and errors are a coloured background (`toastBg`, `errorBg`), never coloured letters**: orange, lime or red
  on the gray face cannot be read.
- **Tabs switch with `Form:showTab(name)`** and `tab = "name"` on the widget. `tools/layout.js` visits every tab.
- **An icon opens on DOUBLE click**, a single one only selects.
- **A shortcut is a `.lnk`**: a serialised Lua table (`fsx.readTable`/`writeTable`) with `app` (registry id) or `path`
  (+ optional `args`), plus `name` and `icon`. `lib/shortcut` resolves it; `registry.assoc` + `registry.openFile`
  decide what opens what — never an `if/elseif` inside an app.
- **`registry.seed()` has memory** (`/os/var/seeded.json`): a shortcut the user deleted does not return on the next
  update. `registry.reseed()` forgets it and is only called when the whole folder is gone.
- **`fs.isReadOnly` is no guard.** Measured on CraftOS-PC 2.8.3: `true` for **any subfolder**, even where `fs.move`
  works. Check `/rom` and let the rest fail inside `pcall`.
- **The JS emulator's clock only advances when a timer fires.** Two clicks separated by `proc.step()` never count as
  a double click — use `40,4d` in `tools/debug.js`, which queues them together.
- **Screen: 51x19 is the default, 80x30 is the target.** The size comes from the server's `computercraft-server.toml`.
  Nothing may assume 51x19: everything reads `term.getSize()` and handles `term_resize`. `--size` in craftos.js only
  works in graphics mode (`shot`); headless always runs 51x19.
- **`w = "fill"` and `w = -3` only become numbers when `Form:layout` runs.** Before that, use `tonumber(w.w) or default`.
- **`x` is not an anchor key.** Only `w`, `h`, `right`, `bottom`, `above` and `fillTo` are. `x = -20` draws off screen.
- **A hidden widget is `visible = false`, not `hidden`.** `ui.lua` already respects it everywhere.
- **Before shortening names in a button row, remove the space BETWEEN them**: each button already has padding.
- **Overwriting `onKey` on a widget instance kills navigation.** It comes from the class (arrows, Enter, PageUp);
  keep the original and call it at the end.
- `mosaic.lib` caches the module: overwriting a `.lua` is not enough, restart the computer.

## Disk and install

- **The computer's disk is 1,000,000 bytes, and CC charges at least 500 per file AND per folder.** `/rom` does not
  count. The system is 93 files and 560 KB in CC's own accounting (`node tools/manifest.js` prints it).
- **The installer checks the space before writing the first byte**: it adds `max(500, size)` from the manifest and
  subtracts what is already on disk. Before that, "Out of space" at file 56 of 95 left the computer half installed.
- **CraftOS-PC's `computerSpaceLimit` does not work** (2.8.3). To test low disk, replace `fs.getFreeSpace`.
- **raw.githubusercontent caches for a few minutes.** An installer test right after a push downloads the previous
  manifest. Check what raw is serving before concluding the change did not work.
- **The relay serves `/dev/<token>/<path>` from the repository's `os/`**, so the in-game computer can pull a changed
  file without GitHub. Use the **public IP** (Radmin/Hamachi): CC:T refuses private ranges with "Domain not permitted".

## Drawing and 3D

- Sub-pixel (`lib/pixel`) is 2x3 per cell, and such a cell takes only 2 colours and no text: for images, not for UI.
  `pixel.cell6` takes the six sub-pixels as loose arguments: the array version cost twelve table operations per cell.
- A small icon is `.nfp` (`lib/icons`, 12x12 = 6x4 cells), **not** a vector. `lib/vector` is for what changes size.
  An icon does not fit on the taskbar nor the title bar: it takes 4 rows and those bars have 1.
- **The calculator does not use `load`.** `lib/expr` is a recursive descent parser. `expr.compile` prepares once and
  returns only the evaluator — the graph uses that.
- **`expr.format` does not use `%g`**: three Lua implementations run this code and they disagree. For the same reason,
  do not group floats by `string.format("%.0f")`: negative zero prints differently.
- **The 3D is ours (`lib/mesh` + `lib/three`)**. The architecture came from Pine3D, the code did not. `mesh.voxels`
  emits only the faces that show: a sphere of 15 has 1,791 blocks and 2,124 triangles instead of 10,746.
- **Before touching the 3D, run `node tools/craftos.js bench`** and read [docs/3d-performance.md](docs/3d-performance.md).
  The common path of the scanline rasteriser touches no table: passing vertices through an array **doubled** the time.
- **In-game 3D is ~40x slower than the bench.** Measured on the server (CC:T 1.101.3): ~21 thousand triangles/s against
  ~877 thousand. About 800 voxel blocks (~5 thousand triangles, 247 ms per frame) is the ceiling of what still moves.
  Auto-rotation must pace itself by the cost of the last frame, not by a fixed interval.
- **Backface culling is a property of the mesh** (`m.closed`): `mesh.voxels` and `mesh.cube` declare themselves closed;
  `plane` and `grid` do not, and would vanish seen from below.
- **Colour by face orientation (top/side/base), never Lambert, on axis-aligned boxes**, and the darkest step must not be
  the background colour, or the face disappears.
- **`Canvas:line` clips to the rectangle BEFORE Bresenham** (Liang-Barsky). Without it an edge just behind the camera
  projects to millions of points and freezes the computer. Wireframe (`draw(objs, { wire = true })`) uses no z-buffer.
- **`normalizeScale` is not framing.** Frame by the sphere around the model (`radius * begin().scale / (min(w,h)/2)`).
- **Gray cannot be a series colour in a graph or bar**: gray is the empty part.
- **CraftOS-PC's graphics mode does NOT exist in the game.** `term.setGraphicsMode`, `setPixel`, `drawPixels`,
  `getPixels`, `setFrozen`, `screenshot`, `showMouse`, `relativeMouse`, `periphemu` and `mounter` are emulator
  extensions. `tools/lint.js` blocks them all. The legitimate way to more area in the game is a **monitor**.

## Sound (`os/lib/audio.lua`, CC:T 1.100+)

- **48 kHz, signed 8-bit samples, at most 128×1024 samples per `playAudio`** (~2.7 s). DFPWM uses 1 bit per sample,
  so a 16×1024-byte block is exactly that maximum. If one of the three constants changes, all change.
- **Decoding a block takes 38 ms and yields 2.7 s of sound** (CraftOS-PC): ~1.4% of CPU.
- **`speaker_audio_empty` says WHICH speaker emptied.** The loop in the documentation ignores the name and hangs with
  more than one speaker. That is why `audio.speakers()` returns the name, and `hal.findAll` does not work here.
- **One decoder per stream.** It keeps state.
- **`playNote` takes 8 notes per tick and `playSound` one sound at a time.** `false` is a full queue, not an error.
  An instrument that does not exist **raises an error** — `audio.instruments` checks first.
- **A system sound can never crash the compositor**: `pcall`, module loaded late, no speaker = silence.
- **One event, one sound.** `spec.silent` in `proc.spawn` and `p.silent` exist for that, and the test counts the sounds.

## Wall screens (`proc.toMonitor` / `proc.toScreen`)

- **An app on the wall does not go through the compositor.** Its terminal (`p.term`) *becomes* the monitor, and
  `Form:draw` redoes the layout when the terminal size changes.
- **`wm.render` skips whoever has `p.monitor`**, but the app stays on the taskbar with the monitor number in its name.
- **`monitor_touch` is only a right click.** No drag, no release, no keys: hence "one app per monitor".
- **Touching the wall does NOT steal the keyboard focus.**
- **A monitor has its own palette.** `palette.apply(mon)` on the way in and `restore` on the way back.
- **`setTextScale` changes the size in characters**: read `getSize()` again. The scale policy lives in
  `hal.fitMonitor`: 0.5 if that gives ≥56 columns, otherwise the **largest** that still fits.
- **`peripheral_detach` brings the app back.** Everything in `pcall`.
- **A popup is drawn AFTER the toast**, or a passing notice covers the menu.
- **The window menu is the right button on the taskbar**; on the title bar the right button already resizes.
- **The menu does not call the scheduler directly.** It is modal, so it fires `mosaic:window_menu` and the main loop
  handles it. Calling `proc.toMonitor` from inside a coroutine the scheduler is running is reentrancy.
- **Headless CraftOS-PC creates no monitor.** Use `tools/test/fake-periph.lua`, whose `find` returns **varargs**, like CC.

## Music (`os/net/musicd.lua`, `os/apps/music.lua`, `relay/music.js`)

- **The queue lives in the service, not in the app.** Closing the window does not stop the music.
- **The relay does not wait for the conversion.** 31 s from search to DFPWM, and a CC:T HTTP request dies at 30 s: so
  `/api/music` starts the job, answers `{state, wait=true}` at once, and the service asks again.
- **One YouTube client per attempt, not a comma-separated list.** Measured on 2026-09-04: the default, `tv` and `ios`
  gave HTTP 403; `web_safari` and `mweb` downloaded. If it stops again, the fix is the `MOSAIC_YT_CLIENTS` variable.
- **"Sign in to confirm you're not a bot" refuses almost every video.** Measured on 2026-12-24: 4 of 5. The search
  goes on at SoundCloud (`pickTrack`), by the typed name or the link's title (oEmbed, a public API with no login).
  Official profiles there often release only 30 s (`format_id` with `preview`): do not take the first result.
- **The metadata query uses the default client.** Only the download varies.
- **Piping `yt-dlp -o -` into ffmpeg does not work**: use an intermediate file.
- `yt-dlp` and `ffmpeg` may be missing: `/api/deps` says so and the other routes keep working.
- **An empty body / 404 on a chunk is how the song ends**, not an error.
- **`speaker_audio_empty` is no guarantee of progress** (the queue holds 256 events): the service has a 1 s tick.
- **A question about the world is answered on the spot, not stored.** "Is there a speaker?" and "is there a relay?" are
  computed inside `musicStatus()`: at boot there is no peripheral yet.
- **`httpx.gateway()` derives the relay's HTTP address from the configured websocket.** Music goes over HTTP, so the
  **Test** button in Settings exercises exactly the music path.
- **`$private` includes `127.0.0.0/8`**: a local world with the relay on the same PC **does not work out of the box**.
  Allow the host in `serverconfig/computercraft-server.toml` (the `allow` rule **before** the `deny`) or use a VPN IP.

## Network between computers

- **The rednet password does NOT travel: it signs.** `netx.sign` adds an HMAC-SHA1 of the content and `netx.verify`
  checks it against the sender rednet reports. The time (`t`, 60 s window) and the request number (`id`, remembered
  until it leaves the window) go along, because a message recorded today would still be valid tomorrow.
- **Do not touch `id` after signing.** It is part of the signature.
- **SHA-1 lives in `os/lib/update.lua` on purpose.** The installer runs that file raw **before the system exists**, so it
  cannot `require` anything.
- **`netx.open()` on every peripheral event, always**, or a second modem never opens.
- **SHA-1 in Lua handles the whole system**: 341 KB/s on the server, under 2 s, against the 7 s limit per resume.
- **`startup.lua` is always the last file sent** (`cluster.diff` orders it): a transfer that dies leaves a bootable node.
- **The master does not check in.** Two computers marked as master do not see each other; the **Search** button in the
  panel exists for that: it crosses `netx.peers` with the fleet and asks `whoami`.
- **A self-check must not touch the real `settings`.** An assertion that fails never reaches the restore, and one
  `settings.save()` writes the test value to disk. Every read goes through `cluster.config`, which the test replaces.
- **Rednet between computers on the same server is not a network**: 1.4 MB round trip in 14 ms.
- **`os.clock()` does not measure wall time in CC**: it counts CPU time. Use `os.epoch("utc")`.
- **When the chunk unloads the computer does not pause**: it loses its state and returns to an empty shell. What cannot
  be lost goes to disk.
- **`getFuelLevel` returns the string `"unlimited"`** when the server turns fuel off. `-1` is the internal convention.

## How to test

- `node tools/lint.js` — Lua 5.1 syntax + grep of forbidden APIs. Run it before saying you are done.
- `node tools/test.js` — kernel self-check in the built-in emulator (`tools/emu`, fengari).
  - **The `bit32` in `tools/emu/bios.lua` is arithmetic on purpose**: `band`/`bor`/`bxor` are **variadic** in CC, and the
    emulator's Lua refuses bit operators on floats. That is why `netx` checks SHA-1 and HMAC against **known values**.
- `node tools/layout.js [shots]` — opens every app at 51x19, 80x30 and 26x20 (normal, maximised and small) and reports
  widgets outside the window, controls on top of each other and text that does not fit. It must give zero.
- `node tools/debug.js os/apps/files.lua [36x10] [12,18] [fleet]` — opens an app in the emulator: screen size, clicks, fake cluster.
- `node tools/emu/emu.js --show` — boots the real OS and prints the final screen.
- `node tools/svg.js <file.svg>` — SVG to the vector format, into `os/share/vectors/`. Reads viewBox, rect, circle, polygon
  and path with M/L/H/V/Z; **not** transform, curve or group.
- `node tools/icons.js` — regenerates the icons from the text art inside the script. `--from <folder>` converts PNGs.
- `node tools/manifest.js` — regenerates `manifest.json`. Run it after any change in `os/`; new files must be
  `git add`ed first.
- `node tools/test-music.js` — the relay's music code, **without network and without the relay running**.
- `node tools/test-relay.js` — starts the real relay and talks to it like an in-game computer.
- `node tools/craftos.js live [--size 80x30]` — **a Mosaic to use**: graphics window, a speaker that makes real sound, two
  monitors, and the relay on and configured. `--check` does the same setup headless and verifies it.
  - **CC's `.settings` is a Lua table, not JSON.** `{"a":"b"}` does not load, and the failure is silent.
- `node tools/craftos.js <test|boot|bench|shot [app]|app <name>|exec "<lua>"|run <file>>` — runs on the **CraftOS-PC**
  installed on the machine. It finds the executable on Windows, or use the `CRAFTOS` variable.
  - `test` runs **two** suites on the real ROM: `tools/test/run.lua` (the same as the emulator) and
    `tools/test/regression.lua` (what broke once: sha1, transactional update), which **only runs here**.
    **A suite nobody runs is a suite that does not exist.**
- **`craftos.js` mounts `/os` from the repository folder itself**: what the OS writes to `/os/var` lands **in the repo**.
  `resetComputer()` cleans it. For the same reason, never run a test that deletes system files outside a copy.
- **The app smoke test looks at the screen, not only at whether the process died**: with `holdOnError` it stays alive
  showing the error.
- **Counting `proc.step()` does not work in both worlds.** In the emulator the clock is virtual; on CraftOS each step
  waits for a real event. Wait for the **condition**.
- **Counting operations on paper does not replace measuring.** A 50% gain was predicted for culling; it gave 25%.
- **Mind the CraftOS-PC version**: from 2.8 on it ships a ROM newer than the target (Lua 5.2, CC:T 1.109+). It catches
  integration bugs, but **not** APIs that are too new — `tools/lint.js` is the authority. For the exact ROM, extract
  `assets/computercraft/lua` from the mod jar and pass `--rom <folder>`.
- Relay: `cd relay && npm install && node relay.js` → `http://localhost:8765`.
