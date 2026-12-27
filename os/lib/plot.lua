-- Function graph: axes, ticks and the curve, drawn on a sub-pixel canvas.
--
--   local plot = mosaic.lib("plot")
--   local canvas = pixel.new(40, 12, colors.black)
--   plot.render(canvas, { { fn = math.sin, color = colors.lime } },
--               { x0 = -6.28, x1 = 6.28, y0 = -1.2, y1 = 1.2 })
--
-- Axis labels do NOT come from here: a sub-pixel cell takes two colours and no text, so the app
-- writes the numbers around the canvas. plot returns where each tick landed.
local plot = {}

-- Nice scale step: 1, 2 or 5 times a power of ten.
function plot.step(span, target)
    target = math.max(1, target or 5)
    if span <= 0 then return 1 end
    local raw = span / target
    local mag = 10 ^ math.floor(math.log(raw) / math.log(10))
    local norm = raw / mag
    local step
    if norm < 1.5 then step = 1
    elseif norm < 3 then step = 2
    elseif norm < 7 then step = 5
    else step = 10 end
    return step * mag
end

-- Tick values inside [lo, hi].
function plot.ticks(lo, hi, target)
    if hi <= lo then return { lo } end
    local step = plot.step(hi - lo, target)
    local out = {}
    local t = math.ceil(lo / step - 1e-9) * step
    local keep = 0
    while t <= hi + step * 1e-9 and keep < 1000 do
        -- Removes rounding residue: 0.30000000000000004 would become a label.
        out[#out + 1] = math.abs(t) < step * 1e-9 and 0 or t
        t = t + step
        keep = keep + 1
    end
    return out
end

-- World coordinate to canvas point (1-based, y growing downwards).
function plot.toPixel(canvas, view, x, y)
    local sx = view.x1 - view.x0
    local sy = view.y1 - view.y0
    if sx == 0 or sy == 0 then return nil end
    local px = (x - view.x0) / sx * (canvas.w - 1) + 1
    local py = canvas.h - (y - view.y0) / sy * (canvas.h - 1)
    return px, py
end

-- Canvas point back to the world. For the reading cursor.
function plot.toWorld(canvas, view, px, py)
    local x = view.x0 + (px - 1) / math.max(1, canvas.w - 1) * (view.x1 - view.x0)
    local y = view.y0 + (canvas.h - py) / math.max(1, canvas.h - 1) * (view.y1 - view.y0)
    return x, y
end

local function finite(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- One sample per point column. `fn(x)` may return nil where there is no value.
function plot.sample(fn, view, width)
    local pts = {}
    for i = 1, width do
        local x = view.x0 + (i - 1) / math.max(1, width - 1) * (view.x1 - view.x0)
        local ok, y = pcall(fn, x)
        pts[i] = (ok and finite(y)) and y or nil
    end
    return pts
end

-- The y range that fits the curves. Drops what blew up, or a single asymptote would flatten the
-- whole graph into a line.
function plot.autoRange(series, view, width)
    local lo, hi = math.huge, -math.huge
    for _, s in ipairs(series) do
        for _, y in pairs(plot.sample(s.fn, view, width)) do
            if y < lo then lo = y end
            if y > hi then hi = y end
        end
    end
    if lo > hi then return -1, 1 end
    if hi - lo < 1e-9 then lo, hi = lo - 1, hi + 1 end
    local slack = (hi - lo) * 0.08
    return lo - slack, hi + slack
end

-- Draws axes and curves. Returns { xTicks = { {value, px}, ... }, yTicks = { {value, py} } } for
-- the app to write the numbers around it.
function plot.render(canvas, series, view, opts)
    opts = opts or {}
    canvas:clear(opts.bg or colors.black)
    local axisColor = opts.axis or colors.gray
    local marks = { xTicks = {}, yTicks = {} }

    -- Axes: at zero when it is in view, against the edge otherwise.
    local _, py0 = plot.toPixel(canvas, view, view.x0, 0)
    local px0 = select(1, plot.toPixel(canvas, view, 0, view.y0))
    local axisY = math.max(1, math.min(canvas.h, math.floor((py0 or canvas.h) + 0.5)))
    local axisX = math.max(1, math.min(canvas.w, math.floor((px0 or 1) + 0.5)))

    for _, v in ipairs(plot.ticks(view.x0, view.x1, opts.xTicks or 4)) do
        local px = select(1, plot.toPixel(canvas, view, v, 0))
        if px then
            local col = math.floor(px + 0.5)
            marks.xTicks[#marks.xTicks + 1] = { v, col }
            for y = 1, canvas.h, 3 do canvas:set(col, y, opts.grid or axisColor) end
        end
    end
    for _, v in ipairs(plot.ticks(view.y0, view.y1, opts.yTicks or 3)) do
        local _, py = plot.toPixel(canvas, view, 0, v)
        if py then
            local lin = math.floor(py + 0.5)
            marks.yTicks[#marks.yTicks + 1] = { v, lin }
            for x = 1, canvas.w, 3 do canvas:set(x, lin, opts.grid or axisColor) end
        end
    end

    canvas:line(1, axisY, canvas.w, axisY, axisColor)
    canvas:line(axisX, 1, axisX, canvas.h, axisColor)

    -- A jump larger than the whole screen is an asymptote, not a curve: cut instead of drawing it.
    local limit = canvas.h
    for _, s in ipairs(series) do
        local pts = plot.sample(s.fn, view, canvas.w)
        local ppx, ppy
        for i = 1, canvas.w do
            local y = pts[i]
            if y == nil then
                ppx, ppy = nil, nil
            else
                local px, py = plot.toPixel(canvas, view,
                    view.x0 + (i - 1) / math.max(1, canvas.w - 1) * (view.x1 - view.x0), y)
                px, py = math.floor(px + 0.5), math.floor(py + 0.5)
                if ppx and math.abs(py - ppy) <= limit then
                    canvas:line(ppx, ppy, px, py, s.color or colors.lime)
                else
                    canvas:set(px, py, s.color or colors.lime)
                end
                ppx, ppy = px, py
            end
        end
    end
    return marks
end

function plot.demo()
    local pixel = require("lib.pixel")

    -- step and ticks
    assert(plot.step(10, 5) == 2, "the step of 10 in 5 parts should be 2, got " .. plot.step(10, 5))
    local t = plot.ticks(0, 10, 5)
    assert(#t == 6 and t[1] == 0 and t[6] == 10, "wrong ticks from 0 to 10: " .. #t)
    local t2 = plot.ticks(-1, 1, 4)
    assert(t2[1] == -1 and t2[#t2] == 1, "ticks from -1 to 1 missed the ends")
    local zero = false
    for _, v in ipairs(t2) do if v == 0 then zero = true end end
    assert(zero, "the zero tick must be exact, with no rounding residue")
    assert(#plot.ticks(5, 5) == 1, "a zero-sized range should give a single tick")

    -- round trip between world and screen
    local canvas = pixel.new(20, 6, colors.black)
    local view = { x0 = -10, x1 = 10, y0 = -10, y1 = 10 }
    local px, py = plot.toPixel(canvas, view, -10, 10)
    assert(px == 1 and py == 1, "the top-left corner should be 1,1, got " .. px .. "," .. py)
    local wx, wy = plot.toWorld(canvas, view, px, py)
    assert(math.abs(wx + 10) < 1e-9 and math.abs(wy - 10) < 1e-9, "the trip back to world space did not close")

    -- the curve paints something
    local marks = plot.render(canvas, { { fn = function(x) return x end, color = colors.white } }, view)
    assert(#marks.xTicks > 0 and #marks.yTicks > 0, "render should return the ticks")
    local painted = false
    for y = 1, canvas.h do
        for x = 1, canvas.w do
            if canvas:get(x, y) == colors.white then painted = true end
        end
    end
    assert(painted, "the line y = x painted no points")

    -- a gap in the function becomes a gap in the drawing, not a vertical line
    local canvas2 = pixel.new(20, 6, colors.black)
    plot.render(canvas2, { { fn = function(x) if x > 0 then return nil end return 0 end,
        color = colors.white } }, view)
    local toRight = 0
    for y = 1, canvas2.h do
        for x = math.floor(canvas2.w * 0.75), canvas2.w do
            if canvas2:get(x, y) == colors.white then toRight = toRight + 1 end
        end
    end
    assert(toRight == 0, "there must be no curve where the function does not exist")

    -- automatic scale
    local lo, hi = plot.autoRange({ { fn = math.sin } }, { x0 = 0, x1 = 6.28 }, 40)
    assert(lo < -0.9 and hi > 0.9, "the sine scale should get close to -1 and 1")
    assert(lo > -2 and hi < 2, "the sine scale should not open that much: " .. lo .. " a " .. hi)

    return true
end

return plot
