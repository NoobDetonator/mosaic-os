-- Calculator.
--
-- The math itself lives in lib/expr; this is only the interface. The app has tabs (each widget's
-- `tab` field) and two ways of typing: the console, which is the default, and the button keypad,
-- which F2 brings up.
local ui = mosaic.ui
local theme = mosaic.theme
local expr = mosaic.lib("expr")
local strutil = mosaic.lib("strutil")
local mcmath = mosaic.lib("mcmath")
local pixel = mosaic.lib("pixel")
local plot = mosaic.lib("plot")
local hal = mosaic.lib("hal")
local mesh = mosaic.lib("mesh")
local three = mosaic.lib("three")

local MAX_HIST = 200

local ctx = { vars = {}, deg = false }
local history = {}          -- { expr = , text = , ok = }
local recall = nil          -- position when walking back with the up arrow
local mode = "math"
local keypadOn = false

local f = ui.form()
local list, box, state, inserts
local shapeDD, hollowCB, thickBox, dimBox, blockStatus
local build, layer = nil, 1
local threeD, model, dropped = false, nil, 0
local spin, height = 0.7, 0.5
local threeDCB
local fnBox, autoCB, graphStatus
local view = { x0 = -10, x1 = 10, y0 = -5, y1 = 5 }
local curves = {}
local gctx = { vars = { x = 0 }, deg = false }
local itemsBox, stackDD, contDD, recBox, chestResult, chestCap, chestList, chestStatus
local tabNames = {}

-- ---------------------------------------------------------------- math

