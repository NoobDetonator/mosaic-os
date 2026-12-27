# Writing programs

A Mosaic program is an ordinary `.lua` file, with a header that says what
it is. That gives it a name, an icon, a window size, a menu shortcut, and
a ready installer: whoever wants it just pastes the link.

This guide goes from the first program to publishing it. Windows, buttons
and colours are in the next guide, **The interface of a program**.

## The first one, in a minute

1. Right-click the empty space of the desktop and choose **New program**.
2. Give it a name. The editor opens with a program that already works.
3. Change what you like, save (Ctrl opens the editor menu, Save) and exit.
4. Open it from the **Programs** folder or the Start menu.

To edit it again: open **Files**, go to **Apps**, double-click the file
and choose **Edit**.

## A whole program

This one keeps a counter between one run and the next:

```lua
-- @name Counter
-- @version 1.0
-- @about Counts and remembers where it was
-- @window 34x8

local ui = mosaic.ui
local fsx = mosaic.lib("fsx")

local FILE = "/home/counter.json"
local data = fsx.readJSON(FILE, { n = 0 })

local f = ui.form()
local label

local function add(k)
  data.n = data.n + k
  label.text = "Total: " .. data.n
  fsx.writeJSON(FILE, data)
  f.dirty = true
end

ui.row(f, { bottom = 0, items = {
  { text = "&More",
    onClick = function() add(1) end },
  { text = "&Less",
    onClick = function() add(-1) end },
} })
label = f:add(ui.label { x = 2, y = 2, w = -2 })

add(0)
f:run()
```

It has the four parts of almost every program: the header, what it keeps,
the actions, and the window. The `f:run()` at the end shows the window and
waits for clicks and keys until someone closes it.

A larger example, with a list and an icon, is in the Mosaic repository, in
the `examples/todo` folder. You can install it and copy it.

## The header

It goes at the top of the file, in comments. Everything is optional.

| field | what it is for |
|---|---|
| `@name` | the name in the menu and on the window |
| `@version` | shown in Install |
| `@author` | who made it |
| `@about` | one line, in the footer of Install |
| `@window` | window size, like `40x14` |
| `@icon` | a `.nfp` of the program, or the name of a system icon |
| `@files` | the other files of the program, separated by commas |
| `@link` | where it updates from |
| `@startup` | `yes` asks, on install, to open with the computer |

Mosaic stops reading at the first line of code: a field after it does not
count.

`@name` also decides the file name: `New Farm` becomes
`/apps/new-farm.lua`. Changing the name creates another program instead of
updating the one that exists.

Do not use a `@window` larger than the default screen, which is 51 x 19.
The window shrinks if it does not fit, so the program must handle any
size.

## Where each thing goes

```
/apps/garden.lua      a one-file program
/apps/garden/         a program with more in it
  garden.lua          the main file, same name
  garden.nfp          the icon
/home/garden.json     what it keeps
```

The `/apps` folder is outside the system. Updating Mosaic does not touch
it, nor `/home`.

Keep the data in `/home`, never in `/apps`: removing the program deletes
its whole folder.

The computer has 1 MB of disk in total, and each file or folder takes at
least 500 bytes. One file is usually better than five small ones.

## More than one file

List the others in `@files`, with the path from the folder of the main
file:

```
-- @icon  garden.nfp
-- @files garden.nfp, lib/water.lua
```

To use the library, `require` with a dot in place of the slash:

```lua
local water = require("lib.water")
```

The file `lib/water.lua` ends by returning its table, like every Lua
library. Use only letters, numbers, dot, dash and `_` in the names.

## The icon

It is a 12 x 12 drawing in `.nfp`, the format of the computer's Paint: one
letter per point, from `0` to `f`, and a space for transparent. Each block
of 2 x 3 points takes only two colours, so simple drawings look better.

Without an icon the default tile shows. To use one from the system, write
just its name, as in `@icon music`. The names are the files in the folder
`/os/share/icons`.

## What Mosaic offers

Inside a program there is the `mosaic` table:

