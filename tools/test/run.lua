-- Kernel self-check. Runs on the emulator (tools/test.js) or CraftOS-PC (--script). Injects
-- synthetic events and checks the composed screen. Ends with os.shutdown(0) if everything passed.
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path

local failures, passed = {}, 0
local firstFailScreen
-- Photographs the screen on the FIRST failure by itself. Declared up here and filled in below,
-- because `screen()` depends on wm, which does not exist yet at this point.
local autoSnap
local function check(cond, msg)
    if cond then
        passed = passed + 1
    else
        failures[#failures + 1] = msg
        if autoSnap then autoSnap() end
    end
end

settings.define("mosaic.clock", { type = "string", default = "real" })
local theme = require("kernel.theme")
local wm = require("kernel.wm")
local proc = require("kernel.proc")
proc.api.ui = require("kernel.ui")
proc.parentShell = shell
wm.init(term.current())
proc.init()

-- Sentinel: a hidden process that marks when one of our events has been processed. Without it,
-- internal events (proc_exit, the clock timer) throw the step count off.
local lastMarker = 0
proc.spawn { title = "sentinel", hidden = true, fn = function()
    while true do
        local _, id = os.pullEvent("test_marker")
        lastMarker = id
    end
end }

local marker = 0
local function pump(limit)
    marker = marker + 1
    local mine = marker
    os.queueEvent("test_marker", mine)
    for _ = 1, limit or 400 do
        if lastMarker >= mine then return true end
        proc.step()
    end
    return lastMarker >= mine
end

local function screen() return wm.screenshotText() end
local function line(y) return (wm.canvas.getLine(y)) end
local function snap() if not firstFailScreen then firstFailScreen = screen() end end
autoSnap = snap

-- 1. Desktop as the background window
local desk = proc.launch("/os/apps/desktop.lua", {}, {
    title = "Desktop", chrome = false, bottom = true, noclose = true,
    x = 1, y = 1, w = wm.W, h = wm.H - 1, bg = theme.desktopBg, fg = theme.desktopFg,
})
pump()
check(not desk.dead, "the desktop died on start")
check(line(wm.H):find("Start", 1, true) ~= nil, "taskbar without the Start button: " .. line(wm.H))
check(screen():find("Terminal", 1, true) ~= nil, "the Terminal icon was not drawn")

-- 2. A simple program in a window
local h = fs.open("/hello.lua", "w")
h.write('print("hello world")\nos.pullEvent("key")\n')
h.close()
local p = proc.launch("/hello.lua", {}, { title = "Hello", x = 3, y = 3, w = 20, h = 5 })
pump()
check(not p.dead, "hello died")
check(line(3):sub(3, 8) == " Hello", "wrong window title: [" .. line(3) .. "]")
check(line(4):sub(3, 13) == "hello world", "the program output did not show: [" .. line(4) .. "]")
check(proc.focus == p, "the new window did not get focus")
check(line(wm.H):find("Hello", 1, true) ~= nil, "the taskbar does not show Hello")

-- 3. Dragging by the title bar
os.queueEvent("mouse_click", 1, 5, 3)
os.queueEvent("mouse_drag", 1, 10, 6)
os.queueEvent("mouse_up", 1, 10, 6)
pump()
check(p.x == 8 and p.y == 6, "dragging failed: x=" .. p.x .. " y=" .. p.y)
check(line(6):sub(8, 13) == " Hello", "the title did not follow the drag: [" .. line(6) .. "]")

-- 4. Minimise and restore from the taskbar
os.queueEvent("mouse_click", 1, p.x + p.w - 3, p.y)
pump()
check(p.minimized == true, "minimise failed")
check(line(6):sub(8, 13) ~= " Hello", "a minimised window still shows")
local slot
for _, s in ipairs(wm.slots) do if s.p == p then slot = s end end
check(slot ~= nil, "the taskbar slot vanished")
if slot then
    os.queueEvent("mouse_click", 1, slot.x1, wm.H)
    pump()
end
check(p.minimized == false and proc.focus == p, "restoring from the taskbar failed")

-- 5. The keyboard goes only to the focused window; the program ends on 'key' and the window goes
--    away
os.queueEvent("key", keys.a, false)
os.queueEvent("char", "a")
pump()
check(p.dead == true, "hello did not end after a key")
check(line(wm.H):find("Hello", 1, true) == nil, "the taskbar still shows Hello")
check(proc.focus == desk, "focus did not go back to the desktop")

-- 6. Program error: the window holds the message (holdOnError)
local e = fs.open("/boom.lua", "w")
e.write('error("kaboom")\n')
e.close()
local b = proc.launch("/boom.lua", {}, { title = "Boom", x = 3, y = 3, w = 30, h = 6 })
pump()
check(not b.dead, "boom closed without holding the error")
check(screen():find("kaboom", 1, true) ~= nil, "the error message did not show")
os.queueEvent("mouse_click", 1, b.x + b.w - 1, b.y)   -- close (terminate)
pump()
check(b.dead == true, "closing with the x did not end the failed program")

-- 6b. Closing closes on the FIRST click, without stopping at "Terminated". One case per path:
-- normal app, program that ignores terminate, program inside the Terminal, native process.
local lf = fs.open("/loop.lua", "w")
lf.write('while true do os.pullEvent() end\n')
lf.close()
local tf = fs.open("/stubborn.lua", "w")
tf.write('while true do os.pullEventRaw() end\n')
tf.close()
local function closesOnX(name, target)
    pump()
    local prior = #proc.list()
    os.queueEvent("mouse_click", 1, target.x + target.w - 1, target.y)
    pump()
    check(target.dead == true, name .. ": one click on the x did not close the window")
    check(#proc.list() == prior - 1, name .. ": closing left another window behind")
end
local geo6b = function(t) return { title = t, x = 3, y = 3, w = 30, h = 6 } end
closesOnX("app", proc.launch("/loop.lua", {}, geo6b("Loop")))
closesOnX("stubborn", proc.launch("/stubborn.lua", {}, geo6b("Stubborn")))
local tsh = proc.launchShell(geo6b("Terminal"))
pump()
for ch in ("/loop.lua"):gmatch(".") do os.queueEvent("char", ch) end
os.queueEvent("key", keys.enter, false)
closesOnX("program in the terminal", tsh)
local nat = geo6b("Native")
nat.fn = function() while true do os.pullEvent() end end
closesOnX("native", proc.spawn(nat))
-- Ctrl+T arrives as a loose event, without going through proc.terminate.
local ct = proc.launch("/loop.lua", {}, geo6b("Loop"))
os.queueEvent("terminate")
pump()
check(ct.dead == true, "Ctrl+T left the window open on Terminated")

-- 6c. Well-behaved windows. All with the same dummy window: only the frame matters here.
local function dummy(t)
    return proc.launch("/loop.lua", {}, { title = t })
end
local function buttonOf(p)
    for _, s in ipairs(wm.slots) do if s.p == p then return s.x1 end end
end
local already, jb = dummy("Wa"), dummy("Wb")
pump()
check(already.w >= 46 and already.h >= 14, "default window too small: " .. already.w .. "x" .. already.h)
check(already.x ~= jb.x and already.y ~= jb.y, "the second window covered the title of the first")
local place = already.x .. "," .. already.y
local xa, xb = buttonOf(already), buttonOf(jb)
proc.raise(already) proc.setFocus(already)
pump()
check(buttonOf(already) == xa and buttonOf(jb) == xb, "focusing a window moved the taskbar buttons")
proc.kill(already)
already = dummy("Wa")
check(already.x .. "," .. already.y == place, "a new window did not reuse the free spot")
-- Double click on the title maximises, and another restores.
local function doubleOnTitle(p)
    for _ = 1, 2 do
        os.queueEvent("mouse_click", 1, p.x + 3, p.y)
        os.queueEvent("mouse_up", 1, p.x + 3, p.y)
    end
    pump()
end
local beforeW = already.w
doubleOnTitle(already)
check(already.maximized and already.w == wm.W, "double-clicking the title did not maximise")
sleep(1)          -- four clicks in a row would count as three doubles
doubleOnTitle(already)
check(not already.maximized and already.w == beforeW, "double-clicking did not restore the size")
-- More windows than fit in the bar: none may vanish without a trace.
local pile = { already, jb }
for i = 1, 12 do pile[#pile + 1] = dummy("M" .. i) end
pump()
local withButton, more = 0, nil
for _, s in ipairs(wm.slots) do if s.p then withButton = withButton + 1 else more = s end end
check(more ~= nil, "a window was left without a button and without +N")
check(more and line(wm.H):find("+" .. (#pile - withButton), 1, true) ~= nil, "the +N count is wrong: " .. line(wm.H))
os.queueEvent("mouse_click", 1, more and more.x1 or 1, wm.H)
pump()
local foundTasks
for _, q in ipairs(proc.list()) do if q.title == "Tasks" then foundTasks = q end end
check(foundTasks ~= nil, "+N did not open Tasks")
if foundTasks then proc.kill(foundTasks) end
for _, q in ipairs(pile) do proc.kill(q) end
-- An open dialog follows a window that changes size.
local dm = proc.spawn { title = "Dlg", fn = function() mosaic.ui.msgbox("Hi", "Middle") end }
pump()
wm.toggleMax(dm)
proc.resume(dm, "term_resize")
pump()
local middle
for y = 1, wm.H do middle = middle or line(y):find(" Middle", 1, true) end
check(middle and math.abs(middle + 12 - wm.W / 2) <= 2, "the dialog did not go back to the middle: " .. tostring(middle))
proc.kill(dm)
pump()

-- 6d. An idle computer does not redraw: an event that writes nothing costs no frame.
local brush = proc.spawn { title = "Brush", fn = function()
    while true do
        if os.pullEvent() == "test_paint" then term.setCursorPos(1, 1) term.write("PAINTED") end
    end
end }
pump()
wm.toasts = {}
local frames, renderReal = 0, wm.render
wm.render = function(...) frames = frames + 1 return renderReal(...) end
for _ = 1, 10 do os.queueEvent("test_nothing") end
pump()
check(frames <= 1, "an event with no drawing redrew the screen " .. frames .. " times")
os.queueEvent("test_paint")
pump()
check(screen():find("PAINTED", 1, true) ~= nil, "what the program wrote did not reach the screen")
wm.render = renderReal
proc.kill(brush)
pump()

-- 7. A native process (fn) crash becomes an error window; the kernel goes on
local c = proc.spawn { title = "Native", fn = function() error("native failure") end }
check(c.dead == true, "a native process with an error did not die")
pump()
check(screen():find("native failure", 1, true) ~= nil, "the crash window did not show")
os.queueEvent("key", keys.enter, false)   -- OK button
pump()
if screen():find("native failure", 1, true) ~= nil then snap() end
check(screen():find("native failure", 1, true) == nil, "the crash window did not close with Enter")

-- 8. The Start menu opens, and closes on an outside click
os.queueEvent("mouse_click", 1, 3, wm.H)
pump()
if not (proc.startMenu and not proc.startMenu.dead) then snap() end
check(proc.startMenu and not proc.startMenu.dead, "the Start menu did not open")
check(screen():find("Terminal", 1, true) ~= nil, "the Start menu has no items")
os.queueEvent("mouse_click", 1, wm.W - 2, 3)   -- click on the desktop
pump()
check(proc.startMenu.dead == true, "the Start menu did not close when it lost focus")

-- 8b. Right-clicking in the Start menu opens the context menu WITHOUT closing Start. The kernel
-- kills a popup when its process loses focus; the context menu is a child window of the same
-- process.
os.queueEvent("mouse_click", 1, 3, wm.H)
pump()
check(proc.startMenu and not proc.startMenu.dead, "the Start menu did not reopen")
os.queueEvent("mouse_click", 2, 5, 3)   -- button 2 on the first list item
pump()
if screen():find("Create shortcut", 1, true) == nil then snap() end
check(screen():find("Create shortcut", 1, true) ~= nil, "the Start context menu did not show")
check(not proc.startMenu.dead, "Start died when opening its own context menu")
os.queueEvent("key", keys.escape, false)
pump()
check(screen():find("Create shortcut", 1, true) == nil, "the context menu did not close with Esc")
os.queueEvent("key", keys.escape, false)
pump()

-- 9. Interactive shell: types a command
local sh = proc.launchShell { x = 2, y = 2, w = 40, h = 8 }
pump()
for ch in ("/hello.lua"):gmatch(".") do os.queueEvent("char", ch) end
os.queueEvent("key", keys.enter, false)
pump()
pump()
if screen():find("hello world", 1, true) == nil then snap() end
check(screen():find("hello world", 1, true) ~= nil, "the shell did not run the typed program")
check(not sh.dead, "the shell closed by itself")

-- 10. The task manager opens and lists the Terminal
local tm = proc.launch("/os/apps/taskman.lua", {}, { title = "Tasks", x = 5, y = 4, w = 44, h = 12 })
pump()
check(not tm.dead, "taskman died")
if screen():find("Terminal", 1, true) == nil then snap() end
check(screen():find("Terminal", 1, true) ~= nil, "taskman did not list the Terminal")

-- 11. Confirmation dialog inside a native app
local answer
local d = proc.spawn { title = "Dlg", x = 2, y = 2, w = 40, h = 10, fn = function()
    answer = mosaic.ui.confirm("Continue?", "Test")
end }
pump()
if screen():find("Continue?", 1, true) == nil then snap() end
check(screen():find("Continue?", 1, true) ~= nil, "the confirm dialog did not show")
os.queueEvent("key", keys.enter, false)   -- default button = Yes
pump()
check(answer == true, "confirm did not return true (" .. tostring(answer) .. ")")
check(d.dead == true, "the dialog process did not end")

-- 11b. A program that left the disk takes its shortcuts along, and only its own
local registry = require("apps.registry")
local fsxT = require("lib.fsx")
local link = require("lib.shortcut")
registry.builtin[#registry.builtin + 1] = { id = "gone", name = "Gone", path = "/os/apps/gone.lua" }
registry.seed()
local seeds = fsxT.readJSON(registry.SEED_FILE, {})
seeds.gone = true
fsxT.writeJSON(registry.SEED_FILE, seeds)
local orphan = link.create(registry.PROGRAMS_DIR, { name = "Other name", app = "gone" })
local alive = link.create(registry.PROGRAMS_DIR, { name = "Alive", app = "files" })
registry.seed()
check(orphan and not fs.exists(orphan), "the shortcut of a removed program was left behind")
check(alive and fs.exists(alive), "the clean-up took the shortcut of an existing program")
check(fsxT.readJSON(registry.SEED_FILE, {}).gone == nil, "the shortcut would not come back after a reinstall")
if alive then fs.delete(alive) end
table.remove(registry.builtin)

-- 11c. The person's programs: install from a link, update without losing data, drag in, remove
do
    local programs, httpx = require("lib.programs"), require("lib.httpx")
    local web, realGet = {}, httpx.get
    httpx.get = function(url) return web[url], web[url] and 200 or "Not Found" end
    local function get(url)
        local main = assert(programs.download(assert(programs.parseLink(url))))
        return programs.prepare(main, url)
    end
    local function linksOf(id)
        local n = 0
        for _, dir in ipairs({ registry.DESKTOP_DIR, registry.PROGRAMS_DIR }) do
            for _, name in ipairs(fs.list(dir)) do
                local s = link.read(dir .. "/" .. name)
                if s and s.app == id then n = n + 1 end
            end
        end
        return n
    end

    local U = "https://x.test/repo/garden.lua"
    web[U] = "-- @name Good Garden\n-- @version 1\n-- @window 30x9\n-- @icon garden.nfp\n-- @files garden.nfp, lib/old.lua\nprint('v1')"
    web["https://x.test/repo/garden.nfp"] = "0f0f"
    check(select(2, get(U)):find("old.lua", 1, true) ~= nil, "a missing file must be named")
    check(programs.find("good-garden") == nil, "a partial download must not install anything")
    web["https://x.test/repo/lib/old.lua"] = "return 1"
    local p, why = programs.install(assert(get(U)))
    check(p and p.dir == "/apps/good-garden", "a program with files should become a folder: " .. tostring(why))
    check(p.image == "/apps/good-garden/garden.nfp", "program icon: " .. tostring(p.image))
    check(get(U).same, "the same content must be recognised")
    registry.seed()
    local app = registry.byId("user:good-garden")
    check(app and app.name == "Good Garden" and app.w == 30 and app.h == 9, "the registry did not read the header")
    check(linksOf("user:good-garden") == 1, "an installed program has no shortcut in Programs")
    check(link.iconFor(nil, false, { app = "user:good-garden" }) == p.image, "the shortcut does not use the program icon")

    -- Updating: the data it saved stays, the file the new version dropped goes away.
    fsxT.write("/apps/good-garden/data.txt", "harvest")
    web[U] = "-- @name Good Garden\n-- @version 2\n-- @files garden.nfp\nprint('v2')"
    check(programs.linkOf(p) == U, "it did not remember where it came from")
    local free = fs.getFreeSpace
    fs.getFreeSpace = function() return 100 end
    check(programs.install(get(U)) == nil and fsxT.read(p.path):find("v1", 1, true) ~= nil,
        "a full disk must refuse before touching the old version")
    fs.getFreeSpace = free
    check(programs.install(get(U)).meta.version == "2", "the new version did not go in")
    check(fsxT.read("/apps/good-garden/data.txt") == "harvest", "updating deleted the program data")
    check(not fs.exists("/apps/good-garden/lib/old.lua"), "a file of the old version was left behind")
    check(not fs.exists("/apps/.new"), "the staging folder was left behind")

    -- What comes from outside is checked before it is written.
    check(programs.prepare({ name = "a.lua", data = "<!DOCTYPE html><p>" }, U) == nil, "it accepted a page as a program")
    check(programs.prepare({ name = "a.lua", data = "local = 1" }, U) == nil, "it accepted a file that is not Lua")
    for _, bad in ipairs({ "../../os/boot.lua", "/os/boot.lua", "a//b.lua" }) do
        check(programs.prepare({ name = "a.lua", data = "-- @files " .. bad .. "\n" }, U) == nil,
            "it accepted a path outside the folder: " .. bad)
    end
    local m, sure = programs.mains({ { name = "a.lua", data = "x=1" }, { name = "b.lua", data = "x=1" } })
    check(#m == 2 and sure == false, "two .lua files without @name are ambiguous")
    m, sure = programs.mains({ { name = "a.lua", data = "-- @name A" }, { name = "b.lua", data = "x=1" } })
    check(#m == 1 and m[1].name == "a.lua" and sure, "the one with @name is the main file")

    -- Dragging onto the window: an icon without @files comes along. (Direct event: the queue drops
    -- functions.)
    local ap = registry.open(registry.byId("install"))
    ap = proc.get(ap)
    pump()
    local function file(name, data)
        return { getName = function() return name end, readAll = function() return data end, close = function() end }
    end
    proc.resume(ap, "file_transfer", { getFiles = function()
        return { file("data.txt", "7"), file("game.lua", "print(7)") }
    end })
    pump()
    check(screen():find("Install game", 1, true) ~= nil, "dragging did not ask whether to install")
    os.queueEvent("key", keys.enter, false)
    pump()
    check(fsxT.read("/apps/game/data.txt") == "7" and programs.find("game") ~= nil, "dragging did not install everything")
    check(screen():find("Your programs", 1, true) ~= nil, "the list did not show the new program")
    -- @startup only asks: the person decides.
    proc.resume(ap, "file_transfer", { getFiles = function()
        return { file("pump.lua", "-- @name Pump\n-- @startup yes\nprint(1)") }
    end })
    pump()
    os.queueEvent("key", keys.enter, false)
    pump()
    check(screen():find("open with the computer", 1, true) ~= nil and not registry.startsUp({ id = "user:pump" }),
        "a program with @startup must ask first")
    os.queueEvent("key", keys.enter, false)
    pump()
    check(registry.startsUp({ id = "user:pump" }), "accepting did not put it in the startup list")
    proc.kill(ap)
    pump()

    check(programs.create("My Test") == "/apps/my-test.lua" and load(fsxT.read("/apps/my-test.lua"), "=t", "t", {}),
        "the New program template is not Lua")
    registry.seed()
    for _, id in ipairs({ "good-garden", "game", "my-test", "pump" }) do check(programs.remove(id), "did not remove " .. id) end
    registry.seed()
    check(#programs.list() == 0 and linksOf("user:good-garden") == 0, "removing left a program or shortcut behind")
    check(programs.linkOf({ id = "good-garden", meta = {} }) == nil, "removing left the link behind")
    httpx.get = realGet
end

-- 11d. An open dialog must not eat the program's timer: the Clock used to stop after the alarm
do
    local played, id = false, nil
    local dp = proc.spawn { title = "timer", x = 2, y = 2, w = 40, h = 12, fn = function()
        local fm = mosaic.ui.form()
        id = os.startTimer(1000)
        fm.onEvent = function(_, ev, a) if ev == "timer" and a == id then played = true end end
        mosaic.ui.msgbox("hi")
        fm:run()
    end }
    pump()
    os.queueEvent("timer", id)
    pump()
    check(not dp.dead and not played, "the dialog should be in front")
    os.queueEvent("key", keys.enter, false)
    pump()
    pump()   -- the timer goes back to the queue once the dialog closes
    check(played, "the timer that fired with the dialog open was lost")
    proc.kill(dp)
    pump()
end

-- 11d2. A computer that ran the Portuguese versions keeps its files, shortcuts and settings
do
    local migrate = require("lib.migrate")
    local hadPrograms = fs.exists("/home/programs")
    if hadPrograms then fs.move("/home/programs", "/home/programs-aside") end
    local seedBefore = fsxT.read(registry.SEED_FILE)
    fsxT.write("/home/notas/market.txt", "milk")
    fsxT.write("/home/programas/keep.txt", "7")
    fs.makeDir("/home/desktop")
    local sc = require("lib.shortcut")
    sc.write("/home/desktop/Programas.lnk", { name = "Programas", path = "/home/programas", icon = "folder" })
    sc.write("/home/programas/Notas.lnk", { name = "Notas", app = "notes" })
    sc.write("/home/programas/My clock.lnk", { name = "My clock", app = "clock" })
    sc.write("/home/desktop/market.lnk", { name = "market", path = "/home/notas/market.txt" })
    fsxT.writeJSON(registry.SEED_FILE, { __programas = true, notes = true, clock = true })
    settings.set("mosaic.som.volume", 2)
    settings.set("mosaic.cluster.role", "mestre")
    local hadNotes = fs.exists("/home/notes")
    if hadNotes then fs.move("/home/notes", "/home/notes-aside") end

    migrate.settings()
    migrate.files()
    migrate.files()   -- the second boot finds nothing to do
    registry.seed()
    check(settings.get("mosaic.sound.volume") == 2 and settings.get("mosaic.som.volume") == nil, "the volume was lost")
    check(settings.get("mosaic.cluster.role") == "master", "the master stopped being the master")
    check(fsxT.read("/home/notes/market.txt") == "milk" and not fs.exists("/home/notas"), "the notes did not move")
    check(fsxT.read("/home/programs/keep.txt") == "7", "Programs did not move")
    check(sc.read("/home/programs/Notes.lnk") and not fs.exists("/home/programs/Notas.lnk"), "Notas was not renamed")
    check(sc.read("/home/programs/My clock.lnk") ~= nil, "a name the person chose was changed")
    check((sc.read("/home/desktop/market.lnk") or {}).path == "/home/notes/market.txt", "a shortcut lost its target")
    local toPrograms = 0
    for _, f in ipairs(fs.list("/home/desktop")) do
        local s = sc.read("/home/desktop/" .. f)
        if s and s.path == "/home/programs" and s.name == "Programs" then toPrograms = toPrograms + 1 end
    end
    check(toPrograms >= 1 and not fs.exists("/home/desktop/Programas.lnk"), "the Programs shortcut was not carried over")
    check(not fs.exists("/home/desktop/Programs (3).lnk"), "seeding repeated the Programs shortcut")

    settings.set("mosaic.sound.volume", 1)
    settings.unset("mosaic.cluster.role")
    fs.delete("/home/desktop/market.lnk")
    fs.delete("/home/programs")
    fs.delete("/home/notes")
    if hadPrograms then fs.move("/home/programs-aside", "/home/programs") end
    if hadNotes then fs.move("/home/notes-aside", "/home/notes") end
    if seedBefore then fsxT.write(registry.SEED_FILE, seedBefore) end
end

-- 11e. Guide examples must work: every ```lua block compiles, and those with f:run() open
for _, guide in ipairs({ "04-your-programs.md", "04b-interface.md" }) do
    local n = 0
    for block in (fsxT.read("/os/docs/" .. guide) or ""):gmatch("```lua\n(.-)```") do
        n = n + 1
        local name = guide .. " example " .. n
        local ok, err = load(block, "=" .. name, "t", {})
        check(ok ~= nil, name .. " does not compile: " .. tostring(err))
        for row in block:gmatch("[^\n]+") do
            check(#row <= 48, name .. " has a line that does not fit in Help: " .. row)
        end
        if ok and block:find("f:run()", 1, true) then
            fsxT.write("/example.lua", block)
            local ep = proc.launch("/example.lua", {}, { title = name, x = 2, y = 2, w = 46, h = 14 })
            pump()
            local view = screen()
            check(not ep.dead and not view:find("attempt to") and not view:find("Press any key"),
                name .. " did not open: " .. view:sub(1, 400))
            proc.kill(ep)
            pump()
        end
    end
    check(n > 0, guide .. " has no example at all")
end
fs.delete("/example.lua")
do  -- the guide promises it: a library in @files loads with require("lib.x")
    fsxT.write("/apps/sprinkler/lib/water.lua", "return { n = 41 }")
    fsxT.write("/apps/sprinkler/sprinkler.lua",
        "-- @files lib/water.lua\nprint('water ' .. require('lib.water').n + 1) os.pullEvent('key')")
    local rp = proc.get(registry.open(registry.byId("user:sprinkler")))
    pump()
    check(screen():find("water 42", 1, true) ~= nil, "requiring the program library failed")
    proc.kill(rp)
    fs.delete("/apps/sprinkler")
    pump()
end

-- 12. Every app opens without breaking
local apps = { "install", "files", "settings", "periph", "notes", "calc", "clock", "help", "pkg", "netcenter", "taskman", "folder", "music", "cluster" }
for _, name in ipairs(apps) do
    local path = "/os/apps/" .. name .. ".lua"
    local ap = proc.launch(path, {}, { title = name, x = 2, y = 2, w = wm.W - 4, h = wm.H - 5 })
    pump()
    if ap.dead then snap() end
    check(not ap.dead, "app " .. name .. " closed by itself on open")
    -- holdOnError keeps the process alive showing the error, so "it did not die" is not enough.
    local view = screen()
    local crashed = view:find("attempt to") or view:find("Press any key")
    if crashed then snap() end
    check(not crashed, "app " .. name .. " opened with an error on screen")
    proc.kill(ap)
    pump()
end

-- 13. Libraries load and work
local strutil = require("lib.strutil")
check(strutil.bytes(2048) == "2.0 KB", "wrong strutil.bytes: " .. strutil.bytes(2048))
check(strutil.short(1500000) == "1.50M", "wrong strutil.short: " .. strutil.short(1500000))
check(strutil.duration(3725) == "1h 2m", "wrong strutil.duration: " .. strutil.duration(3725))
check(strutil.itemName("minecraft:iron_ingot") == "Iron Ingot", "wrong strutil.itemName")
check(#strutil.wrap("one two six eight nine", 10) == 3, "wrong strutil.wrap: " .. #strutil.wrap("one two six eight nine", 10))
local fsx = require("lib.fsx")
check(fsx.write("/tmp_test.txt", "abc") == true, "fsx.write failed")
check(fsx.read("/tmp_test.txt") == "abc", "fsx.read failed")
check(fsx.writeJSON("/tmp_test.json", { a = 1 }) == true, "fsx.writeJSON failed")
check(fsx.readJSON("/tmp_test.json").a == 1, "fsx.readJSON failed")
check(fsx.uniqueName("/tmp_test.txt") == "/tmp_test (2).txt", "wrong fsx.uniqueName: " .. fsx.uniqueName("/tmp_test.txt"))
check(require("kernel.draw").demo() == true, "kernel.draw self-check failed")
check(require("lib.pixel").demo() == true, "lib.pixel self-check failed")
check(require("lib.icons").demo() == true, "lib.icons self-check failed")
check(require("lib.vector").demo() == true, "lib.vector self-check failed")
check(require("kernel.draw").HALF:byte() == 149, "wrong half-cell character")
local hal = require("lib.hal")
check(type(hal.list()) == "table", "hal.list did not return a table")
check(hal.find("chatBox") == nil, "hal.find found a missing peripheral")
local logger = require("lib.log").open("test")
logger:info("test line")
check(#logger:tail(10) >= 1, "the log was not written")
local okHttpx, errHttpx = pcall(require("lib.httpx").demo)
check(okHttpx, "httpx.demo failed: " .. tostring(errHttpx))
local okPixel, errPixel = pcall(require("lib.pixel").demo)
check(okPixel, "pixel.demo failed: " .. tostring(errPixel))
-- The file libs: shortcut, clipboard, properties and the operations. Each brings its own
-- self-check; here we only require it to pass.
for _, name in ipairs({ "shortcut", "clip", "props", "fileops", "programs", "expr", "mcmath", "plot", "mesh", "three", "audio", "netx", "cluster" }) do
    local okLib, errLib = pcall(require("lib." .. name).demo)
    check(okLib, name .. ".demo failed: " .. tostring(errLib))
end
-- The Help app reads /os/docs; without it, it opens empty.
check(fs.isDir("/os/docs"), "no /os/docs: the Help app would be empty")
local mdCount = 0
for _, n in ipairs(fs.list("/os/docs") or {}) do if n:match("%.md$") then mdCount = mdCount + 1 end end
check(mdCount >= 4, "too few guides in /os/docs: " .. mdCount)

check(require("kernel.ui").pad("abcdefgh", 6) == "abcd..", "text cut without a mark")
check(require("kernel.ui").pad("abc     ", 5) == "abc  ", "trailing spaces are not a cut")

-- 14. A form scrolls when the content is taller than the window
local ui = proc.api.ui
local vw = window.create(wm.canvas, 1, 1, 20, 5, false)
local sf = ui.form { term = vw }
sf:add(ui.label { x = 1, y = 1, text = "top" })
local bottom = sf:add(ui.button { x = 1, y = 12, text = "bottom" })
check(sf:contentHeight() == 12, "wrong contentHeight: " .. sf:contentHeight())
check(sf:maxScroll(5) == 7, "wrong maxScroll: " .. sf:maxScroll(5))
sf:scrollTo(999, 5)
check(sf.scroll == 7, "scrollTo did not stop at the end: " .. tostring(sf.scroll))
sf.scroll = 0
sf:reveal(bottom)
check(sf.scroll == 7, "reveal did not bring the widget on screen: " .. tostring(sf.scroll))
sf:draw()
check(vw.getLine(5):find("bottom", 1, true) ~= nil, "a scrolled widget did not draw on the last row")
local clicked = false
bottom.onClick = function() clicked = true end
sf:handle("mouse_click", 1, 1, 5)          -- click on screen row 5 = content row 12
check(clicked, "a click on a scrolled widget did not reach it")
sf.scroll = 0
sf:handle("mouse_scroll", 1, 1, 3)          -- wheel outside a scrollable widget = scrolls the form
check(sf.scroll == 1, "the mouse wheel did not scroll the form: " .. tostring(sf.scroll))

-- Pinned widget: stays on screen while the rest scrolls. Navigation bars use it.
local fixed = sf:add(ui.button { x = 12, y = 5, text = "pinned", pinned = true })
check(sf:contentHeight() == 12, "a pinned widget must not count in the scrollable height: " .. sf:contentHeight())
sf.scroll = 7
sf:draw()
check(vw.getLine(5):find("pinned", 1, true) ~= nil, "the pinned widget vanished when the form scrolled")
local fixedClicked = false
fixed.onClick = function() fixedClicked = true end
sf:handle("mouse_click", 1, 13, 5)          -- SCREEN row 5, with the form scrolled by 7
check(fixedClicked, "a click on the pinned widget did not reach it")

-- 15. Windows have no shadow: over the desktop nothing changes outside them. The outline only
--     exists where a window touches another of the same colour, and never over a letter. Copy:
--     proc.list() is the live table, and closing inside the loop would skip the neighbour.
for _, q in ipairs({ table.unpack(proc.list()) }) do
    if not q.bottom and not q.hidden then proc.kill(q) end
end
pump()
local hs = fs.open("/outline.lua", "w")
hs.write('term.setCursorPos(1, 5) term.write(("X"):rep(40)) os.pullEvent("key")\n')
hs.close()
local function row(y)
    local text, fg, bg = wm.canvas.getLine(y)
    return { text = text, fg = fg, bg = bg }
end
local prior = {}
for y = 1, wm.H - 1 do prior[y] = row(y) end
local back = proc.launch("/outline.lua", {}, { title = "Back", x = 3, y = 3, w = 30, h = 9 })
pump()
check(not back.dead, "the outline process died")
for y = 1, wm.H - 1 do
    local l = row(y)
    local inside = y >= 3 and y <= 12
    local x = inside and 33 or 1
    check(l.text:sub(x) == prior[y].text:sub(x) and l.bg:sub(x) == prior[y].bg:sub(x),
        "the window drew outside itself on row " .. y)
end
-- The content of "Back" starts on row 4, so the Xs are on 8; "Front" covers 6..10, columns 8..17.
local front = proc.launch("/outline.lua", {}, { title = "Front", x = 8, y = 6, w = 10, h = 4 })
pump()
local edge = colors.toBlit(theme.shadow)
check(row(7).fg:sub(18, 18) == edge and row(7).text:sub(18, 18):byte() >= 128,
    "a window over another of the same colour got no outline")
check(row(8).text:sub(18, 18) == "X", "the outline erased a letter of the window behind")
proc.kill(front)
proc.kill(back)
pump()

-- 15b. The dropdown list opens right at the field, even with the form scrolled.
do
    local ui = require("kernel.ui")
    local originalMenu, didOpen = ui.menu, nil
    ui.menu = function(_, _, y) didOpen = y end
    local df = ui.form()
    local _, H = term.getSize()
    local field = df:add(ui.dropdown { x = 2, y = 25, w = 10, items = { "node", "master" } })
    df.scroll = 20
    field:open()
    check(didOpen == 6, "scrolled form: the list opened on row " .. tostring(didOpen) .. ", and the field is on 5")
    df.scroll = 25 - H
    field:open()
    check(didOpen == H - 2, "with no room below, the list must open above the field: " .. tostring(didOpen))
    field.pinned, field.y, df.scroll = true, 5, 20
    field:open()
    check(didOpen == 6, "a pinned field does not scroll: the list opened on row " .. tostring(didOpen))
    ui.menu = originalMenu
end

-- 14. Keyboard navigation
local ui = require("kernel.ui")
local label, letter, mark = ui.mnemonic("&Save")
check(label == "Save", "mnemonic returned the wrong label: " .. tostring(label))
check(letter == "s", "mnemonic found the wrong letter: " .. tostring(letter))
check(mark == 1, "mnemonic marked the wrong position: " .. tostring(mark))
check(select(2, ui.mnemonic("No shortcut")) == nil, "text without & must have no shortcut")
check(ui.mnemonic("A && B") == "A & B", "&& should become a literal &")

-- Enter triggers the form's default button; Esc the cancel one.
local choice
local kb = proc.spawn { title = "Keyboard", x = 2, y = 2, w = 40, h = 8, fn = function()
    choice = mosaic.ui.confirm("Go?", "Test")
end }
pump()
os.queueEvent("key", keys.escape, false)
pump()
check(choice == false, "Esc should trigger the cancel button (" .. tostring(choice) .. ")")
check(kb.dead == true, "the dialog process did not end after Esc")

-- Ctrl+Esc opens the Start menu
os.queueEvent("key", keys.leftCtrl, false)
os.queueEvent("key", keys.escape, false)
pump()
if not (proc.startMenu and not proc.startMenu.dead) then snap() end
check(proc.startMenu and not proc.startMenu.dead, "Ctrl+Esc did not open the Start menu")
os.queueEvent("key_up", keys.leftCtrl)
os.queueEvent("mouse_click", 1, wm.W - 2, 3)
pump()

-- Alt+F4 closes the focused window
local victim = proc.launch("/hello.lua", {}, { title = "Victim", x = 3, y = 3, w = 20, h = 5 })
pump()
check(proc.focus == victim, "the new window should have focus")
os.queueEvent("key", keys.leftAlt, false)
os.queueEvent("key", keys.f4, false)
os.queueEvent("key_up", keys.leftAlt)
pump()
check(victim.dead == true, "Alt+F4 did not close the focused window")

-- Arrows walk the desktop icons, and Enter opens the selected one. Counting processes is the only
-- way to see it from outside: earlier tests left windows over the icons.
proc.setFocus(desk)
local prior = #mosaic.list()
os.queueEvent("key", keys.home, false)
pump()
os.queueEvent("key", keys.enter, false)
pump()
check(not desk.dead, "the desktop died on arrow keys")
check(#mosaic.list() > prior, "Enter on the desktop did not open the selected icon")

-- 15. Keyboard pointer
os.queueEvent("key", keys.leftAlt, false)
os.queueEvent("key", keys.m, false)
os.queueEvent("key_up", keys.leftAlt)
pump()
check(wm.pointer.on == true, "Alt+M did not turn on the keyboard pointer")
local px, py = wm.pointer.x, wm.pointer.y
os.queueEvent("key", keys.right, false)
pump()
check(wm.pointer.x == px + 1, "the right arrow did not move the pointer")
os.queueEvent("key", keys.down, false)
pump()
check(wm.pointer.y == py + 1, "the down arrow did not move the pointer")
-- a held key moves faster
os.queueEvent("key", keys.right, true)
pump()
check(wm.pointer.x == px + 4, "a held key should move 3 at a time")

-- Enter becomes a real click: aim at the Start button and the menu must open.
if proc.startMenu and not proc.startMenu.dead then proc.kill(proc.startMenu) proc.startMenu = nil end
wm.pointer.x, wm.pointer.y = 3, wm.H
os.queueEvent("key", keys.enter, false)
os.queueEvent("key_up", keys.enter)
-- Two pumps: the synthetic click enters the queue AFTER this pump's marker, so it is only processed
-- on the next round.
pump()
pump()
if not (proc.startMenu and not proc.startMenu.dead) then snap() end
check(proc.startMenu and not proc.startMenu.dead, "Enter on the pointer did not click the Start button")

-- While on, the pointer swallows the arrows: the focused app must not see them.
check(wm.pointer.on == true, "the pointer should stay on")
os.queueEvent("key", keys.escape, false)
pump()
check(wm.pointer.on == false, "Esc did not turn off the keyboard pointer")

-- 16. Anchoring and button rows
local uiL = require("kernel.ui")
local anchored = proc.spawn { title = "Anc", x = 2, y = 2, w = 30, h = 10, fn = function()
    local ui = mosaic.ui
    local form = ui.form()
    local bar = ui.row(form, { bottom = 0, items = {
        { text = "One" }, { text = "Two" }, { text = "Three" }, { text = "Four" },
        { text = "Five" }, { text = "Six" },
    } })
    local footer = form:add(ui.label { x = 1, above = bar, w = "fill", text = "footer" })
    local list = form:add(ui.list { x = 1, y = 1, w = "fill", fillTo = footer, items = { "a" } })
    _G.__anc = { bar = bar, footer = footer, list = list, form = form }
    form:run()
end }
pump()
local a = _G.__anc
check(a ~= nil, "the anchored app did not run")
if a then
    -- 6 buttons do not fit in 30 columns: the row must wrap onto more than one line
    check(a.bar.lines > 1, "the row should have wrapped at 30 columns (rows=" .. a.bar.lines .. ")")
    check(a.footer.y == a.bar.y - 1, "the footer is not right above the row")
    check(a.list.h == a.footer.y - 1, "the list did not fill down to the footer")
    check(a.list.w == 30, "the list did not take the full width: " .. a.list.w)
    -- No button may go past the edge.
    for _, b in ipairs(a.bar.buttons) do
        check(b.x + b.w - 1 <= 30, "button " .. b.text .. " went past the edge")
    end
    -- Wider window: the row goes back to one line and the list grows.
    local height = a.list.h
    a.form:layout(60, 10)
    check(a.bar.lines == 1, "at 60 columns the row should fit on one line")
    check(a.list.h > height, "the list should grow when the row frees a line")
end
proc.kill(anchored)
pump()

-- 17. A dialog in a tight window must not overflow
local answered
local tiny = proc.spawn { title = "T", x = 2, y = 2, w = 12, h = 3, fn = function()
    answered = mosaic.ui.confirm("A rather long text that cannot possibly fit in here.", "Confirm")
end }
pump()
local view = screen()
if view:find("Yes", 1, true) == nil then snap() end
check(view:find("No", 1, true) ~= nil, "the No button vanished in the tight window")
check(view:find("Yes", 1, true) ~= nil, "the Yes button vanished in the tight window")
-- The buttons must be on the LAST row of the dialog, with the text above.
local buttonLine, textLine
do
    local NL = string.char(10)
    local y = 1
    for row in (view .. NL):gmatch("(.-)" .. NL) do
        if row:find("Yes", 1, true) then buttonLine = y end
        if row:find("rather", 1, true) then textLine = y end
        y = y + 1
    end
end
check(textLine and buttonLine and textLine < buttonLine,
    "the text should be above the buttons (text=" .. tostring(textLine) .. " buttons=" .. tostring(buttonLine) .. ")")
os.queueEvent("key", keys.escape, false)
pump()
check(answered == false, "Esc should answer no")
check(tiny.dead == true, "the tight dialog did not close")

-- 16. Files: the Places and Disks sidebar, and the F9 that hides it
local fl = proc.launch("/os/apps/files.lua", {}, { title = "Files", x = 1, y = 1, w = wm.W, h = wm.H - 2 })
pump()
check(not fl.dead, "files died on open")
if screen():find("Places", 1, true) == nil then snap() end
check(screen():find("Places", 1, true) ~= nil, "the sidebar has no Places section")
check(screen():find("Disks", 1, true) ~= nil, "the sidebar has no Disks section")
os.queueEvent("key", keys.f9, false)
pump()
check(screen():find("Places", 1, true) == nil, "F9 did not hide the sidebar")
os.queueEvent("key", keys.f9, false)
pump()
check(screen():find("Places", 1, true) ~= nil, "F9 did not bring the sidebar back")
proc.kill(fl)
pump()

-- 17. List: the arrow must not get stuck on a separator or section header.
local lw = window.create(wm.canvas, 1, 1, 20, 6, false)
local lf = ui.form { term = lw }
local ll = lf:add(ui.list { x = 1, y = 1, w = 20, h = 6, items = {
    { header = true, text = "Section" },
    { text = "one" },
    { separator = true },
    { text = "two" },
} })
ll:select(1)
check(ll.selected == 2, "selecting a header should land on the next item: " .. tostring(ll.selected))
ll:select(3)
check(ll.selected == 4, "going down onto a separator should skip to the next: " .. tostring(ll.selected))
ll:select(1)
check(ll.selected == 2, "going up to the top should stop on the item, not the header: " .. tostring(ll.selected))

-- 18. ctrlHeld: CC's `key` event does not say which modifiers are held, so whoever wants Ctrl+C has
--     to ask the kernel. If it got stuck on true, the app would treat a plain key as a shortcut.
os.queueEvent("key", keys.leftCtrl, false)
pump()
check(proc.api.ctrlHeld() == true, "ctrlHeld did not see Ctrl being held")
os.queueEvent("key_up", keys.leftCtrl)
pump()
check(proc.api.ctrlHeld() == false, "ctrlHeld got stuck after key_up")

-- 19. Focus must not stay on a hidden widget: keystrokes would vanish in it.
local hw2 = window.create(wm.canvas, 1, 1, 30, 6, false)
local hf = ui.form { term = hw2 }
local hideable = hf:add(ui.list { x = 1, y = 1, w = 10, h = 4, items = { { text = "a" } } })
local other = hf:add(ui.textbox { x = 12, y = 1, w = 10 })
hf:setFocus(hideable)
check(hf.focused == hideable, "could not focus the first widget")
hideable.visible = false
hf:layout(30, 6)
check(hf.focused == other, "focus stayed on a hidden widget: keystrokes would vanish in there")

-- 20. Sound: with a speaker attached, opening and closing a window must play. Only testable outside
--     the game with a fake peripheral.
local fake = dofile("/test/fake-periph.lua")
local spk = fake.speaker("speaker_0")
fake.install()

local audio = require("lib.audio")
local found = audio.speakers()
check(#found == 1 and found[1].name == "speaker_0",
    "audio.speakers did not find the speaker by name")
check(audio.has(), "audio.has said there is no speaker")

check(audio.sfx("open") == true, "sfx did not play with a speaker attached")
check(#spk.notes == 1 and spk.notes[1][1] == "bell", "the note that played is not the open one")

-- The volume setting multiplies, and 0 must really be silent.
settings.set("mosaic.sound.volume", 0)
check(audio.sfx("open") == false, "volume 0 should be silent")
check(#spk.notes == 1, "it played even at volume 0")
settings.set("mosaic.sound.volume", 1)

-- Integration: the kernel plays by itself when a window opens and closes.
local prior = #spk.notes
local sound = proc.launch("/os/apps/notes.lua", {}, { title = "Sound", x = 2, y = 2, w = 20, h = 6 })
pump()
check(#spk.notes > prior, "opening a window played nothing")
local afterOpen = #spk.notes
proc.kill(sound) pump()
check(#spk.notes > afterOpen, "closing a window played nothing")

-- Service windows (hidden) and menus must not play: they would be clicks for no reason.
local mute = #spk.notes
local concealed = proc.spawn { title = "hidden", hidden = true, fn = function() coroutine.yield() end }
pump()
check(#spk.notes == mute, "a hidden process played a sound")
proc.kill(concealed) pump()
check(#spk.notes == mute, "closing a hidden process played a sound")

-- A crash plays open + error and nothing else. Without `silent` there would be four sounds at once:
-- open, close, error, and the error window opening.
local mute2 = #spk.notes
local falls = proc.spawn { title = "Falls", fn = function() error("on purpose") end }
pump()
check(falls.dead == true, "the test process did not die")
check(#spk.notes - mute2 == 2,
    "a crash played " .. (#spk.notes - mute2) .. " sounds instead of 2 (open + error)")
check(spk.notes[#spk.notes][1] == "bass", "the last sound of a crash must be the error one")

-- 21. Multi-screen: sending an app to the wall. Two monitors of different sizes, because several
--     bugs do not show with just one.
local mon0 = fake.monitor("monitor_0", 30, 10)
local mon1 = fake.monitor("monitor_1", 60, 20)

local hal = require("lib.hal")
local mons = hal.monitors()
check(#mons == 2, "hal.monitors did not find both monitors: " .. #mons)
check(mons[1].name == "monitor_0" and mons[1].w == 30, "a monitor came without a name or size")

-- The scale policy used by toMonitor: 0.5 wins when it opens a wide screen, because that is what
-- allows a two-column layout.
local scale = hal.fitMonitor(mon1, 26, 8, 56)
check(scale == 0.5, "fitMonitor should prefer 0.5 on a monitor that gets wide: " .. tostring(scale))
-- On a monitor that never gets wide, the LARGEST scale that still fits wins.
local small = fake.monitor("monitor_x", 26, 8)
fake.install()
local smallScale = hal.fitMonitor(small, 26, 8, 500)
check(smallScale >= 1, "fitMonitor shrank a small monitor too much: " .. tostring(smallScale))

-- A test app that writes its own size, to prove it re-adjusted.
local lastClickAt = ""
local wall = proc.spawn { title = "Wall", x = 2, y = 2, w = 20, h = 5, fn = function()
    while true do
        local w, h = term.getSize()
        term.clear()
        term.setCursorPos(1, 1) term.write("WALL " .. w .. "x" .. h)
        if lastClickAt ~= "" then term.setCursorPos(1, 2) term.write(lastClickAt) end
        local ev = { os.pullEvent() }
        if ev[1] == "mouse_click" then lastClickAt = "CLICK " .. ev[3] .. "," .. ev[4] end
    end
end }
pump()
check(screen():find("WALL", 1, true) ~= nil, "the test app did not draw on the desktop")

-- Goes to the wall.
local okMon, errMon = proc.toMonitor(wall, "monitor_0")
check(okMon, "toMonitor failed: " .. tostring(errMon))
pump()
check(wall.monitor and wall.monitor.name == "monitor_0", "the app did not record the monitor")
check(wall.term == mon0, "the app terminal did not become the monitor")

-- It drew THERE, at that size. The size is read after fitMonitor, which changes the scale.
local expected = "WALL " .. wall.monitor.w .. "x" .. wall.monitor.h
check(mon0.screen():find(expected, 1, true) ~= nil,
    "the monitor does not show '" .. expected .. "'; it shows: " .. mon0.screen():sub(1, 40))
check(wall.monitor.w > 20, "the app gained no area: " .. wall.monitor.w)

-- And it left the desktop, instead of staying there frozen on its last frame.
wm.render(proc.list(), proc.focus)
check(screen():find("WALL", 1, true) == nil, "the app is still drawn on the desktop")
-- But it stays in the taskbar, with the monitor number in front. The name may be cut (the button
-- shrinks), so only the prefix is required.
check(line(wm.H):find("0:Wal", 1, true) ~= nil,
    "the taskbar did not mark which monitor the app is on: " .. line(wm.H))

-- A touch on the wall becomes a click, without stealing the keyboard focus.
local focusBefore = proc.focus
mon0.play(5, 3)
pump()
check(mon0.screen():find("CLICK 5,3", 1, true) ~= nil,
    "the monitor touch did not reach the app as a click")
check(proc.focus == focusBefore, "the wall touch stole the keyboard focus")

-- A monitor holds one app: the second evicts the first.
local other = proc.spawn { title = "Other", x = 2, y = 2, w = 20, h = 5, fn = function()
    while true do term.clear() term.setCursorPos(1, 1) term.write("OTHER") os.pullEvent() end
end }
pump()
check(proc.toMonitor(other, "monitor_0"), "the second app did not go to the monitor")
pump()
check(wall.monitor == nil, "the first app did not leave the taken monitor")
check(proc.onMonitor("monitor_0") == other, "the monitor kept the wrong app")

-- Changing monitors takes the app along and frees the previous one.
check(proc.toMonitor(other, "monitor_1"), "could not move to the other monitor")
pump()
check(proc.onMonitor("monitor_0") == nil, "the old monitor stayed taken")
check(other.monitor.name == "monitor_1", "the app did not record the new monitor")

-- Monitor broken in the game: the app goes back to the screen instead of writing into the void.
os.queueEvent("peripheral_detach", "monitor_1")
pump()
check(other.monitor == nil, "the app stayed tied to a monitor that is gone")
check(other.term == other.win, "the app terminal did not go back to the window")

-- And the normal way back.
check(proc.toMonitor(wall, "monitor_0"), "could not send it back to the wall")
pump()
check(proc.toScreen(wall), "toScreen failed")
pump()
check(wall.monitor == nil and wall.term == wall.win, "the app did not go back to the window")
-- Raise before checking: the error window of test 20 is still open and covers this area.
proc.raise(wall)
wm.render(proc.list(), proc.focus)
check(screen():find("WALL", 1, true) ~= nil, "the app did not draw on the desktop again")

-- The path a person uses: right-click on the taskbar button.
local slot
for _, s in ipairs(wm.slots) do if s.p == wall then slot = s end end
check(slot ~= nil, "the app on the wall vanished from the taskbar")
if slot then
    os.queueEvent("mouse_click", 2, slot.x1 + 1, wm.H)
    pump()
    local view = screen()
    check(view:find("To 0", 1, true) ~= nil and view:find("To 1", 1, true) ~= nil,
        "the window menu did not list both monitors")
    -- Picking the first row sends it to monitor_0, through the event the menu fires. Two pumps: the
    -- menu only queues the event when it closes, AFTER the first pump's marker.
    os.queueEvent("key", keys.enter, false)
    pump()
    pump()
    check(wall.monitor and wall.monitor.name == "monitor_0",
        "choosing in the menu did not send the app to the wall")
end

proc.kill(wall) proc.kill(other) pump()

-- 22. Music: queue, preparation on the relay and audio reaching the speaker. With fake http: the
--     emulator has no network and CraftOS has a REAL one, and neither gives known answers.
local fh = fake.http()
settings.set("mosaic.relay.url", "ws://1.2.3.4:8765/ws/computer")
settings.set("mosaic.relay.token", "tk")

local md = proc.daemon("musicd", "/os/net/musicd.lua")
pump()
check(not md.dead, "the music service died on start")
check(type(mosaic.musicStatus) == "function", "the service did not publish musicStatus")
check(mosaic.musicStatus().relay == true, "the service did not see the relay setting")

-- The relay answers "wait" while converting: the song must not join the queue yet, and the app must
-- have something to show. Measured: preparing takes 20 to 60 s.
fh.respond("/api/music", '{"id":"abc0000000000001","state":"downloading","title":"Sweden","wait":true}')
-- Waits for the CONDITION, not for a number of steps. In the emulator the clock is virtual and 30
-- steps go by in a blink; on CraftOS each step waits for a real event.
local function waitFor(cond, steps)
    for _ = 1, steps or 300 do
        if cond() then return true end
        proc.step()
    end
    return cond()
end

os.queueEvent("mosaic:music_cmd", "add", "sweden")
pump() pump()
local sMus = mosaic.musicStatus()
check(#sMus.queue == 0, "the song joined the queue before it was ready")
check(sMus.preparing == "downloading", "the preparing state did not arrive: " .. tostring(sMus.preparing))
check(sMus.query == "Sweden", "the title being prepared did not arrive: " .. tostring(sMus.query))

-- Ready: it joins the queue. Two chunks, so the end can be seen arriving.
fh.respond("/api/music?q=sweden",
    '{"id":"abc0000000000001","title":"Sweden","author":"C418","duration":5,"chunks":2}')
-- Without sending "add" again: the service keeps asking by itself while the relay prepares, and
-- that is what is tested here.
--
-- Plain proc.step() instead of pump(): the service heartbeat is an os.startTimer, and the emulator
-- clock only moves when a timer fires.
waitFor(function() return #mosaic.musicStatus().queue > 0 end)
sMus = mosaic.musicStatus()
check(#sMus.queue == 1, "the ready song did not join the queue: " .. #sMus.queue)
check(sMus.queue[1] and sMus.queue[1].title == "Sweden", "wrong title in the queue")
check(sMus.queue[1] and sMus.queue[1].chunks == 2, "wrong chunk count")

-- Audio only runs with a decoder. The emulator has no cc.audio.dfpwm in its ROM; CraftOS does, and
-- that is where this part really runs. No fake hook: a test that always passes is not a test.
local audioLib = require("lib.audio")
if audioLib.decoder() then
    local prior = spk.samples
    fh.respond("/api/audio/", string.rep("\170", 16 * 1024))
    os.queueEvent("mosaic:music_cmd", "play")
    waitFor(function() return spk.samples > prior end)
    os.queueEvent("speaker_audio_empty", "speaker_0")
    pump()
    check(spk.samples > prior,
        "no sample reached the speaker (" .. spk.samples .. " vs " .. prior .. ")")
    local askedAudio = false
    for _, u in ipairs(fh.requests) do if u:find("/api/audio/abc0000000000001/1", 1, true) then askedAudio = true end end
    check(askedAudio, "the service did not request the first audio chunk")
end

-- A speaker that only shows up LATER. The normal case in the game (peripherals get attached with
-- the computer on): the queue filled up and nothing played.
local stored = fake.remove("speaker_0")
check(stored ~= nil, "could not remove the fake speaker")
os.queueEvent("mosaic:music_cmd", "play_index", 1)
-- Few steps on purpose: on CraftOS each proc.step() may be worth half a second. Eight give about
-- three service heartbeats: time for the error to show, if it were to.
for _ = 1, 8 do proc.step() end
local noSound = mosaic.musicStatus()
check(noSound.hasSound == false, "the service still thinks there is a speaker")
-- Missing hardware must NOT become a stored error: it would hide the app's hint about what to do
-- and stay on screen after being solved.
check(noSound.error == nil, "a missing speaker became an error: " .. tostring(noSound.error))
check(noSound.playing == false, "it claims to be playing with no speaker")

fake.readd(stored)

-- Only where there is a codec: in the emulator bringing the speaker back is not enough. On
-- CraftOS-PC this is the case that matters, and it runs.
if audioLib.decoder() then
    local cameBack = waitFor(function() return mosaic.musicStatus().playing == true end)
    check(cameBack, "attaching the speaker did not start the song by itself; state: "
        .. tostring(mosaic.musicStatus().error))
end

-- 502 from the relay: the reason is in the BODY, not in the event message. CC sends the failed
-- response as the fourth argument of http_failure.
fh.respond("/api/music", '{"error":"missing yt-dlp and ffmpeg on the computer that runs the relay"}', 502)
os.queueEvent("mosaic:music_cmd", "add", "anything")
-- Plain proc.step(): the emulator clock only moves when a timer fires.
for _ = 1, 80 do proc.step() if mosaic.musicStatus().error then break end end
local sErr = mosaic.musicStatus()
check(sErr.error == "missing yt-dlp and ffmpeg on the computer that runs the relay",
    "the reason for the 502 did not reach the screen: " .. tostring(sErr.error))
check(sErr.preparing == nil, "an error must clear the preparing state")

-- A failure without a body still says something.
fh.respond("/api/music", "", 503)
os.queueEvent("mosaic:music_cmd", "add", "another")
for _ = 1, 80 do proc.step() if (mosaic.musicStatus().error or ""):find("did not answer", 1, true) then break end end
check((mosaic.musicStatus().error or ""):find("relay did not answer", 1, true) ~= nil,
    "a failure without a body lost its message: " .. tostring(mosaic.musicStatus().error))

-- Remove from the queue and clean up.
os.queueEvent("mosaic:music_cmd", "remove", 1)
pump() pump()
check(#mosaic.musicStatus().queue == 0, "removing from the queue did not work")

-- With no relay set, the service must say so.
settings.set("mosaic.relay.url", "")
os.queueEvent("mosaic:music_cmd", "add", "any")
pump() pump()
check(mosaic.musicStatus().error ~= nil, "without a relay the service should complain")

proc.kill(md) pump()

-- HQ Speakers may drain the server queue while the client is still playing.
do
    local oldEpoch, oldDecoder = os.epoch, audioLib.decoder
    local now = 0
    os.epoch = function(zone)
        if zone == "utc" then return now * 1000 end
        return oldEpoch(zone)
    end
    if not oldDecoder() then
        audioLib.decoder = function()
            return function(chunk)
                local pcm = {}
                for i = 1, #chunk * 8 do pcm[i] = 0 end
                return pcm
            end
        end
    end

    local before, stopped = spk.samples, spk.halted
    local speakerBusy, paused = false, false
    spk.speakerQueueSize = function() return 0 end
    spk.speakerIsPlaying = function() return speakerBusy end
    spk.speakerElapsedSamples = function() return spk.samples - before end
    spk.speakerPause = function() paused = true end
    spk.speakerResume = function() paused = false end

    local chunk = string.rep("\170", audioLib.CHUNK)
    local tail = string.rep("\170", 3000)
    local samples = (2 * #chunk + #tail) * 8
    local duration = samples / audioLib.RATE
    settings.set("mosaic.relay.url", "ws://1.2.3.4:8765/ws/computer")
    fh.respond("/api/music", '{"id":"abc0000000000002","duration":1,"bytes":35768,"chunks":3}')
    fh.respond("/api/audio/abc0000000000002/", function(url)
        return url:sub(-2) == "/3" and tail or chunk
    end)
    md = proc.daemon("musicd", "/os/net/musicd.lua")
    pump()
    os.queueEvent("mosaic:music_cmd", "add", "playback test")
    check(waitFor(function() return spk.samples - before >= 2 * audioLib.MAX_SAMPLES end, 40),
        "the player did not fill the playback buffer")
    pump() pump()
    local music = mosaic.musicStatus()
    check(music.track and music.track.duration == duration, "duration must come from the DFPWM bytes")
    check(spk.samples - before == 2 * audioLib.MAX_SAMPLES, "the player queued too much audio")
    check(music.seconds < 0.001, "the bar ran ahead while queueing audio")

    now = 3
    os.queueEvent("speaker_audio_empty", "speaker_0")
    pump()
    music = mosaic.musicStatus()
    check(spk.samples - before == samples, "the last chunk did not reach the speaker")
    check(music.playing and math.abs(music.seconds - 3) < 0.001 and spk.halted == stopped,
        "an empty server queue moved the bar ahead or cut the ending")

    os.queueEvent("mosaic:music_cmd", "pause")
    pump()
    now = 13
    music = mosaic.musicStatus()
    check(paused and not music.playing and math.abs(music.seconds - 3) < 0.001,
        "an HQ Speakers pause must freeze the bar and keep the buffer")
    os.queueEvent("mosaic:music_cmd", "play")
    pump()
    check(not paused and mosaic.musicStatus().playing, "playback did not resume the buffer after the pause")

    now = 10 + duration + 0.1
    speakerBusy = true
    os.queueEvent("speaker_audio_empty", "speaker_0")
    pump()
    check(mosaic.musicStatus().playing, "the track ended with the speaker still busy")
    speakerBusy = false
    os.queueEvent("speaker_audio_empty", "speaker_0")
    pump()
    check(not mosaic.musicStatus().playing and spk.halted == stopped,
        "a natural end must finish the track without calling speaker.stop")

    proc.kill(md) pump()
    spk.speakerQueueSize, spk.speakerIsPlaying, spk.speakerElapsedSamples = nil, nil, nil
    spk.speakerPause, spk.speakerResume = nil, nil
    os.epoch, audioLib.decoder = oldEpoch, oldDecoder
end

-- 23. Programs that start with the computer: an error brings them back, closing them does not.
do
    fsx.write("/apps/reactor.lua", "-- @name Reactor\nwhile true do local ev = os.pullEvent()\n"
        .. "if ev == 'leak' then error('coolant leak', 0) elseif ev == 'done' then return end end\n")
    fsx.write("/service.lua", "os.pullEvent('leak') error('no signal', 0)")
    -- The wait is caught and fired by hand: nobody waits 5 s here.
    local realTimer, waiting = os.startTimer, {}
    os.startTimer = function(s)
        local id = realTimer(s)
        if s >= 5 then waiting[#waiting + 1] = { id = id, s = s } end
        return id
    end
    local function wake()
        for _, w in ipairs(waiting) do os.queueEvent("timer", w.id) end
        waiting = {}
        pump()
    end
    local function running(path)
        local found
        for _, p in ipairs(proc.list()) do if p.path == path then found = p end end
        return found
    end
    local function fire(ev) os.queueEvent(ev) pump() end
    local R = "/apps/reactor.lua"
    local app = registry.byId("user:reactor")

    registry.open(app) pump()
    fire("leak")
    check(running(R) and running(R).failed and screen():find("coolant leak", 1, true) ~= nil,
        "a common program must hold the window with the error")
    proc.terminate(running(R)) pump()
    check(#waiting == 0, "a common program must not come back")

    registry.setStartup(app, true)
    check(registry.startsUp(app) and #settings.get("mosaic.autostart") == 1, "the choice was not saved")
    registry.startAll() pump()
    check(running(R) ~= nil and running(R).title == "Reactor", "it did not open with the computer")
    local other = proc.launch("/hello.lua", {}, { title = "Typing" }) pump()
    fire("leak")
    check(not running(R) and #waiting == 1 and waiting[1].s == 5, "the crash did not schedule the return")
    check((fsx.read("/os/var/log/crash.log") or ""):find("Reactor: coolant leak", 1, true) ~= nil,
        "the reason of the crash is not in the log")
    wake()
    check(running(R) ~= nil, "it did not come back after the crash")
    check(proc.focus == other, "coming back stole the keyboard from the window in use")
    fire("leak")
    check(waiting[1] and waiting[1].s == 10, "falling again soon must wait longer")
    local byHand = registry.open(app) pump()
    wake()
    local copies = 0
    for _, p in ipairs(proc.list()) do if p.path == R then copies = copies + 1 end end
    check(copies == 1 and running(R).id == byHand, "it opened twice")

    proc.terminate(running(R)) pump()
    check(not running(R) and #waiting == 0, "closing it must be final")
    registry.open(app) pump() fire("done")
    check(not running(R) and #waiting == 0, "a program that ended on its own must not come back")
    registry.open(app) pump() fire("leak")
    registry.setStartup(app, false)
    wake()
    check(not running(R), "unticking it must stop the returns")
    proc.kill(other) pump()

    proc.daemon("service", "/service.lua") pump()
    fire("leak")
    check(not running("/service.lua") and #waiting == 1, "a service that crashed was not scheduled")
    check((fsx.read("/os/var/log/crash.log") or ""):find("service: no signal", 1, true) ~= nil,
        "the crash of a service left no trace")
    wake()
    check(running("/service.lua") ~= nil, "the service did not come back")
    proc.kill(running("/service.lua")) pump()
    os.startTimer = realTimer

    -- The list in Settings: one click ticks it.
    local st = proc.launch("/os/apps/settings.lua", {}, { title = "Settings", x = 1, y = 1, w = wm.W, h = wm.H - 2 })
    pump()
    os.queueEvent("mouse_click", 1, 3, 3) os.queueEvent("mouse_up", 1, 3, 3) pump()
    check(screen():find("[ ] Reactor", 1, true) ~= nil, "Settings does not list the program")
    os.queueEvent("mouse_click", 1, 14, 6) os.queueEvent("mouse_up", 1, 14, 6) pump()
    check(registry.startsUp(app) and screen():find("[x] Reactor", 1, true) ~= nil, "the click did not tick it")
    check(screen():find("Opens with the PC", 1, true) ~= nil, "clicking the list scrolled its explanation away")
    proc.kill(st) pump()

    registry.seed()
    fs.delete(R)
    registry.seed()
    check(not registry.startsUp(app), "a removed program stayed in the startup list")
    fs.delete("/service.lua")

    -- startup.lua: what it does when Mosaic stops with nobody near.
    local function startup(ran, event)
        local env = setmetatable({ print = function() end, printError = function() end, sleep = function() end,
            shell = { run = function() return ran end },
            os = setmetatable({ startTimer = function() return 7 end,
                pullEventRaw = function() return event, 7 end,
                reboot = function() error("rebooted", 0) end }, { __index = os }) }, { __index = _G })
        return select(2, pcall(load(fsx.read("/startup.lua"), "=startup", "t", env)))
    end
    check(startup(false, "timer") == "rebooted", "after a kernel error the computer must restart by itself")
    check(startup(false, "key") == nil, "a key must leave the person in the shell")
    check(startup(true, "timer") == nil, "leaving to the shell on purpose must not restart")
end

-- Result
term.redirect(term.native())
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
print(string.format("Kernel self-check: %d ok, %d failures", passed, #failures))
for _, f in ipairs(failures) do printError(" - " .. f) end
if firstFailScreen and host then
    host.print("--- screen at the first failure ---")
    host.print(firstFailScreen)
end
os.shutdown(#failures == 0 and 0 or 1)