local function refreshStatus()
    local parts = { "ans=" .. expr.format(ctx.vars.ans or 0) }
    local names = {}
    for k in pairs(ctx.vars) do if k ~= "ans" then names[#names + 1] = k end end
    table.sort(names)
    for _, k in ipairs(names) do parts[#parts + 1] = k .. "=" .. expr.format(ctx.vars[k]) end
    local s = " " .. table.concat(parts, "  ")
    local mark = ctx.deg and "DEG" or "RAD"
    -- The angle mode sits on the right; if the rest does not fit, it is what stays.
    local width = tonumber(state.w) or 20
    s = strutil.ellipsis(s, math.max(1, width - #mark - 2))
    state.text = strutil.pad(s, width - #mark - 1) .. mark .. " "
end

local function push(text, value, ok)
    history[#history + 1] = { expr = text, text = value, ok = ok,
        fg = (not ok) and colors.red or nil }
    if #history > MAX_HIST then table.remove(history, 1) end
    list:setItems(history)
    -- History is a record, not a list to pick from: no highlight, just scrolled to the end.
    list.selected = nil
    list.scroll = math.max(0, #history - (list.h or 1))
    recall = nil
end

local function evaluate()
    local text = box.text
    if text:match("^%s*$") then return end
    local v, err, col, name = expr.eval(text, ctx)
    if v == nil then
        push(text, "error: " .. tostring(err) .. (col and (" (col " .. col .. ")") or ""), false)
    else
        ctx.vars.ans = v
        push(text, (name and (name .. " = ") or "") .. expr.format(v), true)
    end
    box:setText("")
    refreshStatus()
    f.dirty = true
end

-- Up and down walk through the history, as in a terminal.
local function recallStep(dir)
    if #history == 0 then return end
    if recall == nil then
        recall = dir < 0 and #history + 1 or 0
    end
    local i = recall + dir
    if i < 1 then i = 1 end
    if i > #history then
        recall = #history + 1
        box:setText("")
        f.dirty = true
        return
    end
    recall = i
    box:setText(history[i].expr)
    f.dirty = true
end

-- ---------------------------------------------------------------- keypad and insertions

local function insert(s)
    box:insert(s)
    f:setFocus(box)
    f.dirty = true
end

local function backspace()
    local t, c = box.text, box.cursor or #box.text
    if c > 0 then
        box:setText(t:sub(1, c - 1) .. t:sub(c + 1))
        box.cursor = c - 1
    end
    f:setFocus(box)
    f.dirty = true
end

-- One keypad row: buttons side by side from x = 2, and whatever does not fit the width is hidden
-- instead of leaking past the edge.
local function keyRow(bottom, specs)
    local finished = {}
    for _, spec in ipairs(specs) do
        local b = f:add(ui.button {
            x = 1, y = 1, bottom = bottom, text = spec[1], alt = spec[3], tab = "math", pad = true,
            onClick = spec[2],
        })
        finished[#finished + 1] = b
    end
    -- Placed after it exists: `bottom` takes care of y, only x is set here.
    local line = { buttons = finished }
    line.place = function(W)
        local x = 2
        for _, b in ipairs(finished) do
            b.x = x
            b.visible = keypadOn and mode == "math" and (x + b.w - 1) <= W
            x = x + b.w + 1
        end
    end
    return line
end

-- ---------------------------------------------------------------- tabs

local function setMode(m)
    mode = m
    for _, b in ipairs(tabNames) do b.alt = (b.mode ~= m) end
    f:showTab(m)
end

local function applyKeypad()
    for _, w in ipairs(f.widgets) do
        if w.pad then w.visible = keypadOn and mode == "math" end
    end
    if inserts then
        inserts.visible = (not keypadOn) and mode == "math"
        for _, b in ipairs(inserts.buttons) do b.visible = inserts.visible end
    end
    f:layout()
    f.dirty = true
end

-- ---------------------------------------------------------------- assembly

-- Bottom to top: tabs, status, input, keypad (or row), and the history in what is left.
local navX = 1
local function tabName(label, m)
    local b
    b = f:add(ui.button { x = navX, bottom = 0, text = label, pinned = true,
        alt = (m ~= mode), onClick = function() setMode(m) end })
    b.mode = m
    navX = navX + b:width() + 1
    tabNames[#tabNames + 1] = b
    return b
end
tabName("Math", "math")
tabName("Blocks", "blocks")
tabName("Graph", "graph")
tabName("Chests", "chests")
-- Narrow window: short names and no gap, or the last tabs fall off the screen.
local navFull = navX - 2
tabNames[1].onLayout = function(_, W)
    local short, x = W < navFull, 1
    for _, b in ipairs(tabNames) do
        b.name = b.name or b.text
        b.text = short and b.name:sub(1, 3) or b.name
        b.x, b.w = x, #b.text + 2
        x = x + b.w + (short and 0 or 1)
    end
end

state = f:add(ui.status { bottom = 1, tab = "math" })
state.onLayout = function() refreshStatus() end     -- RAD/DEG follows the edge
f:add(ui.label { x = 1, bottom = 2, text = ">", tab = "math" })
box = f:add(ui.textbox { x = 3, bottom = 2, w = -3, tab = "math",
    placeholder = "type the math and press Enter", onEnter = evaluate })

-- Short row for console mode: only what is awkward to type.
inserts = ui.row(f, { bottom = 3, items = {
    { text = "&Functions", onClick = function()
        local names = expr.functionNames()
        local opts = {}
        for _, n in ipairs(names) do
            opts[#opts + 1] = { text = " " .. n .. "  -  " .. expr.functions[n].help }
        end
        local idx = ui.menu(opts, 2, 2, 34, { maxH = 12 })
        f.dirty = true
        if idx then insert(names[idx] .. "(") end
    end },
    { text = "sqrt(", alt = true, onClick = function() insert("sqrt(") end },
    { text = "^", alt = true, onClick = function() insert("^") end },
    { text = "pi", alt = true, onClick = function() insert("pi") end },
    { text = "ans", alt = true, onClick = function() insert("ans") end },
    { text = "&Keypad", alt = true, onClick = function() keypadOn = true applyKeypad() end },
} })
for _, b in ipairs(inserts.buttons) do b.tab = "math" end

-- Keypad: four rows, digits and operators on the left, functions on the right.
local function ins(s) return function() insert(s) end end
local lines = {
    keyRow(6, { { "7", ins("7") }, { "8", ins("8") }, { "9", ins("9") }, { "/", ins("/") },
                { "(", ins("("), true }, { ")", ins(")"), true }, { "^", ins("^"), true } }),
    keyRow(5, { { "4", ins("4") }, { "5", ins("5") }, { "6", ins("6") }, { "*", ins("*") },
                { "pi", ins("pi"), true }, { "ans", ins("ans"), true }, { "!", ins("!"), true } }),
    keyRow(4, { { "1", ins("1") }, { "2", ins("2") }, { "3", ins("3") }, { "-", ins("-") },
                { "sqrt(", ins("sqrt("), true }, { "sin(", ins("sin("), true } }),
    keyRow(3, { { "0", ins("0") }, { ".", ins(".") }, { "+", ins("+") },
                { "=", evaluate }, { "C", function() box:setText("") f.dirty = true end, true },
                { "<-", backspace, true },
                { "Close", function() keypadOn = false applyKeypad() end, true } }),
}

list = f:add(ui.list {
    x = 1, y = 1, w = "fill", tab = "math",
    empty = "Type some math below and press Enter. For example: 2pi * 3",
    render = function(it)
        local width = (tonumber(list.w) or 20) - 1
        if not it.ok then
            -- Cuts at the end, not in the middle: the start of the message says what happened.
            return " " .. strutil.pad(it.expr .. "  " .. it.text, width)
        end
        local dir = it.text
        local space = width - #dir - 2
        if space < 6 then return " " .. strutil.ellipsis(it.expr .. " = " .. dir, width) end
        return " " .. strutil.pad(strutil.ellipsis(it.expr, space), space) .. " " .. dir
    end,
})
-- The history height depends on what is below it, and that changes with the keypad; no fixed anchor
-- would do, so it is computed here.
list.onLayout = function(self, W, H)
    for _, line in ipairs(lines) do line.place(W) end
    -- The row wraps onto more lines in a narrow window; a fixed H - 3 let the list run over it.
    local base = keypadOn and (H - 6) or math.min(inserts.y or (H - 3), H - 3)
    self.h = math.max(1, base - self.y)
end

-- Lays groups of fields side by side from row y; what does not fit the width goes down. Returns the
-- last row used.
local function breaks(W, y, groups)
    local x = 1
    for _, g in ipairs(groups) do
        local width = -1
        for _, w in ipairs(g) do width = width + (w.w or #w.text) + 1 end
        if x > 1 and x + width - 1 > W then x, y = 1, y + 1 end
        for _, w in ipairs(g) do
            w.x, w.y = x, y
            x = x + (w.w or #w.text) + 1
        end
    end
    return y
end

-- ---------------------------------------------------------------- Blocks tab

-- How many sub-pixels per block. 1 point per block is unreadable for a small shape, and 4 would not
-- fit a large one: the drawing picks the largest scale that fits.
local function scale(canvas, r)
    return math.max(1, math.min(math.floor(canvas.w / r.w), math.floor(canvas.h / r.d), 4))
end

local PREVIEW_TOP = 3          -- the tab layout pushes down in a narrow window

-- The mesh is only built when 3D is on: for a large shape it costs more than the drawing, and
-- nobody sees it in layer mode.
local function buildMesh()
    if not build then model = nil return end
    local m, lacking = mesh.voxels(build.layers, build.w, build.h, build.d, { maxFaces = 6000 })
    m:center():normalizeScale()
    -- No directional light here, on purpose. Tested, and worse: voxel faces are all axis aligned,
    -- so there are only six normals and a four-step ramp puts the terraces in very different tones.
    -- The top/side/base that mesh.voxels already paints is orientation, not direction. See
    -- docs/3d-performance.md.
    model, dropped = m, lacking
end

-- Canvas and frame are kept between drawings and rebuilt only when the window changes size.
-- Creating both on every frame cost a measured 0.47 ms and grew the z-buffer from zero each time.
local canvas3d, frame3d, c3w, c3h
local target3d = { 0, 0, 0 }

local function draw3D(t, cols, rows)
    if not model then buildMesh() end
    if not model then return end
    if not canvas3d or c3w ~= cols or c3h ~= rows then
        canvas3d = pixel.new(cols, rows, colors.black)
        frame3d = three.frame(canvas3d)
        c3w, c3h = cols, rows
    end
    frame3d:orbit(target3d, 2.2, spin, height)
    frame3d:clear(colors.black)
    frame3d:draw({ { model = model } })
    canvas3d:render(t, 1, PREVIEW_TOP)
end

local function drawPreview(t)
    local W, H = t.getSize()
    local cols, rows = W, H - PREVIEW_TOP - 1
    if not build or cols < 4 or rows < 2 then return end
    if threeD then return draw3D(t, cols, rows) end
    local canvas = pixel.new(cols, rows, colors.black)
    local grid = build.layers[layer]
    if grid then
        local s = scale(canvas, build)
        local ox = math.floor((canvas.w - build.w * s) / 2)
        local oy = math.floor((canvas.h - build.d * s) / 2)
        for z = 1, build.d do
            local line = grid[z]
            for x = 1, build.w do
                if line[x] then
                    for dy = 0, s - 1 do
                        for dx = 0, s - 1 do
                            canvas:set(ox + (x - 1) * s + dx + 1, oy + (z - 1) * s + dy + 1, colors.white)
                        end
                    end
                end
            end
        end
    end
    canvas:render(t, 1, PREVIEW_TOP)
end

local function statusBlocks()
    if not build then blockStatus.text = " nothing generated yet" return end
    local parts = {
        build.total .. " blocks",
        mcmath.describe(build.total, mcmath.STACK, 27, "chest", "chests"),
        build.w .. "x" .. build.h .. "x" .. build.d,
    }
    if threeD then
        parts[#parts + 1] = (model and model:count() or 0) .. " tri"
        if dropped > 0 then parts[#parts + 1] = "CUT " .. dropped .. " faces" end
        parts[#parts + 1] = "arrows turn"
    elseif build.h > 1 then
        parts[#parts + 1] = "layer " .. layer .. "/" .. build.h .. " (" .. build.perLayer[layer] .. ")"
    end
    blockStatus.text = " " .. strutil.ellipsis(table.concat(parts, " | "),
        (tonumber(blockStatus.w) or 40) - 2)
end

local function generate()
    local shape = mcmath.shapes[shapeDD.selected or 1]
    local r, reason = mcmath.build(shape.id, {
        w = tonumber(dimBox.w.text), h = tonumber(dimBox.h.text), d = tonumber(dimBox.d.text),
        hollow = hollowCB.checked, thickness = tonumber(thickBox.text),
    })
    if not r then ui.msgbox(tostring(reason), "Blocks") return end
    build = r
    model = nil
    layer = math.min(layer, r.h)
    -- The fields come back with what the shape really used: a circle ignores depth, a sphere makes
    -- all three equal. Leaving the typed values on screen would lie about the drawing.
    dimBox.w:setText(tostring(r.w))
    dimBox.h:setText(tostring(r.h))
    dimBox.d:setText(tostring(r.d))
    statusBlocks()
    f.dirty = true
end

do
    local names = {}
    for _, sh in ipairs(mcmath.shapes) do names[#names + 1] = sh.name end

    local shape = f:add(ui.label { text = "Shape:", tab = "blocks" })
    shapeDD = f:add(ui.dropdown { w = 12, items = names, selected = 3, tab = "blocks",
        onChange = function() generate() end })
    hollowCB = f:add(ui.checkbox { text = "&Hollow", tab = "blocks",
        onChange = function() generate() end })
    local thick = f:add(ui.label { text = "Wall:", tab = "blocks" })
    thickBox = f:add(ui.textbox { w = 5, text = "1", tab = "blocks",
        onEnter = function() generate() end })
    threeDCB = f:add(ui.checkbox { text = "&3D", tab = "blocks",
        onChange = function(_, v)
            threeD = v
            if v and not model then buildMesh() end
            statusBlocks()
            f.dirty = true
        end })

    dimBox = {}
    local dims = {}
    for i, field in ipairs({ { "w", "W:" }, { "h", "H:" }, { "d", "D:" } }) do
        dims[i] = { f:add(ui.label { text = field[2], tab = "blocks" }),
            f:add(ui.textbox { w = 6, text = "15", tab = "blocks", onEnter = function() generate() end }) }
        dimBox[field[1]] = dims[i][2]
    end
    dims[4] = { f:add(ui.button { text = "&Build", tab = "blocks", onClick = generate }) }

    blockStatus = f:add(ui.status { bottom = 1, tab = "blocks" })
    blockStatus.onLayout = function(_, W)
        local y = breaks(W, 1, { { shape, shapeDD }, { hollowCB }, { thick, thickBox }, { threeDCB } })
        PREVIEW_TOP = breaks(W, y + 1, dims) + 1
    end
end

-- ---------------------------------------------------------------- Graph tab

local GRAPH_LEFT = 7          -- columns 1..6 are for the y axis numbers
local COLORS = { colors.lime, colors.yellow }

-- Short axis label: %.0f for whole numbers, two places otherwise, with no trailing zeros.
local function axisLabel(v)
    if math.abs(v) < 1e-9 then return "0" end
    if v == math.floor(v) and math.abs(v) < 1e5 then return string.format("%.0f", v) end
    local t = string.format("%.2f", v)
    t = (t:gsub("0+$", ""))
    return (t:gsub("%.$", ""))
end

-- Reads both boxes and prepares the functions. Only runs when the text changes, not on every frame.
local function doCompile()
    curves = {}
    for i, box in ipairs(fnBox) do
        local text = box.text
        if text and not text:match("^%s*$") then
            local fn, err, col = expr.compile(text)
            if not fn then
                ui.msgbox("y" .. i .. ": " .. tostring(err) .. " (col " .. tostring(col) .. ")", "Graph")
            else
                curves[#curves + 1] = { color = COLORS[i] or colors.white, fn = function(x)
                    gctx.vars.x = x
                    gctx.deg = ctx.deg
                    return (fn(gctx))
                end }
            end
        end
    end
end

-- How many cells the drawing takes. The footer needs the same number as the drawing, or the
-- automatic scale it announces is not the one on screen.
local function graphCells()
    local W, H = (f.term or term.current()).getSize()
    return W - GRAPH_LEFT + 1, (H - 3) - 3 + 1
end

local function statusGraf()
    local cols, rows = graphCells()
    if autoCB.checked and #curves > 0 and cols >= 8 and rows >= 2 then
        local series = {}
        for _, c in ipairs(curves) do series[#series + 1] = { fn = c.fn } end
        view.y0, view.y1 = plot.autoRange(series, view, cols * 2)
    end
    local middle = (view.x0 + view.x1) / 2
    local parts = { "x " .. axisLabel(view.x0) .. ".." .. axisLabel(view.x1),
                     "y " .. axisLabel(view.y0) .. ".." .. axisLabel(view.y1),
                     "x=" .. axisLabel(middle) }
    for i, c in ipairs(curves) do
        local ok, v = pcall(c.fn, middle)
        parts[#parts + 1] = "y" .. i .. "=" .. ((ok and v) and expr.format(v) or "-")
    end
    graphStatus.text = " " .. strutil.ellipsis(table.concat(parts, " | "),
        (tonumber(graphStatus.w) or 40) - 2)
end

local function drawGraph(t)
    local W, H = t.getSize()
    local top, base = 3, H - 3
    local cols, rows = W - GRAPH_LEFT + 1, base - top + 1
    if cols < 8 or rows < 2 then return end

    local canvas = pixel.new(cols, rows, colors.black)
    local series = {}
    for _, c in ipairs(curves) do series[#series + 1] = { fn = c.fn, color = c.color } end
    local marks = plot.render(canvas, series, view, { axis = colors.gray })

    -- A cross in the middle of the window: "where am I" without inventing a new mode.
    local midPx = math.floor(canvas.w / 2)
    for y = 1, canvas.h, 2 do canvas:set(midPx, y, colors.red) end
    canvas:render(t, GRAPH_LEFT, top)

    -- Axis numbers, outside the canvas: a cell with sub-pixels takes no text.
    t.setBackgroundColor(theme.appBg)
    t.setTextColor(theme.mutedFg)
    local used = {}
    for _, m in ipairs(marks.yTicks) do
        local line = top + math.floor((m[2] - 1) / 3)
        if not used[line] and line >= top and line <= base then
            used[line] = true
            t.setCursorPos(1, line)
            t.write(strutil.pad(strutil.ellipsis(axisLabel(m[1]), 6), 6, "right"))
        end
    end
    t.setCursorPos(1, base + 1)
    t.write(string.rep(" ", W))
    for _, m in ipairs(marks.xTicks) do
        local col = GRAPH_LEFT + math.floor((m[2] - 1) / 2)
        local rot = axisLabel(m[1])
        local x = math.max(1, math.min(W - #rot, col - math.floor(#rot / 2)))
        t.setCursorPos(x, base + 1)
        t.write(rot)
    end
end

local function repaint()
    doCompile()
    statusGraf()
    f.dirty = true
end

do
    fnBox = {}
    for i = 1, 2 do
        f:add(ui.label { x = 1, y = i, text = "y" .. i .. "=", tab = "graph" })
        fnBox[i] = f:add(ui.textbox { x = 5, y = i, w = -18, tab = "graph",
            text = i == 1 and "sin(x)" or "", placeholder = "function of x",
            onEnter = function() repaint() f:setFocus(nil) end })
    end
    autoCB = f:add(ui.checkbox { right = 1, y = 1, text = "&Auto", checked = true, tab = "graph",
        onChange = function() repaint() end })
    f:add(ui.button { right = 1, y = 2, text = "&Draw", tab = "graph",
        onClick = function() repaint() end })
    graphStatus = f:add(ui.status { bottom = 1, tab = "graph" })
end

-- Arrows move around the graph, PageUp and PageDown zoom. Only when the focus is not in a text box,
-- or the arrow would move the text cursor.
local function onGraph()
    if mode ~= "graph" then return false end
    for _, c in ipairs(fnBox) do if f.focused == c then return false end end
    return true
end

local function pan(fx, fy)
    local lx, ly = view.x1 - view.x0, view.y1 - view.y0
    view.x0, view.x1 = view.x0 + lx * fx, view.x1 + lx * fx
    if not autoCB.checked then
        view.y0, view.y1 = view.y0 + ly * fy, view.y1 + ly * fy
    end
    statusGraf()
    f.dirty = true
end

local function zoom(k)
    local cx, cy = (view.x0 + view.x1) / 2, (view.y0 + view.y1) / 2
    local lx, ly = (view.x1 - view.x0) * k / 2, (view.y1 - view.y0) * k / 2
    view.x0, view.x1 = cx - lx, cx + lx
    if not autoCB.checked then view.y0, view.y1 = cy - ly, cy + ly end
    statusGraf()
    f.dirty = true
end

-- ---------------------------------------------------------------- Chests tab

local SIZES = { "64", "16", "1" }

local function chestBase()
    local st = tonumber(SIZES[stackDD.selected or 1]) or mcmath.STACK
    local c = mcmath.containers[contDD.selected or 1]
    return st, c
end

local function calcChests()
    local st, c = chestBase()
    local n = math.max(0, math.floor(tonumber(itemsBox.text) or 0))
    chestResult.text = n .. " items = " .. mcmath.describe(n, st, c.slots, c.name:lower(), c.plural)
    local howMany = math.max(0, math.floor(tonumber(recBox.text) or 0))
    chestCap.text = "= " .. mcmath.capacity(howMany, st, c.slots) .. " items"
    chestStatus.text = string.format(" %s: %d slots x %d = %d items per %s",
        c.name, c.slots, st, c.slots * st, c.name:lower())
    f.dirty = true
end

-- Reads everything connected to the computer. CC does not give each item's stack size, so the math
-- uses the size chosen above, not the game's.
local function readChests()
    local st, c = chestBase()
    local ok, items = pcall(hal.items)
    if not ok or type(items) ~= "table" then
        ui.msgbox("Could not read: " .. tostring(items), "Chests")
        return
    end
    local lines = {}
    for id, info in pairs(items) do
        lines[#lines + 1] = { name = strutil.itemName(info.name or id), n = info.count or 0 }
    end
    table.sort(lines, function(a, b) return a.n > b.n end)
    if #lines == 0 then
        chestList:setItems({ { name = "no inventory connected to the computer", n = -1 } })
    else
        chestList:setItems(lines)
    end
    f.dirty = true
end

do
    local items = f:add(ui.label { text = "Items:", tab = "chests" })
    itemsBox = f:add(ui.textbox { w = 9, text = "1729", tab = "chests",
        onEnter = calcChests, onChange = calcChests })
    local st = f:add(ui.label { text = "St:", tab = "chests" })
    stackDD = f:add(ui.dropdown { w = 6, items = SIZES, tab = "chests",
        onChange = calcChests })
    local rec = f:add(ui.label { text = "Rec:", tab = "chests" })
    do
        local names = {}
        for _, c in ipairs(mcmath.containers) do names[#names + 1] = c.name end
        contDD = f:add(ui.dropdown { w = 14, items = names, tab = "chests",
            onChange = calcChests })
    end

    chestResult = f:add(ui.label { x = 1, y = 2, w = "fill", text = "", tab = "chests",
        fg = theme.accent })

    local into = f:add(ui.label { x = 1, y = 3, text = "Into:", tab = "chests" })
    recBox = f:add(ui.textbox { x = 8, y = 3, w = 6, text = "3", tab = "chests",
        onEnter = calcChests, onChange = calcChests })
    chestCap = f:add(ui.label { x = 15, y = 3, w = -30, text = "", tab = "chests" })
    local parse = f:add(ui.button { right = 1, y = 3, text = "&Read", tab = "chests", onClick = readChests })

    chestStatus = f:add(ui.status { bottom = 1, tab = "chests" })
    chestStatus.onLayout = function(_, W)
        local y = breaks(W, 1, { { items, itemsBox }, { st, stackDD }, { rec, contDD } })
        chestResult.y = y + 1
        into.y, recBox.y, chestCap.y, parse.y = y + 2, y + 2, y + 2, y + 2
        chestList.y = y + 4
    end
    chestList = f:add(ui.list { x = 1, y = 5, w = "fill", fillTo = chestStatus, tab = "chests",
        items = { { name = "click Read to count what is connected to the computer",
            n = -1 } },
        render = function(it)
            local width = (tonumber(chestList.w) or 40) - 1
            if it.n < 0 then return " " .. it.name end
            local st, c = chestBase()
            local dir = mcmath.describe(it.n, st, c.slots, c.name:lower(), c.plural)
            local space = width - #dir - 2
            if space < 6 then return " " .. strutil.ellipsis(it.name .. " " .. dir, width) end
            return " " .. strutil.pad(strutil.ellipsis(it.name, space), space) .. " " .. dir
        end })
end

f.onDraw = function(_, t)
    if mode == "blocks" then drawPreview(t)
    elseif mode == "graph" then drawGraph(t) end
end

-- ---------------------------------------------------------------- events

f.onEvent = function(_, ev, a)
    if ev == "key" then
        if a == keys.f2 and mode == "math" then
            keypadOn = not keypadOn
            applyKeypad()
            return true
        elseif a == keys.f3 then
            ctx.deg = not ctx.deg
            refreshStatus()
            f.dirty = true
            return true
        elseif onGraph() then
            if a == keys.left then pan(-0.2, 0) return true
            elseif a == keys.right then pan(0.2, 0) return true
            elseif a == keys.up then pan(0, 0.2) return true
            elseif a == keys.down then pan(0, -0.2) return true
            elseif a == keys.pageUp then zoom(0.5) return true
            elseif a == keys.pageDown then zoom(2) return true
            end
        elseif mode == "blocks" and threeD and build then
            local step = 0.25
            if a == keys.left then spin = spin - step f.dirty = true return true
            elseif a == keys.right then spin = spin + step f.dirty = true return true
            elseif a == keys.up then
                height = math.min(1.4, height + step) f.dirty = true return true
            elseif a == keys.down then
                height = math.max(-1.4, height - step) f.dirty = true return true
            end
        elseif mode == "blocks" and build and build.h > 1 then
            if a == keys.pageUp then
                layer = math.min(build.h, layer + 1) statusBlocks() f.dirty = true return true
            elseif a == keys.pageDown then
                layer = math.max(1, layer - 1) statusBlocks() f.dirty = true return true
            end
        end
        if mode == "math" and f.focused == box then
            if a == keys.up then recallStep(-1) return true
            elseif a == keys.down then recallStep(1) return true end
        end
    end
end

applyKeypad()
setMode("math")
f:layout()
generate()
repaint()
calcChests()
refreshStatus()
f:setFocus(box)
f:run()
