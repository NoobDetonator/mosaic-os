-- Window manager / compositor. Model: an invisible canvas the size of the screen; each app window
-- is a window (invisible, just a buffer) inside the canvas. On each frame we draw the title +
-- content of every window on the canvas (bottom->top), the taskbar, and then send the canvas to the
-- screen row by row, only what changed. Geometry of a process p: p.x, p.y (title row), p.w, p.h
-- (client rows). If p.chrome == false there is no title: the client starts at p.y.
local theme = require("kernel.theme")
local draw = require("kernel.draw")

local wm = {}
wm.W, wm.H = 0, 0
wm.slots = {}          -- taskbar: { {x1=, x2=, p=}, ... }
wm.toasts = {}         -- { {text=, expires=}, ... }
wm.last = {}           -- last frame sent to the screen, per row: { text, fg, bg }
-- Keyboard pointer. CC sends no mouse movement event (only click and drag), so a pointer that
-- follows the mouse is impossible. This one moves with the arrows and clicks with Enter.
wm.pointer = { on = false, x = 1, y = 1 }
wm.MIN_W, wm.MIN_H = 10, 3
wm.startLabel = " Start "

local root, canvas

local function clientTop(p) return p.chrome and p.y + 1 or p.y end
wm.clientTop = clientTop

function wm.init(rootTerm)
    root = rootTerm
    wm.root = root
    wm.W, wm.H = root.getSize()
    canvas = window.create(root, 1, 1, wm.W, wm.H, false)
    wm.canvas = canvas
    wm.last = {}
    wm.nullTerm = window.create(canvas, 1, 1, 1, 1, false)
    wm.tiny = wm.W < 40 or wm.H < 15 or pocket ~= nil
end

-- Area available for windows: rows 1 .. H-1 (H = taskbar).
function wm.workArea() return 1, 1, wm.W, wm.H - 1 end

function wm.clamp(p)
    if p.chrome == false and p.bottom then return end
    p.w = math.max(wm.MIN_W, math.min(p.w, wm.W))
    local maxH = wm.H - 1 - (p.chrome and 1 or 0)
    p.h = math.max(wm.MIN_H, math.min(p.h, maxH))
    local totalH = p.h + (p.chrome and 1 or 0)
    p.x = math.max(1, math.min(p.x, wm.W - p.w + 1))
    p.y = math.max(1, math.min(p.y, wm.H - totalH))
end

function wm.apply(p)
    if not p.win then return end
    wm.clamp(p)
    p.win.reposition(p.x, clientTop(p), p.w, p.h)
end

-- Climbs one step (2 columns, 1 row) until it finds one no open window is using: that way every
-- title bar stays in view. If all are taken, the least used one.
local function freeStep(p, procs)
    local bestX, bestY, bestN = 1, 1, math.huge
    local x, y = 2, 1
    while x + p.w - 1 <= wm.W and y + p.h + (p.chrome and 1 or 0) <= wm.H do
        local n = 0
        for _, q in ipairs(procs or {}) do
            if q.win and q.x == x and q.y == y and not q.minimized and not q.hidden then n = n + 1 end
        end
        if n < bestN then bestX, bestY, bestN = x, y, n end
        x, y = x + 2, y + 1
    end
    return bestX, bestY
end

function wm.defaultGeometry(p, spec, procs)
    if wm.tiny or spec.maximized then
        p.x, p.y, p.w, p.h = 1, 1, wm.W, wm.H - 1 - (p.chrome and 1 or 0)
        p.maximized = true
        return
    end
    -- 70% of the screen, with a floor: at 51x19 the 70% gave 35x11, where every house app wrapped
    -- its button bar and cut the footer.
    p.w = spec.w or math.max(math.floor(wm.W * 0.7), math.min(46, wm.W - 2))
    p.h = spec.h or math.max(math.floor((wm.H - 2) * 0.7), math.min(14, wm.H - 3))
    p.x, p.y = spec.x, spec.y
    if not (p.x and p.y) then p.x, p.y = freeStep(p, procs) end
    wm.clamp(p)
end

