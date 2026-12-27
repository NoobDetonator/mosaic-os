-- Sub-pixel canvas using CC's teletext characters (2 x 3 per cell). A 51x19 screen becomes 102x57
-- "pixels". Each cell takes only TWO colours and no readable text: this is for images and drawings,
-- not for fitting more interface.
--
--   local pixel = mosaic.lib("pixel")
--   local c = pixel.new(51, 19)        -- in CELLS; the buffer is 102 x 57
--   c:clear(colors.blue)
--   c:set(10, 20, colors.white)
--   c:render(term.current(), 1, 1)

local pixel = {}

local Canvas = {}
Canvas.__index = Canvas

-- Weight of each sub-pixel in the character code, in the order top-left, top-right, mid-left,
-- mid-right, bottom-left. The bottom-right one has no bit: in CC's 128..159 range it is always the
-- background, which is why the cell background comes from it.
local BIT = { 1, 2, 4, 8, 16 }

-- A ready character for each bit combination, and the blit letter of each colour. Both tables are
-- built once: string.char and colors.toBlit per cell were 765 calls per frame on a full screen.
local CHARS = {}
for code = 0, 31 do CHARS[code] = string.char(128 + code) end

local TOBLIT = {}
for i = 0, 15 do TOBLIT[2 ^ i] = string.format("%x", i) end

-- Reused scratch. Nothing here yields, so there is no reentrancy to worry about.
local ccount, corder = {}, {}

-- Reduces the 6 sub-pixels of a cell to two colours. Returns character, foreground and background.
-- The order is top-left, top-right, mid-left, mid-right, bottom-left, bottom-right.
--
-- Takes the six loose values and not a table: writing and reading px[1..6] cost twelve table
-- operations per cell, and a full screen has 765 cells.
function pixel.cell6(p1, p2, p3, p4, p5, p6)
    -- Counts how often each colour appears, keeping the order of appearance so ties are
    -- predictable. Unrolled on purpose: a loop would cost more than the table we are avoiding.
    local n, k = 0, nil
    k = ccount[p1] if k then ccount[p1] = k + 1 else ccount[p1] = 1 n = n + 1 corder[n] = p1 end
    k = ccount[p2] if k then ccount[p2] = k + 1 else ccount[p2] = 1 n = n + 1 corder[n] = p2 end
    k = ccount[p3] if k then ccount[p3] = k + 1 else ccount[p3] = 1 n = n + 1 corder[n] = p3 end
    k = ccount[p4] if k then ccount[p4] = k + 1 else ccount[p4] = 1 n = n + 1 corder[n] = p4 end
    k = ccount[p5] if k then ccount[p5] = k + 1 else ccount[p5] = 1 n = n + 1 corder[n] = p5 end
    k = ccount[p6] if k then ccount[p6] = k + 1 else ccount[p6] = 1 n = n + 1 corder[n] = p6 end

    local best, second, qm, qs = nil, nil, -1, -1
    for i = 1, n do
        local c = corder[i]
        local k = ccount[c]
        ccount[c] = nil                     -- clear it here: the scratch is reused
        if k > qm then second, qs = best, qm best, qm = c, k
        elseif k > qs then second, qs = c, k end
    end
    if second == nil then second = best end

    local bg = (p6 == best or p6 == second) and p6 or best
    local fg = (bg == best) and second or best
    local code = 0
    if ((p1 == best or p1 == second) and p1 or best) ~= bg then code = code + 1 end
    if ((p2 == best or p2 == second) and p2 or best) ~= bg then code = code + 2 end
    if ((p3 == best or p3 == second) and p3 or best) ~= bg then code = code + 4 end
    if ((p4 == best or p4 == second) and p4 or best) ~= bg then code = code + 8 end
    if ((p5 == best or p5 == second) and p5 or best) ~= bg then code = code + 16 end
    return CHARS[code], fg, bg
end

-- The older form, with the six in an array. Kept because it reads better.
function pixel.cell(px)
    return pixel.cell6(px[1], px[2], px[3], px[4], px[5], px[6])
end

function pixel.new(cols, rows, fill)
    local self = setmetatable({
        cols = cols, rows = rows,
        w = cols * 2, h = rows * 3,
        buf = {},
    }, Canvas)
    self:clear(fill or colors.black)
    return self
end

function Canvas:touch() self.blitCache = nil end

function Canvas:clear(color)
    self.blitCache = nil
    for y = 1, self.h do
        local row = {}
        for x = 1, self.w do row[x] = color end
        self.buf[y] = row
    end
end

function Canvas:set(x, y, color)
    x, y = math.floor(x), math.floor(y)
    if x < 1 or y < 1 or x > self.w or y > self.h then return end
    self.buf[y][x] = color
    self.blitCache = nil
