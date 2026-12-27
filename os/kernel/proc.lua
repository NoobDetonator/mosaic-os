-- Process scheduler (cooperative coroutines) + event routing + the global `mosaic` API.
local wm = require("kernel.wm")
local theme = require("kernel.theme")

local proc = {}
local procs, byId = {}, {}      -- procs = z-order (1 = back)
local nextId = 1
local dirty = true
local mouseOwner, drag
local lastTitle                 -- last click on a title bar, for the double click
local clockTimer
local held = {}                 -- held keys (for Alt+Tab)
local exiting = false
proc.current = nil
proc.focus = nil

local SHELL = "/rom/programs/shell.lua"
local RUNNER = "/os/kernel/runner.lua"

local function pack(...) return { n = select("#", ...), ... } end

-- System sound. Loaded late and always inside pcall: a computer with no speaker is the normal case,
-- and no noise is worth bringing the compositor down. `false` means "tried, not there", so the
-- require is not repeated for every window.
local audio
local function sfx(name)
    if audio == nil then
        local ok, mod = pcall(require, "lib.audio")
        audio = ok and mod or false
    end
    if audio then pcall(audio.sfx, name) end
end

local function safeLog(name, msg)
    local h
    pcall(function()
        local path = "/os/var/log/" .. name .. ".log"
        if not fs.exists("/os/var/log") then fs.makeDir("/os/var/log") end
        if fs.exists(path) and fs.getSize(path) > 16384 then
            if fs.exists(path .. ".old") then fs.delete(path .. ".old") end
            fs.move(path, path .. ".old")
        end
        h = fs.open(path, "a")
        if h then h.writeLine(os.date() .. " " .. tostring(msg)) end
    end)
    if h then pcall(h.close) end
end
local function log(msg) safeLog("kernel", msg) end
proc.log = log

-- ---------------------------------------------------------------- focus / z-order
function proc.raise(p)
    if p.bottom then return end
    for i, q in ipairs(procs) do
        if q == p then table.remove(procs, i) break end
    end
    table.insert(procs, p)
    dirty = true
end

function proc.setFocus(p)
    if proc.focus == p then return end
    local old = proc.focus
    proc.focus = p
    if p then p.minimized = false end
    if old and old.popup and not old.dead then proc.kill(old) end
    dirty = true
end

local function refocus()
    for i = #procs, 1, -1 do
        local p = procs[i]
        if p.win and not p.minimized and not p.hidden then proc.setFocus(p) return end
    end
    proc.setFocus(nil)
end

-- ---------------------------------------------------------------- keep running
-- spec.keep (true, or a function that answers at that moment) marks what must not stay down: the
-- desktop, the services and the programs that start with the computer. Stopped by an ERROR, it opens
-- again by itself. Closed by the person, or finished on its own, it stays closed.
local revive = {}               -- timer id -> dead process

function proc.kept(p)
    local keep = p.spec.keep
    if type(keep) == "function" then return keep() end
    return keep or false
end

local function comeBack(p)
    local spec = p.spec
    -- Falling again soon after opening makes it wait twice as long, up to a minute: a program that
    -- cannot run right now must not take over the screen.
    local soon = os.epoch("utc") - p.born < 60000
    spec.wait = soon and spec.wait and math.min(60, spec.wait * 2) or 5
    safeLog("crash", tostring(p.title) .. ": " .. tostring(p.lastError))
    wm.toast(tostring(p.title) .. " crashed, back in " .. spec.wait .. " s", 5)
    if not p.hidden and not p.silent then sfx("error") end
    p.silent = true
    if p.win and not p.bottom then
        spec.x, spec.y, spec.w, spec.h = p.x, p.y, p.w, p.h
        spec.minimized, spec.maximized = p.minimized, p.maximized
    end
    revive[os.startTimer(spec.wait)] = p
end

