-- Drawing primitives for the chrome: the Windows 95 3D relief.
--
-- The idea of Win95 is to simulate light from the top left. A "raised" button has a light edge on
-- top/left and a dark one on bottom/right; when pressed the edges swap and it seems to sink. A text
-- field is always "sunken".
--
-- Two thicknesses:
--   * full cell (`frame`/`bevel`) for large chrome, where there is room;
--   * half cell (`caps`) for one-line widgets, using the teletext character \149, which
--     splits the cell into two exact vertical halves. The button already spent one padding
--     cell on each side, so the relief costs no text width.
--
-- A limit for everything here: a cell with a teletext character takes 2 colours and no text. That
-- is why the relief never enters a cell that holds a letter.
local theme = require("kernel.theme")

local draw = {}

-- Left half lit (bits top-left + mid-left + bottom-left = 1+4+16 = 21).
draw.HALF = string.char(128 + 21)

function draw.fill(t, x, y, w, h, bg)
    if w < 1 or h < 1 then return end
    t.setBackgroundColor(bg)
    local line = string.rep(" ", w)
    for i = 0, h - 1 do
        t.setCursorPos(x, y + i)
        t.write(line)
    end
end

function draw.hline(t, x, y, w, bg) draw.fill(t, x, y, w, 1, bg) end
function draw.vline(t, x, y, h, bg) draw.fill(t, x, y, 1, h, bg) end

-- One-cell frame, without filling the inside. Corners are a compromise: the top-right cell wants
-- two colours at once and only one fits. The original Win95 solves it the same way.
function draw.frame(t, x, y, w, h, topLeft, bottomRight)
    if w < 2 or h < 2 then return end
    draw.hline(t, x, y, w - 1, topLeft)                    -- top
    draw.vline(t, x, y, h - 1, topLeft)                    -- left
    draw.hline(t, x + 1, y + h - 1, w - 1, bottomRight)    -- bottom
    draw.vline(t, x + w - 1, y, h, bottomRight)            -- right
end

-- raised = light on top/left. Sunken inverts it.
function draw.bevel(t, x, y, w, h, raised)
    if raised then
        draw.frame(t, x, y, w, h, theme.highlight, theme.darkShadow)
    else
        draw.frame(t, x, y, w, h, theme.shadow, theme.highlight)
    end
end

-- Half-cell relief at the ends of a one-line widget. `face` is the widget's own background, so the
-- other half of the cell blends into it.
function draw.caps(t, x, y, w, face, raised)
    if w < 2 then return end
    -- A half cell is proportionally much thicker than Win95's 1 pixel, so the dark edge uses the
    -- shadow gray and not black: in black it would look like a bar.
    local left = raised and theme.highlight or theme.shadow
    local right = raised and theme.shadow or theme.highlight
    local f = colors.toBlit(face)
    t.setCursorPos(x, y)
    t.blit(draw.HALF, colors.toBlit(left), f)      -- left half lit = left edge
    t.setCursorPos(x + w - 1, y)
    t.blit(draw.HALF, f, colors.toBlit(right))     -- background on the left half = right edge
end

-- Thin grouping frame, like the Win95 group box: an etched line around fields of the same subject,
-- with the title riding the top border.
--
-- Uses the MIDDLE third of the cell horizontally and half of it vertically, because a full-cell
-- frame here would weigh as much as the window itself.
draw.RULE = string.char(128 + 4 + 8)   -- middle third lit

function draw.etched(t, x, y, w, h, face, title)
    if w < 2 or h < 2 then return end
    local line = colors.toBlit(theme.shadow)
    local bg = colors.toBlit(face)
    -- top and bottom borders
    t.setCursorPos(x, y)
    t.blit(string.rep(draw.RULE, w), string.rep(line, w), string.rep(bg, w))
    t.setCursorPos(x, y + h - 1)
    t.blit(string.rep(draw.RULE, w), string.rep(line, w), string.rep(bg, w))
    -- sides
    for i = 1, h - 2 do
        t.setCursorPos(x, y + i)
        t.blit(draw.HALF, line, bg)
        t.setCursorPos(x + w - 1, y + i)
        t.blit(draw.HALF, bg, line)
    end
    if title and title ~= "" then
        local label = " " .. title .. " "
        label = label:sub(1, math.max(0, w - 2))
        t.setCursorPos(x + 1, y)
        t.setBackgroundColor(face)
        t.setTextColor(theme.faceFg)
        t.write(label)
    end