end

function Canvas:get(x, y)
    if x < 1 or y < 1 or x > self.w or y > self.h then return nil end
    return self.buf[y][x]
end

function Canvas:rect(x, y, w, h, color, outline)
    for iy = y, y + h - 1 do
        for ix = x, x + w - 1 do
            if not outline or ix == x or ix == x + w - 1 or iy == y or iy == y + h - 1 then
                self:set(ix, iy, color)
            end
        end
    end
end

-- One side of the Liang-Barsky clip. Returns the tightened t pair, or nil when the whole line is
-- outside that side. A plain function and not a table on purpose: wireframe mode calls it four
-- times per edge, thousands of times per frame.
local function slice(p, q, t0, t1)
    if p == 0 then
        if q < 0 then return nil end
        return t0, t1
    end
    local r = q / p
    if p < 0 then
        if r > t1 then return nil end
        if r > t0 then t0 = r end
    else
        if r < t0 then return nil end
        if r < t1 then t1 = r end
    end
    return t0, t1
end

-- Clips the line to the canvas rectangle BEFORE Bresenham.
--
-- Without it the loop walks point by point off screen while `Canvas:set` silently drops everything:
-- an edge with a vertex just behind the camera projects millions of points away and the computer
-- **hangs until CC's 7 seconds**.
function Canvas:line(x0, y0, x1, y1, color)
    local dx, dy = x1 - x0, y1 - y0
    local t0, t1 = 0, 1
    t0, t1 = slice(-dx, x0 - 1, t0, t1)
    if not t0 then return end
    t0, t1 = slice(dx, self.w - x0, t0, t1)
    if not t0 then return end
    t0, t1 = slice(-dy, y0 - 1, t0, t1)
    if not t0 then return end
    t0, t1 = slice(dy, self.h - y0, t0, t1)
    if not t0 then return end
    -- The end goes first: once x0 changes, the parameter's origin no longer holds.
    if t1 < 1 then x1, y1 = x0 + t1 * dx, y0 + t1 * dy end
    if t0 > 0 then x0, y0 = x0 + t0 * dx, y0 + t0 * dy end

    x0, y0, x1, y1 = math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1)
    local adx, ady = math.abs(x1 - x0), -math.abs(y1 - y0)
    local sx = x0 < x1 and 1 or -1
    local sy = y0 < y1 and 1 or -1
    local err = adx + ady
    while true do
        self:set(x0, y0, color)
        if x0 == x1 and y0 == y1 then break end
        local e2 = 2 * err
        if e2 >= ady then err = err + ady x0 = x0 + sx end
        if e2 <= adx then err = err + adx y0 = y0 + sy end
    end
end

-- Row scratch: the three tables are reused between rows and calls. table.concat gets an explicit
-- limit so leftovers of a longer row stay out.
local schars, sfgs, sbgs = {}, {}, {}

-- A row of cells becomes the three blit strings.
local function blitLine(buf, by, cols)
    local r1, r2, r3 = buf[by + 1], buf[by + 2], buf[by + 3]
    for col = 1, cols do
        local bx = (col - 1) * 2
        local a, b = bx + 1, bx + 2
        local ch, fg, bg = pixel.cell6(r1[a], r1[b], r2[a], r2[b], r3[a], r3[b])
        schars[col] = ch
        sfgs[col] = TOBLIT[fg] or colors.toBlit(fg)
        sbgs[col] = TOBLIT[bg] or colors.toBlit(bg)
    end
    return table.concat(schars, "", 1, cols), table.concat(sfgs, "", 1, cols),
        table.concat(sbgs, "", 1, cols)
end

-- Draws the canvas on a terminal, from cell (ox, oy).
function Canvas:render(t, ox, oy)
    ox, oy = ox or 1, oy or 1
    local buf, cols = self.buf, self.cols
    for row = 1, self.rows do
        local ch, fg, bg = blitLine(buf, (row - 1) * 3, cols)
        t.setCursorPos(ox, oy + row - 1)
        t.blit(ch, fg, bg)
    end
end

-- Freezes the canvas into blit rows: { { text, foreground, background }, ... }. An icon is static,
-- so requantising it on every frame is waste. The cache dies on any set/clear/rect/line (see
-- Canvas:touch).
function Canvas:toBlit()
    if self.blitCache then return self.blitCache end
    local out, buf, cols = {}, self.buf, self.cols
    for row = 1, self.rows do
        local ch, fg, bg = blitLine(buf, (row - 1) * 3, cols)
        out[row] = { ch, fg, bg }
    end
    self.blitCache = out
    return out
end