local function reopen(p)
    if not proc.kept(p) or (p.path and not fs.exists(p.path)) then return end
    -- The person did not wait and opened it by hand.
    for _, q in ipairs(procs) do if p.path and q.path == p.path then return end end
    local before = proc.focus
    p.spec.silent = true
    local q = proc.spawn(p.spec)
    p.spec.silent, q.silent = nil, nil
    if p.wall then proc.toMonitor(q, p.wall) end
    -- Whoever is typing in another window goes on typing there.
    if before and not before.dead and not q.dead then proc.raise(before) proc.setFocus(before) end
end

-- ---------------------------------------------------------------- life cycle
function proc.exit(p)
    if p.dead then return end
    p.dead = true
    if p.monitor then p.wall = p.monitor.name proc.toScreen(p) end
    if p.failed and proc.kept(p) then comeBack(p) end
    for i, q in ipairs(procs) do
        if q == p then table.remove(procs, i) break end
    end
    byId[p.id] = nil
    if p.onExit then pcall(p.onExit, p) end
    if not p.hidden and not p.popup and not p.silent then sfx("close") end
    os.queueEvent("proc_exit", p.id)
    if proc.focus == p then proc.focus = nil refocus() end
    dirty = true
end

proc.kill = proc.exit

-- Closing closes on the first click. The program gets `terminate` to tidy up, and whoever survives
-- it dies here: in a Terminal, `terminate` only stops the inner program, and the window stayed open
-- showing "Terminated".
function proc.terminate(p)
    if p.noclose then return end
    if p ~= proc.current then proc.resume(p, "terminate") end
    proc.kill(p)
end

function proc.crash(p, err)
    local tb = tostring(err)
    if debug and debug.traceback then tb = debug.traceback(p.co, tostring(err)) or tb end
    log("CRASH [" .. p.id .. " " .. tostring(p.title) .. "] " .. tb)
    safeLog("crash", tostring(p.title) .. "\n" .. tb)
    -- A single sound. Without `silent` there would be three: the crashed process closing, the
    -- error, and the error window opening.
    if proc.kept(p) then p.failed, p.lastError = true, err proc.exit(p) return end
    p.silent = true
    sfx("error")
    proc.exit(p)
    if p.hidden then
        wm.toast("Service " .. tostring(p.title) .. " crashed: " .. tostring(err):sub(1, 40), 6)
        return
    end
    proc.spawn {
        title = "Error: " .. tostring(p.title),
        silent = true,
        w = math.min(wm.W - 2, 46), h = 8,
        fn = function()
            mosaic.ui.msgbox(tostring(err), "The program closed with an error")
        end,
    }
end

-- Resume with event filter, term.redirect capture and error isolation.
function proc.resume(p, ...)
    if p.dead then return end
    local ev = (...)
    if p.filter ~= nil and p.filter ~= ev and ev ~= "terminate" then return end
    local prevCur = proc.current
    proc.current = p
    local prevTerm = term.redirect(p.term)
    -- The person asked to close it: dying of "Terminated" is not an error, so neither the runner
    -- holds the window nor the kernel opens an error window on top.
    local closing, hold = ev == "terminate", p.holdOnError
    if closing then p.holdOnError = false end
    local ok, res = coroutine.resume(p.co, ...)
    p.holdOnError = hold
    p.term = term.redirect(prevTerm)
    proc.current = prevCur
    if not ok and not (closing and res == "Terminated") then
        proc.crash(p, res)
    elseif not ok or coroutine.status(p.co) == "dead" then
        if closing then p.failed = nil end
        proc.exit(p)
    else
        p.filter = res
    end
end

-- ---------------------------------------------------------------- multishell compat
function proc.makeMultishell(p)
    local ms = {}
    function ms.launch(env, path, ...)
        local q = proc.spawn { env = env, runPath = path, args = pack(...), title = (fs.getName(path):gsub("%.lua$", "")) }
        return q.id
    end
    function ms.getCurrent() return proc.current and proc.current.id or p.id end
    function ms.getFocus() return proc.focus and proc.focus.id or nil end
    function ms.setFocus(id)
        local q = byId[id]
        if not q or q.hidden then return false end
        proc.raise(q) proc.setFocus(q)
        return true
    end
    function ms.getTitle(id) local q = byId[id] return q and q.title or nil end
    function ms.setTitle(id, title)
        local q = byId[id]
        if q and not q.titleLocked then q.title = tostring(title) dirty = true end
    end
    function ms.getCount()
        local n = 0
        for _, q in ipairs(procs) do if not q.hidden then n = n + 1 end end
        return n
    end
    return ms