function wm.toggleMax(p)
    if p.chrome == false then return end
    if p.maximized then
        if p.saved then p.x, p.y, p.w, p.h = p.saved.x, p.saved.y, p.saved.w, p.saved.h end
        p.maximized = false
    else
        p.saved = { x = p.x, y = p.y, w = p.w, h = p.h }
        p.x, p.y, p.w, p.h = 1, 1, wm.W, wm.H - 2
        p.maximized = true
    end
    wm.apply(p)
end

function wm.resize()
    local nw, nh = root.getSize()
    if nw == wm.W and nh == wm.H then return false end
    wm.W, wm.H = nw, nh
    wm.tiny = nw < 40 or nh < 15 or pocket ~= nil
    wm.pointer.x, wm.pointer.y = math.min(wm.pointer.x, nw), math.min(wm.pointer.y, nh)
    canvas.reposition(1, 1, nw, nh)
    wm.last = {}       -- without this the screen keeps old rows after a resize
    return true
end

-- Hit test: returns {kind=, p=, lx=, ly=} kind: "start" | "taskbar" | "more" | "client" | "title" |
-- "min" | "max" | "close" | "desktop"
function wm.hitTest(procs, x, y)
    if y == wm.H then
        if x <= (wm.startW or #wm.startLabel) then return { kind = "start" } end
        for _, s in ipairs(wm.slots) do
            if x >= s.x1 and x <= s.x2 then return { kind = s.p and "taskbar" or "more", p = s.p } end
        end
        return { kind = "taskbar" }
    end
    for i = #procs, 1, -1 do
        local p = procs[i]
        if p.win and not p.minimized and not p.hidden and not p.monitor then
            local top = clientTop(p)
            if x >= p.x and x <= p.x + p.w - 1 then
                if p.chrome and y == p.y then
                    local col = x - p.x + 1
                    if col == p.w then return { kind = "close", p = p }
                    elseif col == p.w - 1 and not wm.tiny then return { kind = "max", p = p }
                    elseif col == p.w - 2 then return { kind = "min", p = p }
                    else return { kind = "title", p = p } end
                elseif y >= top and y <= top + p.h - 1 then
                    return { kind = "client", p = p, lx = x - p.x + 1, ly = y - top + 1 }
                end
            end
        end
    end
    return { kind = "desktop" }
end

-- Topmost window covering cell (x,y), or nil.
function wm.topAt(procs, x, y)
    for i = #procs, 1, -1 do
        local p = procs[i]
        if p.win and not p.minimized and not p.hidden and not p.monitor then
            local top = clientTop(p)
            local y1 = p.chrome and p.y or top
            if x >= p.x and x <= p.x + p.w - 1 and y >= y1 and y <= top + p.h - 1 then return p end
        end
    end
    return nil
end

-- drag = { p=, resize=bool, ox=, oy=, w0=, h0=, x0=, y0= }
function wm.dragTo(drag, x, y)
    local p = drag.p
    if wm.tiny or p.maximized then return end
    if drag.resize then
        p.w = drag.w0 + (x - drag.x0)
        p.h = drag.h0 + (y - drag.y0)
    else
        p.x = x - drag.ox
        p.y = y - drag.oy
    end
    wm.apply(p)
end

-- Quick notices (toasts) drawn above the taskbar.
function wm.toast(text, secs)
    table.insert(wm.toasts, { text = tostring(text), expires = os.clock() + (secs or 4) })
    if #wm.toasts > 3 then table.remove(wm.toasts, 1) end
end

local function pad(s, w)
    s = tostring(s)
    if #s > w then return s:sub(1, w) end
    return s .. string.rep(" ", w - #s)
end

local function drawTitle(c, p, focused)
    local bg = focused and theme.titleBg or theme.titleBgInactive
    local fg = focused and theme.titleFg or theme.titleFgInactive
    -- Last 3 columns: minimise, maximise/restore (triangles of the CC font), close. Each in its own
    -- colour: three letters in a row in the same gray looked like a word.
    local right = "_" .. (wm.tiny and " " or p.maximized and "\31" or "\30") .. "x"
    local titleW = math.max(0, p.w - #right - 1)
    local text = (" " .. pad(p.title or "", titleW) .. right):sub(1, p.w)

    local titlePart = #text - #right
    local fgs = string.rep(colors.toBlit(fg), titlePart) .. string.rep(colors.toBlit(theme.faceFg), 2) .. colors.toBlit(theme.errorFg)
    local bgs = string.rep(colors.toBlit(bg), titlePart) .. string.rep(colors.toBlit(theme.face), 2)
        .. colors.toBlit(theme.errorBg)
    fgs, bgs = fgs:sub(1, #text), bgs:sub(1, #text)
    c.setCursorPos(p.x, p.y)
    c.blit(text, fgs, bgs)
end

local function clockText()
    if settings.get("mosaic.clock", "real") == "game" then
        return textutils.formatTime(os.time(), true)
    end
    return os.date("%H:%M")
end
function wm.clockChanged() return clockText() ~= wm.clockShown end

function wm.drawTaskbar(procs, focus)
    local c = canvas
    c.setCursorPos(1, wm.H)
    c.setBackgroundColor(theme.taskbarBg)
    c.setTextColor(theme.taskbarFg)
    c.clearLine()

    -- Start button: always raised, as in Win95.
    local label = wm.tiny and " M " or wm.startLabel
    c.setCursorPos(1, wm.H)
    c.setBackgroundColor(theme.startBg)
    c.setTextColor(theme.startFg)
    c.write(label)
    draw.caps(c, 1, wm.H, #label, theme.startBg, true)
    wm.startW = #label

    local clock = clockText()
    wm.clockShown = clock
    local clockX = wm.W - #clock
    local x = #label + 2
    wm.slots = {}
    local visible = {}
    for _, p in ipairs(procs) do
        if p.win and not p.hidden and not p.bottom and not p.popup then table.insert(visible, p) end
    end
    if #visible > 0 then
        -- Opening order, not stacking order: otherwise the button would move on every click.
        table.sort(visible, function(a, b) return a.id < b.id end)
        local avail = clockX - 1 - x
        local slotW = math.max(4, math.min(14, math.floor(avail / #visible) - 1))
        -- What does not fit becomes a "+N" button, which opens Tasks.
        local fit = math.floor((avail + 1) / (slotW + 1))
        local extra = #visible > fit and #visible - fit + 1 or 0
        for i, p in ipairs(visible) do
            if i > #visible - extra then
                c.setCursorPos(x, wm.H)
                c.setBackgroundColor(theme.taskbarBg)
                c.setTextColor(theme.taskbarFg)
                c.write(pad(" +" .. extra, 4))
                table.insert(wm.slots, { x1 = x, x2 = x + 3 })
                x = x + 5
                break
            end
            -- Focused window = sunken button. The only way to show which one is active without
            -- hover, which CC does not have.
            local active = p == focus and not p.minimized
            c.setCursorPos(x, wm.H)
            c.setBackgroundColor(active and theme.taskbarActiveBg or theme.taskbarBg)
            c.setTextColor(active and theme.taskbarActiveFg or theme.taskbarFg)
            -- An app on the wall carries the monitor number in front: otherwise it leaves the
            -- screen and the button does not say where it went.
            local label = p.title or "?"
            if p.monitor then label = p.monitor.label .. ":" .. label end
            c.setCursorPos(x + 1, wm.H)
            c.write(pad(label, slotW - 2))
            draw.caps(c, x, wm.H, slotW, active and theme.taskbarActiveBg or theme.taskbarBg, not active)
            table.insert(wm.slots, { x1 = x, x2 = x + slotW - 1, p = p })
            x = x + slotW + 1
        end
    end
    if wm.pointer.on and clockX - 4 > x then
        -- The mode can never be invisible: it swallows the apps' arrows while it is on.
        c.setCursorPos(clockX - 4, wm.H)
        c.setBackgroundColor(theme.selBg)
        c.setTextColor(theme.selFg)
        c.write(" " .. wm.POINTER_CHAR .. " ")
    end
    c.setCursorPos(clockX, wm.H)
    c.setBackgroundColor(theme.taskbarBg)
    c.setTextColor(theme.taskbarFg)
    c.write(clock)
end

local function drawToasts()
    local now = os.clock()
    local i = 1
    while i <= #wm.toasts do
        if wm.toasts[i].expires < now then table.remove(wm.toasts, i) else i = i + 1 end
    end
    local y = wm.H - 1
    for k = #wm.toasts, 1, -1 do
        local t = wm.toasts[k]
        local text = " " .. t.text:sub(1, wm.W - 2) .. " "
        canvas.setCursorPos(wm.W - #text + 1, y)
        canvas.setBackgroundColor(theme.toastBg)
        canvas.setTextColor(theme.toastFg)
        canvas.write(text)
        y = y - 1
        if y < 1 then break end
    end
end

function wm.hasToasts() return #wm.toasts > 0 end

-- Drawn last, inverting the colours of the cell itself: it shows over any background and still
-- respects the two-colours-per-cell limit.
local function drawPointer()
    local p = wm.pointer
    if not p.on then return end
    local ok, text, fg, bg = pcall(canvas.getLine, p.y)
    if not ok or not text then return end
    local i = p.x
    if i < 1 or i > #text then return end
    local f, b = fg:sub(i, i), bg:sub(i, i)
    if f == b then f = (b == "0") and "f" or "0" end   -- blank cell: ensures contrast
    canvas.setCursorPos(i, p.y)
    canvas.blit(wm.POINTER_CHAR, b, f)
end

-- Solid arrow. If the game font lacks this character, change it to "+".
wm.POINTER_CHAR = string.char(16)

function wm.render(procs, focus)
    local c = canvas
    c.setBackgroundColor(theme.desktopBg)
    c.setTextColor(theme.desktopFg)
    c.clear()
    -- `p.monitor` = the app is drawing on a wall, and its terminal is no longer the window.
    -- Composing the window here would show its last frame, frozen.
    local function paint(p)
        if p.chrome then drawTitle(c, p, p == focus) end
        p.win.setVisible(true)
        p.win.setVisible(false)
        if not p.bottom and not wm.tiny then
            draw.edge(c, p.x, p.y, p.w, p.h + (p.chrome and 1 or 0), wm.H - 1)
        end
    end
    local function isShown(p)
        return p.win and not p.minimized and not p.hidden and not p.monitor
    end
    for _, p in ipairs(procs) do
        if isShown(p) and not p.popup then paint(p) end
    end
    wm.drawTaskbar(procs, focus)
    drawToasts()
    -- Popups (Start menu, window menu) come AFTER the toast. Both start in the same corner, and a
    -- passing notice used to cover a menu the person had just opened.
    for _, p in ipairs(procs) do
        if isShown(p) and p.popup then paint(p) end
    end
    drawPointer()
    -- Canvas -> screen, row by row, only what changed.
    --
    -- The obvious way would be `c.setVisible(true); c.setVisible(false)`, but the window API pushes
    -- back the parent palette it photographed on every redraw: 16 setPaletteColour per frame,
    -- undoing the Win95 palette. Comparing rows avoids that, and an idle frame costs 1 blit (the
    -- clock row) instead of 19.
    for y = 1, wm.H do
        local text, fg, bg = c.getLine(y)
        local prev = wm.last[y]
        if not prev or prev[1] ~= text or prev[2] ~= fg or prev[3] ~= bg then
            root.setCursorPos(1, y)
            root.blit(text, fg, bg)
            wm.last[y] = { text, fg, bg }
        end
    end
    -- Cursor: only of the focused window, and only if its cell is not covered.
    local blink = false
    if not wm.pointer.on and focus and focus.win and not focus.minimized and not focus.hidden and not focus.monitor then
        local cx, cy = focus.win.getCursorPos()
        local ax, ay = focus.x + cx - 1, clientTop(focus) + cy - 1
        if cx >= 1 and cx <= focus.w and cy >= 1 and cy <= focus.h
            and ay < wm.H and wm.topAt(procs, ax, ay) == focus and focus.win.getCursorBlink() then
            root.setTextColor(focus.win.getTextColor())
            root.setCursorPos(ax, ay)
            blink = true
        end
    end
    root.setCursorBlink(blink)
end

-- Capture of the composed screen (for the relay / dashboard).
function wm.screenshot()
    local lines = {}
    for y = 1, wm.H do
        local t, f, b = canvas.getLine(y)
        lines[y] = { t, f, b }
    end
    return { w = wm.W, h = wm.H, lines = lines }
end

function wm.screenshotText()
    local out = {}
    for y = 1, wm.H do out[y] = (canvas.getLine(y)) end
    return table.concat(out, "\n")
end

return wm