-- Draws using the cache. Same result as render, without recomputing.
function Canvas:blitTo(t, ox, oy)
    ox, oy = ox or 1, oy or 1
    local rows = self:toBlit()
    for i = 1, #rows do
        t.setCursorPos(ox, oy + i - 1)
        t.blit(rows[i][1], rows[i][2], rows[i][3])
    end
end

-- Builds a canvas from a paintutils image, treating each file pixel as a SUB-pixel. A 102x57 .nfp
-- becomes a full high-resolution screen.
function pixel.fromImage(img, cols, rows, fill)
    local c = pixel.new(cols, rows, fill)
    for y = 1, math.min(#img, c.h) do
        local row = img[y]
        for x = 1, math.min(#row, c.w) do
            if row[x] and row[x] ~= 0 then c:set(x, y, row[x]) end
        end
    end
    return c
end

-- Self-check: the cell encoding is the only place with real logic here.
function pixel.demo()
    local R, W, B = colors.red, colors.white, colors.blue

    local ch, fg, bg = pixel.cell({ R, R, R, R, R, R })
    assert(ch == string.char(128), "a single-colour cell should give character 128")
    assert(bg == R, "wrong background for a uniform cell")

    ch, fg, bg = pixel.cell({ W, R, R, R, R, R })
    assert(ch == string.char(129), "wrong bit for the top-left sub-pixel")
    assert(fg == W and bg == R, "foreground/background swapped")

    -- The bottom-right one rules the background: if it is the odd one, the other 5 light up.
    ch, fg, bg = pixel.cell({ R, R, R, R, R, W })
    assert(bg == W, "the bottom-right sub-pixel must become the background")
    assert(ch == string.char(128 + 31), "the other five should all be lit")
    assert(fg == R, "wrong foreground when the background came from the corner")

    -- Top half in one colour, bottom half in the other.
    ch, fg, bg = pixel.cell({ W, W, R, R, R, R })
    assert(ch == string.char(128 + 1 + 2), "the top row should light bits 1 and 2")

    -- Three colours: the least frequent one is absorbed by the dominant, without crashing.
    ch, fg, bg = pixel.cell({ B, R, R, R, W, R })
    assert(fg ~= bg or fg == R, "quantisation returned a colour outside the two dominant ones")
    assert(#ch == 1 and ch:byte() >= 128 and ch:byte() <= 159, "character outside the teletext range")

    local c = pixel.new(3, 2)
    assert(c.w == 6 and c.h == 6, "wrong buffer size: " .. c.w .. "x" .. c.h)
    c:set(1, 1, W)
    assert(c:get(1, 1) == W, "set/get do not match")
    c:set(999, 999, W)            -- outside the canvas must not crash
    assert(c:get(999, 999) == nil, "get outside the canvas should give nil")
    c:line(1, 1, 6, 1, B)
    assert(c:get(6, 1) == B, "the horizontal line did not reach the end")

    -- Clipping: a line that comes from afar and crosses the screen paints the inner part. Without
    -- the clip this call alone blows the 7 s.
    local big = pixel.new(4, 2, colors.black)      -- 8 x 6 sub-pixels
    big:line(-100000, 3, 100000, 3, colors.red)
    assert(big:get(1, 3) == colors.red and big:get(8, 3) == colors.red,
        "a line crossing the canvas should paint the whole row")
    assert(big:get(1, 1) == colors.black, "the line leaked into another row")

    -- A line fully outside paints nothing, and does not hang either.
    big:line(-50, -50, -10, -10, colors.white)
    big:line(1000, 1000, 2000, 2000, colors.white)
    for y = 1, 6 do
        for x = 1, 8 do
            assert(big:get(x, y) ~= colors.white, "a line outside the screen painted at " .. x .. "," .. y)
        end
    end

    -- Clipping must not touch what already fit: the diagonal still joins both corners.
    local diag = pixel.new(4, 2, colors.black)
    diag:line(1, 1, 8, 6, colors.lime)
    assert(diag:get(1, 1) == colors.lime and diag:get(8, 6) == colors.lime,
        "clipping ate the ends of a line that fit entirely")

    -- Half outside: it starts inside and leaves. The inner part must still be there.
    local half = pixel.new(4, 2, colors.black)
    half:line(4, 3, 400, 3, colors.cyan)
    assert(half:get(4, 3) == colors.cyan and half:get(8, 3) == colors.cyan,
        "the inner half vanished")
    assert(half:get(3, 3) == colors.black, "painted before the start")

    local rows = c:toBlit()
    assert(#rows == c.rows, "toBlit returned the wrong number of lines")
    assert(#rows[1][1] == c.cols, "toBlit line has the wrong width")
    assert(rows == c:toBlit(), "toBlit should return the same cache")
    c:set(2, 2, W)
    assert(rows ~= c:toBlit(), "the toBlit cache must die after a set")
    return true
end

return pixel