end

-- A new frame only when some program wrote to its window. Every forwarded event (a service timer,
-- say) used to recompose the whole screen with nothing changed.
local DRAWS = { "write", "blit", "clear", "clearLine", "scroll", "setCursorPos", "setCursorBlink" }
local function watchDraws(win)
    for _, name in ipairs(DRAWS) do
        local fn = win[name]
        win[name] = function(...) dirty = true return fn(...) end
    end
end

-- ---------------------------------------------------------------- spawn
-- spec: { title, fn | runPath, args, env, x, y, w, h, hidden, minimized, maximized, chrome, bottom,
--         noclose, popup, term, daemon, holdOnError, titleLocked, onExit, bg, fg, keep, path }
function proc.spawn(spec)
    local p = {
        id = nextId, title = spec.title or "app", args = spec.args or {},
        hidden = spec.hidden, chrome = spec.chrome ~= false, bottom = spec.bottom,
        minimized = spec.minimized, noclose = spec.noclose, popup = spec.popup,
        daemon = spec.daemon, holdOnError = spec.holdOnError, silent = spec.silent,
        titleLocked = spec.titleLocked or spec.title ~= nil,
        onExit = spec.onExit, filter = nil,
        spec = spec, path = spec.path, born = os.epoch("utc"),
    }
    nextId = nextId + 1
    p.env = spec.env or setmetatable({}, { __index = _G })
    p.env.multishell = proc.makeMultishell(p)
    if not p.hidden then
        wm.defaultGeometry(p, spec, procs)
        p.win = window.create(wm.canvas, p.x, wm.clientTop(p), p.w, p.h, false)
        watchDraws(p.win)
        p.win.setBackgroundColor(spec.bg or theme.clientBg)
        p.win.setTextColor(spec.fg or theme.clientFg)
        p.win.clear()
        p.win.setCursorPos(1, 1)
    end
    p.term = spec.term or p.win or wm.nullTerm
    local args = p.args
    p.co = coroutine.create(function()
        if spec.fn then return spec.fn(table.unpack(args, 1, args.n or #args)) end
        return os.run(p.env, spec.runPath, table.unpack(args, 1, args.n or #args))
    end)
    if p.bottom then table.insert(procs, 1, p) else table.insert(procs, p) end
    byId[p.id] = p
    if not p.hidden and not p.popup and not p.bottom and not spec.silent then sfx("open") end
    if not p.hidden and not p.minimized then proc.setFocus(p) end
    proc.resume(p)
    return p
end

-- Runs a program (file) inside the ROM shell, in a new window.
function proc.launch(path, args, spec)
    spec = spec or {}
    args = args or {}
    spec.runPath = SHELL
    spec.path = path
    spec.args = pack(RUNNER, path, table.unpack(args, 1, args.n or #args))
    spec.title = spec.title or (fs.getName(path):gsub("%.lua$", ""))
    if spec.holdOnError == nil then spec.holdOnError = true end
    return proc.spawn(spec)
end

-- Interactive shell in a window.
function proc.launchShell(spec)
    spec = spec or {}
    spec.runPath = SHELL
    spec.args = pack()
    -- The ROM shell only runs /rom/startup.lua when it has no parent shell: we pass the boot one.
    spec.env = spec.env or setmetatable({ shell = proc.parentShell }, { __index = _G })
    spec.title = spec.title or "Terminal"
    return proc.spawn(spec)
end

-- Runs a command line ("edit /home/x.lua") in the ROM shell and exits when it ends.
function proc.runCommand(cmd, spec)
    spec = spec or {}
    local words = {}
    for word in tostring(cmd):gmatch("%S+") do words[#words + 1] = word end
    spec.runPath = SHELL
    spec.args = pack(table.unpack(words))
    spec.env = spec.env or setmetatable({ shell = proc.parentShell }, { __index = _G })
    spec.title = spec.title or words[1] or "cmd"
    return proc.spawn(spec)
end

-- Background service (no window).
function proc.daemon(name, path, args)
    return proc.launch(path, args, { title = name, hidden = true, daemon = true, keep = true })
end

function proc.list() return procs end
function proc.get(id) return byId[id] end
function proc.markDirty() dirty = true end

-- ---------------------------------------------------------------- routing
local function broadcast(ev)
    local snap = {}
    for i = #procs, 1, -1 do snap[#snap + 1] = procs[i] end
    for _, p in ipairs(snap) do
        if not p.dead then proc.resume(p, table.unpack(ev, 1, ev.n)) end
    end
end

local function cycleFocus()
    local vis = {}
    for _, p in ipairs(procs) do
        if p.win and not p.hidden and not p.bottom and not p.popup then vis[#vis + 1] = p end
    end
    if #vis == 0 then return end
    -- vis is in z-order; if the top one already has focus, go to the one furthest back
    local target = vis[#vis]
    if target == proc.focus then target = vis[1] end
    proc.raise(target) proc.setFocus(target)
end

-- Keyboard pointer. While on, the kernel SWALLOWS arrows/Enter/Esc: if apps saw those keys too, the
-- list would scroll along with the pointer. The click goes out as a real mouse_click in the event
-- queue, so it takes the same path as the mouse and no app changes.
local function pointerKey(name, code, isHeld)
    local p = wm.pointer
    local step = isHeld and 3 or 1        -- a held key moves faster
    if name == "key" then
        if code == keys.left then p.x = math.max(1, p.x - step)
        elseif code == keys.right then p.x = math.min(wm.W, p.x + step)
        elseif code == keys.up then p.y = math.max(1, p.y - step)
        elseif code == keys.down then p.y = math.min(wm.H, p.y + step)
        elseif code == keys.enter or code == keys.numPadEnter or code == keys.space then
            -- isHeld must block this: otherwise key repeat fires a click per tick.
            if not isHeld then
                local button = (held[keys.leftShift] or held[keys.rightShift]) and 2 or 1
                os.queueEvent("mouse_click", button, p.x, p.y)
            end
        elseif code == keys.escape then
            p.on = false
        else
            return false
        end
        return true
    elseif name == "key_up" and (code == keys.enter or code == keys.numPadEnter or code == keys.space) then
        -- Without the mouse_up, mouseOwner gets stuck and every later event goes to the wrong
        -- target.
        local button = (held[keys.leftShift] or held[keys.rightShift]) and 2 or 1
        os.queueEvent("mouse_up", button, p.x, p.y)
        return true
    end
    return false
end

-- ---------------------------------------------------------------- wall screens
-- An app "on the wall" is an app whose TERMINAL is the monitor instead of its desktop window. It
-- does not go through the compositor: a monitor has no z-order, taskbar or overlapping windows.
-- CC's `monitor_touch` only gives a right click, with no drag and no release, so managing windows
-- on a wall would be lame anyway.
--
-- It works because `p.term` can be any terminal, and `Form:draw` redoes the layout by itself when
-- the terminal changes size. Sending an app to the wall means swapping its terminal.

-- Short monitor label, to fit the taskbar button: "monitor_3" becomes "3", and a monitor attached
-- to a side becomes "top".
local function monLabel(name)
    return name:match("_(%d+)$") or name:sub(1, 3)
end

function proc.monitors() return require("lib.hal").monitors() end

-- Returns the process using this monitor, if any.
function proc.onMonitor(name)
    for _, p in ipairs(procs) do
        if p.monitor and p.monitor.name == name then return p end
    end
end

-- Sends the app to the monitor. Returns true, or false + reason.
function proc.toMonitor(p, name)
    if not p or p.dead or p.bottom or p.hidden then return false, "this program cannot go" end
    local target
    for _, m in ipairs(proc.monitors()) do if m.name == name then target = m end end
    if not target then return false, "monitor not found" end

    local busy = proc.onMonitor(name)
    if busy and busy ~= p then proc.toScreen(busy) end
    if p.monitor then proc.toScreen(p) end

    -- Everything in pcall: in the game someone breaks the block with the computer on.
    local ok = pcall(function()
        -- A monitor has its OWN palette: without this the app shows the wrong colours on the wall.
        local palette = require("kernel.palette")
        palette.apply(target.p)
        target.scale = require("lib.hal").fitMonitor(target.p, 26, 8, 56)
        -- The scale changes the size in characters, so what hal.monitors() measured is already old.
        target.w, target.h = target.p.getSize()
        target.p.setBackgroundColor(theme.appBg)
        target.p.setTextColor(theme.appFg)
        target.p.clear()
        target.p.setCursorPos(1, 1)
    end)
    if not ok then return false, "the monitor did not answer" end

    target.label = monLabel(name)
    p.monitor = target
    p.term = target.p
    -- term_resize so the app redoes its layout at the wall's size. An app waiting for an event
    -- would otherwise never draw.
    proc.resume(p, "term_resize")
    dirty = true
    return true
end

-- Brings the app back to the desktop.
function proc.toScreen(p)
    if not p or not p.monitor then return false end
    local mon = p.monitor
    p.monitor = nil
    p.term = p.win or wm.nullTerm
    pcall(function()
        local palette = require("kernel.palette")
        -- restore uses nativePaletteColour, from 1.81 and missing in the emulator: when it cannot
        -- do it, give the stock colours back slot by slot.
        if not palette.restore(mon.p) then
            palette.restoreSlots(mon.p, palette.ccDefaults)
        end
        mon.p.setBackgroundColor(colors.black)
        mon.p.setTextColor(colors.white)
        mon.p.clear()
        mon.p.setCursorPos(1, 1)
    end)
    if not p.dead then proc.resume(p, "term_resize") end
    dirty = true
    return true
end

-- Window menu: right-click on the taskbar button.
--
-- The title bar cannot be the trigger because the right button there already resizes.
--
-- The menu is modal (ui.dialog runs its own event loop), so it must live inside a process. It does
-- not call proc.toMonitor directly: it sends an event and the main loop handles it. Calling the
-- scheduler from inside a coroutine it is running would be reentrancy.
function proc.windowMenu(p, x)
    if not p or p.dead then return end
    local items, actions = {}, {}
    for _, m in ipairs(proc.monitors()) do
        if not (p.monitor and p.monitor.name == m.name) then
            items[#items + 1] = { text = "To " .. monLabel(m.name) .. " (" .. m.w .. "x" .. m.h .. ")" }
            actions[#actions + 1] = { "monitor", m.name }
        end
    end
    if p.monitor then
        items[#items + 1] = { text = "Bring back" }
        actions[#actions + 1] = { "screen" }
    end
    if #items == 0 then
        items[1] = { text = "No monitor", disabled = true }
        actions[1] = { "nothing" }
    end

    local w = 12
    for _, it in ipairs(items) do w = math.max(w, #it.text + 2) end
    w = math.min(w, wm.W)
    local h = math.min(#items, wm.H - 2)
    local id = p.id
    proc.spawn {
        title = "Window", chrome = false, popup = true, holdOnError = false,
        x = math.max(1, math.min(x or 1, wm.W - w + 1)), y = math.max(1, wm.H - h),
        w = w, h = h, bg = theme.appBg, fg = theme.appFg,
        fn = function()
            local idx = mosaic.ui.menu(items, 1, 1, w)
            local a = idx and actions[idx]
            if a and a[1] ~= "nothing" then os.queueEvent("mosaic:window_menu", id, a[1], a[2]) end
        end,
    }
end

function proc.togglePointer()
    local p = wm.pointer
    p.on = not p.on
    if p.on then
        p.x, p.y = math.floor(wm.W / 2), math.floor(wm.H / 2)
        wm.toast("Keyboard pointer: arrows move, Enter clicks, Esc leaves", 5)
    end
    dirty = true
end

local function handleMouse(name, btn, x, y)
    if drag then
        if name == "mouse_drag" then
            wm.dragTo(drag, x, y)
        elseif name == "mouse_up" then
            if drag.resize then proc.resume(drag.p, "term_resize") end
            drag = nil
        end
        return
    end
    if mouseOwner and name ~= "mouse_click" and name ~= "mouse_scroll" then
        if not mouseOwner.dead then
            proc.resume(mouseOwner, name, btn, x - mouseOwner.x + 1, y - wm.clientTop(mouseOwner) + 1)
        end
        if name == "mouse_up" then mouseOwner = nil end
        return
    end
    local h = wm.hitTest(procs, x, y)
    -- A click on a window raises and focuses it; taskbar clicks are handled below (they toggle
    -- minimise).
    if h.p and name == "mouse_click" and h.kind ~= "taskbar" then proc.raise(h.p) proc.setFocus(h.p) end
    if h.kind == "client" then
        if name == "mouse_click" then mouseOwner = h.p end
        proc.resume(h.p, name, btn, h.lx, h.ly)
    elseif name == "mouse_click" then
        if h.kind == "title" then
            if btn == 1 then
                local now = os.clock()
                if lastTitle and lastTitle.p == h.p and now - lastTitle.at < 0.5 and not wm.tiny then
                    lastTitle = nil
                    wm.toggleMax(h.p)
                    proc.resume(h.p, "term_resize")
                    return
                end
                lastTitle = { p = h.p, at = now }
                drag = { p = h.p, ox = x - h.p.x, oy = y - h.p.y }
            elseif btn == 2 then
                drag = { p = h.p, resize = true, x0 = x, y0 = y, w0 = h.p.w, h0 = h.p.h }
            end
        elseif h.kind == "close" then
            proc.terminate(h.p)
        elseif h.kind == "min" then
            h.p.minimized = true
            refocus()
        elseif h.kind == "max" then
            wm.toggleMax(h.p)
            proc.resume(h.p, "term_resize")
        elseif h.kind == "start" then
            proc.toggleStartMenu()
        elseif h.kind == "more" then
            proc.launch("/os/apps/taskman.lua", {}, { title = "Tasks" })
        elseif h.kind == "taskbar" and h.p then
            if btn == 2 then
                proc.windowMenu(h.p, h.p and x or 1)
            elseif h.p == proc.focus and not h.p.minimized then
                h.p.minimized = true refocus()
            else
                proc.raise(h.p) proc.setFocus(h.p)
            end
        elseif h.kind == "desktop" then
            for _, p in ipairs(procs) do if p.bottom then proc.setFocus(p) break end end
        end
    end
end

function proc.toggleStartMenu()
    if proc.startMenu and not proc.startMenu.dead then
        proc.kill(proc.startMenu)
        proc.startMenu = nil
        return
    end
    local h = math.max(4, wm.H - 2)
    local w = math.min(wm.W, 24)
    proc.startMenu = proc.launch("/os/apps/launcher.lua", {}, {
        title = "Start", chrome = false, popup = true, x = 1, y = wm.H - h, w = w, h = h,
        holdOnError = false, bg = theme.appBg, fg = theme.appFg,
    })
end

-- One kernel step: renders if needed, waits for an event and routes it.
function proc.step()
    if dirty or wm.hasToasts() then wm.render(procs, proc.focus) dirty = false end
    local ev = pack(os.pullEventRaw())
    local name = ev[1]
    if name == "timer" and ev[2] == clockTimer then
        clockTimer = os.startTimer(1)
        if wm.clockChanged() then dirty = true end
    elseif name == "timer" and revive[ev[2]] then
        local p = revive[ev[2]]
        revive[ev[2]] = nil
        reopen(p)
    elseif name == "term_resize" then
        if wm.resize() then
            for _, p in ipairs(procs) do
                if p.win then
                    if p.bottom then p.w, p.h = wm.W, wm.H - 1 end
                    if p.maximized then p.w, p.h = wm.W, wm.H - 1 - (p.chrome and 1 or 0) end
                    wm.apply(p)
                end
            end
            dirty = true
        end
        broadcast(ev)
    elseif name == "key" or name == "key_up" then
        -- A key event without a code exists (CraftOS-PC sends one when it gains focus) and must not
        -- bring the kernel down.
        if ev[2] ~= nil then held[ev[2]] = (name == "key") or nil end
        local alt = held[keys.leftAlt] or held[keys.rightAlt]
        local ctrl = held[keys.leftCtrl] or held[keys.rightCtrl]
        -- System shortcuts. Ctrl+T, Ctrl+R and Ctrl+S are left out on purpose: CC itself intercepts
        -- them when held, and restarts or shuts down the computer.
        if name == "key" and alt and ev[2] == keys.m then
            proc.togglePointer()
        elseif wm.pointer.on and pointerKey(name, ev[2], ev[3]) then
            dirty = true
        elseif name == "key" and alt and ev[2] == keys.tab then
            cycleFocus()
        elseif name == "key" and ctrl and ev[2] == keys.escape then
            proc.toggleStartMenu()
        elseif name == "key" and alt and ev[2] == keys.f4 then
            if proc.focus then proc.terminate(proc.focus) end
        elseif proc.focus then
            proc.resume(proc.focus, table.unpack(ev, 1, ev.n))
        end
    elseif name == "char" or name == "paste" or name == "terminate" or name == "file_transfer" then
        if proc.focus then proc.resume(proc.focus, table.unpack(ev, 1, ev.n)) end
    elseif name == "mouse_click" or name == "mouse_up" or name == "mouse_drag" or name == "mouse_scroll" then
        handleMouse(name, ev[2], ev[3], ev[4])
        dirty = true
    elseif name == "mosaic:window_menu" then
        local target = byId[ev[2]]
        if target then
            if ev[3] == "monitor" then
                local ok, err = proc.toMonitor(target, ev[4])
                if not ok then wm.toast(err or "it did not work", 4) end
            elseif ev[3] == "screen" then
                proc.toScreen(target)
            end
        end
    elseif name == "monitor_touch" then
        -- A touch on the wall becomes a click in that monitor's app. The coordinate is the same:
        -- the app takes the whole screen.
        --
        -- The KEYBOARD focus does not change, on purpose. Whoever touches the wall may be typing in
        -- another window on the computer.
        local target = proc.onMonitor(ev[2])
        if target then proc.resume(target, "mouse_click", 1, ev[3], ev[4]) end
    elseif name == "monitor_resize" then
        local target = proc.onMonitor(ev[2])
        if target and target.monitor then
            local ok, w, h = pcall(function() return target.monitor.p.getSize() end)
            if ok then target.monitor.w, target.monitor.h = w, h end
            proc.resume(target, "term_resize")
        end
    elseif name == "peripheral_detach" then
        -- Someone broke the block with the computer on. The app goes back to the desktop instead of
        -- writing to a monitor that no longer exists.
        local target = proc.onMonitor(ev[2])
        if target then
            target.monitor = nil          -- cleared before toScreen: the monitor no longer answers
            target.term = target.win or wm.nullTerm
            if not target.dead then proc.resume(target, "term_resize") end
            wm.toast("The monitor is gone: " .. tostring(target.title) .. " is back on the screen", 5)
            dirty = true
        end
        broadcast(ev)
    else
        broadcast(ev)
    end
    return not exiting and #procs > 0
end

function proc.run()
    while proc.step() do end
end

function proc.init()
    clockTimer = os.startTimer(1)
end

-- ---------------------------------------------------------------- global `mosaic` API
local api = {}
proc.api = api
api.version = require("version")
api.theme = theme
api.wm = wm
api.proc = proc

function api.launch(path, ...) return proc.launch(path, pack(...)).id end
function api.launchWith(spec, path, ...) return proc.launch(path, pack(...), spec).id end
function api.shell() return proc.launchShell().id end
function api.spawn(spec) return proc.spawn(spec).id end
function api.current() return proc.current and proc.current.id end
function api.focused() return proc.focus and proc.focus.id end
function api.list()
    local out = {}
    for i = #procs, 1, -1 do
        local p = procs[i]
        out[#out + 1] = {
            id = p.id, title = p.title, hidden = p.hidden or false, minimized = p.minimized or false,
            focused = p == proc.focus, daemon = p.daemon or false, filter = p.filter,
            x = p.x, y = p.y, w = p.w, h = p.h,
        }
    end
    return out
end
function api.kill(id) local p = byId[id] if p then proc.kill(p) return true end return false end
function api.terminate(id) local p = byId[id] if p then proc.terminate(p) return true end return false end
function api.focus(id)
    local p = byId[id]
    if p and not p.hidden then proc.raise(p) proc.setFocus(p) return true end
    return false
end
function api.minimize(id)
    local p = byId[id or (proc.current and proc.current.id)]
    if p then p.minimized = true dirty = true if proc.focus == p then refocus() end return true end
    return false
end
function api.setTitle(id, t)
    local p = byId[id or (proc.current and proc.current.id)]
    if p then p.title = tostring(t) p.titleLocked = true dirty = true end
end
function api.holdOnError()
    local p = proc.current
    return p ~= nil and p.holdOnError == true and not proc.kept(p)
end
-- Which monitor this app is on, or nil if it is on the computer screen.
--
-- An app MUST know it went to a wall: there is no keyboard there, and `monitor_touch` is only a
-- right click. An interface that depends on arrows or shortcuts is dead there.
function api.onMonitor(id)
    local p = byId[id or (proc.current and proc.current.id)]
    return p and p.monitor and p.monitor.name or nil
end
function api.notify(text, secs) wm.toast(text, secs) dirty = true end
function api.screenshot() return wm.screenshot() end
function api.screenshotText() return wm.screenshotText() end
-- Size of the SCREEN, not of the window. term.getSize() inside an app returns its window, so
-- whoever needs the whole screen (the taskbar is on the last row, for example) had no way to know.
function api.screenSize() return wm.W, wm.H end
function api.redraw() dirty = true end
function api.daemon(name, path, ...) return proc.daemon(name, path, pack(...)).id end
function api.exitToShell() exiting = true end
function api.shutdown() os.shutdown() end
function api.reboot() os.reboot() end
function api.startMenu() proc.toggleStartMenu() end
function api.log(msg) log(msg) end
function api.require(name) return require(name) end   -- kernel/lib modules with a single cache
function api.lib(name) return require("lib." .. name) end
function api.emit(name, ...) os.queueEvent("mosaic:" .. name, ...) end
function api.isTiny() return wm.tiny end
function api.altHeld() return (held[keys.leftAlt] or held[keys.rightAlt]) and true or false end
-- CC sends `key` with the key code without saying which modifiers are held: whoever wants Ctrl+C
-- has to ask. (Ctrl+T, Ctrl+R and Ctrl+S belong to CC itself.)
function api.ctrlHeld() return (held[keys.leftCtrl] or held[keys.rightCtrl]) and true or false end
function api.pointer() return wm.pointer end
function api.togglePointer() proc.togglePointer() end

_G.mosaic = api

-- The ROM shell prints the error of a program and hands it to no one. Kept here so the crash log can
-- say why, even for a service with no window or an app on a wall.
local romPrintError = printError
function _G.printError(...)
    if proc.current then proc.current.lastError = tostring((...)) end
    return romPrintError(...)
end
return proc