| name | what it does |
|---|---|
| `mosaic.ui` | windows, buttons and lists (see the next guide) |
| `mosaic.theme` | the system colours, by role |
| `mosaic.lib(name)` | loads a system library |
| `mosaic.notify(text, seconds)` | a notice in the corner of the screen |
| `mosaic.setTitle(nil, text)` | changes the window title |
| `mosaic.launchWith(options, path)` | opens another program in a window |
| `mosaic.onMonitor()` | the monitor name, or nil on the computer |
| `mosaic.screenSize()` | width and height of the whole screen |
| `mosaic.ctrlHeld()` | whether Ctrl is held right now |
| `mosaic.version` | name and version of the system |

And the libraries most useful to a program:

| library | what it is for |
|---|---|
| `fsx` | read and save: `read`, `write`, `readJSON`, `writeJSON` |
| `httpx` | internet: `get`, `getJSON`, `postJSON`, `download` |
| `hal` | peripherals: `find`, `items`, `energy`, `players`, `setRedstone` |
| `strutil` | text: `ellipsis`, `short`, `bytes`, `duration` |
| `pixel` | high-resolution drawing |

Everything the computer already had still works: `peripheral`, `redstone`,
`rednet`, `turtle`, `term`, `http`.

An example with a peripheral:

```lua
local hal = mosaic.lib("hal")
local speaker = hal.find("speaker")
if speaker then
  speaker.playNote("bell", 1, 12)
else
  mosaic.notify("Place a speaker here.")
end
```

Always check that the peripheral exists. In the game someone will take the
block away with the program open.

## The one rule you cannot break

Every loop must wait for an event. A `while true` without `os.pullEvent`
or `sleep` freezes the whole computer, and the game shuts it down in about
7 seconds.

If you use `f:run()`, that is already handled. To repeat something from
time to time, use a timer, as the next guide shows.

## Programs without a window of their own

An ordinary program that only uses `print` and `read` also works, and
installs the same way. It opens in a terminal window, which closes when it
ends. Wait for a key at the end to leave time to read.

## Starting with the computer

Anyone can tick your program in Settings, Startup. If it only makes sense
always on, like a reactor control, ask for it in the header, and Install
offers it to the person:

```lua
-- @name    Reactor
-- @startup yes
```

A program that starts with the computer opens again when it stops with an
error. So:

- If a machine is missing, stop with `error("no reactor")`. Right after a
  restart the machines may take a moment to show up, and the next try finds
  them.
- Save to disk what you cannot lose. It starts from the beginning each time.
- Ending without an error means "I am done", and it does not come back.
- While it is down, nobody is in control. Leave the machine in a safe state
  if that matters.

## Installing

The **Install** app works in three ways:

- **Link.** Paste the address and press Enter. The whole command works
  too, just as the author published it: `wget run https://...` or
  `pastebin get AbC123`.
- **Drag.** Drop the file from your PC onto Minecraft, with the computer
  open. If there are several, drop them all together. It needs CC:Tweaked
  1.101 or newer.
- **Collect.** A program left loose in the root of the computer shows up
  under **Loose on this computer**. Add takes it to the right place.

The Terminal works too: after a `wget` or `pastebin`, Mosaic asks whether
to put it in Programs. The `install` command with the link opens the
window already filled in.

If someone else's program replaces the file that starts the computer,
Mosaic warns you and offers to put it back, without losing the program.

## Publishing

**On GitHub.** Upload the `.lua` and the files in `@files` to the same
folder. Copy the address of the file's page: Install understands both the
page and the Raw button.

**On Pastebin.** For one-file programs. Copy the address or the code.

Put the address in `@link`. That way whoever got the file some other way
can update it too.

## Updating

Change the file on GitHub and raise the `@version`. Whoever has it opens
**Install**, picks the program and clicks **Update**.

What changes is what the header says: new files come in, files that left
`@files` are deleted, and what the program saved on its own stays. GitHub
takes a few minutes to serve the new version.

## When it goes wrong

| what shows up | what it is |
|---|---|
| This link opens a page | not the file; use the Raw button |
| Not a Lua program | a typing error; the line is in the message |
| Missing file | it is in `@files` but did not come; drop all together |
| Domain not permitted | the game server blocks that address |
| attempt to index nil | something was used without checking it exists |

If the program breaks, its window stays open with the error and the line
number.

## Before publishing

- It opens in a small window, 26 x 10, with nothing out of place
- It works without the peripheral, saying what is missing
- It works the first time, with no saved data
- The data goes in `/home`
- `@name`, `@version`, `@about` and `@link` are filled in
- You installed it from the link on a clean computer