end

-- One-column scroll bar: `total` items, `visible` of them on screen, starting at `pos`.
function draw.scrollbar(t, x, y, h, total, visible, pos)
    if total <= visible then return end
    local barH = math.max(1, math.floor(h * visible / total))
    local barY = math.floor(pos / (total - visible) * (h - barH) + 0.5)
    for i = 0, h - 1 do
        t.setCursorPos(x, y + i)
        t.setBackgroundColor((i >= barY and i < barY + barH) and theme.face or theme.shadow)
        t.write(" ")
    end
end

-- A thin line around a window or menu, only where it touches something of the SAME colour. Over the
-- desktop there is no line; a gray window over a gray window gets one, or the two become a single
-- blob. It uses the cells outside, to take no column from the program, and only empty ones: letters
-- of the window behind stay whole.
local THIRD_TOP = string.char(128 + 1 + 2)          -- top third lit
local THIRD_LOW = string.char(128 + 1 + 2 + 4 + 8)  -- only the bottom third is background

function draw.edge(t, x, y, w, h, maxY)
    if not t.getLine then return end                -- a monitor does not say what is on screen
    local W, H = t.getSize()
    H = math.min(H, maxY or H)
    local line = colors.toBlit(theme.shadow)
    local r, l = x + w, x - 1
    for py = math.max(1, y), math.min(y + h - 1, H) do
        local text, _, bg = t.getLine(py)
        local c = bg:sub(r, r)
        if r > 1 and r <= W and c == bg:sub(r - 1, r - 1) and text:sub(r, r) == " " then
            t.setCursorPos(r, py)
            t.blit(draw.HALF, line, c)
        end
        c = bg:sub(l, l)
        if l >= 1 and c == bg:sub(x, x) and text:sub(l, l) == " " then
            t.setCursorPos(l, py)
            t.blit(draw.HALF, c, line)
        end
    end
    local x1, x2 = math.max(1, x), math.min(W, x + w - 1)
    local function horizontal(outer, inner, char, inverted)
        if outer < 1 or outer > H or inner < 1 or inner > H then return end
        local text, fg, bg = t.getLine(outer)
        local _, _, own = t.getLine(inner)
        local a, b, c = {}, {}, {}
        for i = x1, x2 do
            local k = bg:sub(i, i)
            local same = k == own:sub(i, i) and text:sub(i, i) == " "
            a[#a + 1] = same and char or text:sub(i, i)
            b[#b + 1] = same and (inverted and k or line) or fg:sub(i, i)
            c[#c + 1] = same and inverted and line or k
        end
        t.setCursorPos(x1, outer)
        t.blit(table.concat(a), table.concat(b), table.concat(c))
    end
    horizontal(y - 1, y, THIRD_LOW, true)
    horizontal(y + h, y + h - 1, THIRD_TOP, false)
end

-- Self-check: run with `require("kernel.draw").demo()`.
function draw.demo()
    assert(#draw.HALF == 1, "HALF must be a single character")
    assert(draw.HALF:byte() == 149, "HALF should be 149, got " .. draw.HALF:byte())
    local calls = {}
    local fake = {
        setBackgroundColor = function() end,
        setTextColor = function() end,
        setCursorPos = function(x, y) calls[#calls + 1] = { x, y } end,
        write = function() end,
        blit = function() end,
    }
    draw.frame(fake, 1, 1, 4, 3)
    assert(#calls > 0, "frame drew nothing")
    calls = {}
    draw.frame(fake, 1, 1, 1, 1)
    assert(#calls == 0, "frame must not draw in an area smaller than 2x2")
    assert(draw.RULE:byte() == 140, "wrong rule character: " .. draw.RULE:byte())
    calls = {}
    draw.etched(fake, 1, 1, 10, 4, colors.lightGray, "Title")
    assert(#calls > 0, "etched drew nothing")
    calls = {}
    draw.etched(fake, 1, 1, 1, 1, colors.lightGray)
    assert(#calls == 0, "etched must not draw in an area smaller than 2x2")
    return true
end

return draw
