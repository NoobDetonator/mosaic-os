-- Vector drawing: shapes described by coordinates, rasterised at any size.
--
-- For what must CHANGE size: logo, watermark, chart, wallpaper. Small desktop icons stay .nfp in
-- lib/icons: in a 12x12 drawing each point is a decision, and rasterising always blurs.
--
-- Format (a plain Lua table, no parser):
--   {
--     vb = { 0, 0, 16, 16 },                       -- coordinate box of the drawing
--     { fill = colors.blue, d = { "M",1,1, "L",15,1, "L",8,14, "Z" } },
--     { fill = colors.white, rule = "eo", d = { ... } },   -- "eo" = even-odd, else non-zero
--     { rect = { 2, 2, 6, 4 }, fill = colors.red },
--     { circle = { 8, 8, 5 }, fill = colors.lime },
--     { line = { 1, 1, 15, 15 }, stroke = colors.black },
--   }
--
--   local vector = mosaic.lib("vector")
--   vector.draw(term.current(), shape, 1, 1, 10, 6)   -- x, y, width and height in CELLS
local pixel = require("lib.pixel")

local vector = {}

local cache = {}

-- A circle becomes a polygon: number of sides by radius, to waste nothing.
local function circlePath(cx, cy, r)
    local n = math.max(8, math.floor(r * 4))
    local d = { "M", cx + r, cy }
    for i = 1, n - 1 do
        local a = i * 2 * math.pi / n
        d[#d + 1] = "L"
        d[#d + 1] = cx + r * math.cos(a)
        d[#d + 1] = cy + r * math.sin(a)
    end
    d[#d + 1] = "Z"
    return d
end

-- Breaks the path into segments { x0, y0, x1, y1 }. Closes each subpath at "Z".
local function edgesOf(d, sx, sy, ox, oy)
    local edges = {}
    local i, cx, cy, startX, startY = 1, 0, 0, 0, 0
    local function put(x0, y0, x1, y1)
        if y0 ~= y1 then edges[#edges + 1] = { x0, y0, x1, y1 } end
    end
    while i <= #d do
        local op = d[i]
        if op == "M" then
            cx, cy = ox + d[i + 1] * sx, oy + d[i + 2] * sy
            startX, startY = cx, cy
            i = i + 3
        elseif op == "L" then
            local nx, ny = ox + d[i + 1] * sx, oy + d[i + 2] * sy
            put(cx, cy, nx, ny)
            cx, cy = nx, ny
            i = i + 3
        elseif op == "Z" then
            put(cx, cy, startX, startY)
            cx, cy = startX, startY
            i = i + 1
        else
            i = i + 1     -- unknown command: ignore it instead of crashing
        end
    end
    return edges
end

-- Scanline fill: for each sub-pixel row, finds where the edges cross and paints between the
-- crossings. `rule` decides what is "inside" when the path crosses itself.
local function fillPath(canvas, edges, color, rule)
    if #edges == 0 then return end
    local hits = {}
    for py = 1, canvas.h do
        local yc = py - 0.5          -- samples the middle of the sub-pixel
        local n = 0
        for k = 1, #edges do
            local e = edges[k]
            local y0, y1 = e[2], e[4]
            local lo, hi = y0, y1
            if lo > hi then lo, hi = hi, lo end
            -- Half-open interval: a vertex must not count twice.
            if yc >= lo and yc < hi then
                n = n + 1
                local t = (yc - y0) / (y1 - y0)
                hits[n] = { x = e[1] + t * (e[3] - e[1]), w = (y1 > y0) and 1 or -1 }
            end
        end
        if n > 1 then
            local list = {}
            for k = 1, n do list[k] = hits[k] end
            table.sort(list, function(a, b) return a.x < b.x end)
            if rule == "eo" then
                for k = 1, n - 1, 2 do
                    for x = math.floor(list[k].x + 0.5), math.floor(list[k + 1].x - 0.5) do
                        canvas:set(x + 1, py, color)
                    end
                end
            else
                local acc = 0
                for k = 1, n - 1 do
                    acc = acc + list[k].w
                    if acc ~= 0 then
                        for x = math.floor(list[k].x + 0.5), math.floor(list[k + 1].x - 0.5) do
                            canvas:set(x + 1, py, color)
                        end
                    end
                end
            end
        end
    end
end

-- Rasterises `shape` on a new canvas of `cols` x `rows` CELLS.
function vector.rasterize(shape, cols, rows, bg)
    local canvas = pixel.new(cols, rows, bg or colors.black)
    local vb = shape.vb or { 0, 0, 16, 16 }
    local vw, vh = vb[3] - vb[1], vb[4] - vb[2]
    if vw <= 0 or vh <= 0 then return canvas end
    -- Same scale on both axes, centred: a skewed drawing is worse than a small one.
    local s = math.min(canvas.w / vw, canvas.h / vh)
    local ox = (canvas.w - vw * s) / 2 - vb[1] * s
    local oy = (canvas.h - vh * s) / 2 - vb[2] * s

    for _, part in ipairs(shape) do
        local d = part.d
        if part.rect then
            local x, y, w, h = part.rect[1], part.rect[2], part.rect[3], part.rect[4]
            d = { "M", x, y, "L", x + w, y, "L", x + w, y + h, "L", x, y + h, "Z" }
        elseif part.circle then
            d = circlePath(part.circle[1], part.circle[2], part.circle[3])
        elseif part.line then
            local l = part.line
            canvas:line(ox + l[1] * s + 1, oy + l[2] * s + 1, ox + l[3] * s + 1, oy + l[4] * s + 1,
                part.stroke or part.fill or colors.black)
        end
        if d and part.fill then
            fillPath(canvas, edgesOf(d, s, s, ox, oy), part.fill, part.rule)
        end
    end
    return canvas
end

-- Draws at (x, y), with `cols` x `rows` CELLS. Cached by size and background: rasterising again on
-- every frame would be waste.
function vector.draw(t, shape, x, y, cols, rows, bg)
    local key = tostring(shape) .. ":" .. cols .. "x" .. rows .. ":" .. tostring(bg)
    local canvas = cache[key]
    if not canvas then
        canvas = vector.rasterize(shape, cols, rows, bg)
        canvas:toBlit()
        cache[key] = canvas
    end
    canvas:blitTo(t, x, y)
    return canvas
end

function vector.clearCache() cache = {} end

-- Loads a drawing from a file (a Lua table returned by `return { ... }`).
function vector.load(path)
    if not fs.exists(path) then return nil, "does not exist: " .. tostring(path) end
    local fn, err = loadfile(path, "t", { colors = colors, colours = colours, math = math })
    if not fn then
        -- Before 1.109 CC's loadfile takes no mode/environment; fall back to the old form.
        fn, err = loadfile(path)
    end
    if not fn then return nil, err end
    local ok, shape = pcall(fn)
    if not ok or type(shape) ~= "table" then return nil, tostring(shape) end
    return shape
end

function vector.demo()
    -- A square that covers the whole box must paint everything.
    local square = { vb = { 0, 0, 10, 10 }, { fill = colors.red, d = { "M", 0, 0, "L", 10, 0, "L", 10, 10, "L", 0, 10, "Z" } } }
    -- 4x4 cells = 8 x 12 sub-pixels; the box is square, so there is a margin above and below (the
    -- scale is the same on both axes, on purpose).
    local c = vector.rasterize(square, 4, 4, colors.black)
    assert(c:get(4, 6) == colors.red, "the square did not fill the middle")
    assert(c:get(1, 6) == colors.red, "the square did not reach the left edge")
    assert(c:get(4, 1) == colors.black, "the top margin should keep the background")

    -- Rectangle and path must give the same result.
    local viaRect = vector.rasterize({ vb = { 0, 0, 10, 10 }, { rect = { 0, 0, 10, 10 }, fill = colors.red } }, 4, 4, colors.black)
    assert(viaRect:get(4, 6) == colors.red, "the rect shape did not fill")

    -- Outside the drawing the background stays.
    local small = vector.rasterize({ vb = { 0, 0, 10, 10 }, { rect = { 0, 0, 2, 2 }, fill = colors.red } }, 5, 5, colors.blue)
    assert(small:get(10, 14) == colors.blue, "painted outside the drawing")

    -- Circle: the centre paints, the corner does not.
    local circ = vector.rasterize({ vb = { 0, 0, 10, 10 }, { circle = { 5, 5, 4 }, fill = colors.lime } }, 6, 6, colors.black)
    assert(circ:get(6, 9) == colors.lime, "the circle did not fill the centre")
    assert(circ:get(1, 1) == colors.black, "the circle leaked into the corner")

    -- Cache: the same size returns the same canvas.
    local t = { setCursorPos = function() end, blit = function() end }
    local a = vector.draw(t, square, 1, 1, 4, 4, colors.black)
    local b = vector.draw(t, square, 1, 1, 4, 4, colors.black)
    assert(a == b, "the vector cache did not keep it")
    assert(vector.draw(t, square, 1, 1, 5, 5, colors.black) ~= a, "size is part of the cache key")
    return true
end

return vector
