-- High-density icons. Each icon is a 12x12 .nfp in /os/share/icons, where each file pixel is a
-- SUB-pixel: 12x12 sub-pixels = 6 x 4 cells on screen.
--
--   local icons = mosaic.lib("icons")
--   icons.draw(term.current(), "files", 2, 3, theme.desktopBg)
--
-- The background is part of the cache because a sub-pixel cell only takes two colours: the file's
-- transparency must become the colour behind it when the canvas is built.
local pixel = require("lib.pixel")

local icons = {}
icons.DIR = "/os/share/icons"
icons.COLS, icons.ROWS = 6, 4        -- in cells
icons.FALLBACK = "app"

local cache = {}

-- A name with a slash is the path of a .nfp: the icon that came with a program.
function icons.path(name)
    if tostring(name):find("/", 1, true) then return name end
    return icons.DIR .. "/" .. tostring(name) .. ".nfp"
end

function icons.exists(name)
    return fs.exists(icons.path(name))
end

-- Returns the icon canvas, or nil if there is no file.
function icons.get(name, bg)
    if not name then return nil end
    bg = bg or colors.black
    local key = name .. ":" .. bg
    local hit = cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end
    local path = icons.path(name)
    if not fs.exists(path) then cache[key] = false return nil end
    local ok, img = pcall(paintutils.loadImage, path)
    if not ok or type(img) ~= "table" or #img == 0 then cache[key] = false return nil end
    local canvas = pixel.fromImage(img, icons.COLS, icons.ROWS, bg)
    canvas:toBlit()                  -- freeze now: an icon never changes
    cache[key] = canvas
    return canvas
end

-- Draws at (x, y) measured in CELLS. Returns true if it drew.
function icons.draw(t, name, x, y, bg)
    local canvas = icons.get(name, bg) or icons.get(icons.FALLBACK, bg)
    if not canvas then return false end
    canvas:blitTo(t, x, y)
    return true
end

function icons.clearCache() cache = {} end

function icons.demo()
    assert(icons.COLS * 2 == 12 and icons.ROWS * 3 == 12, "the icon grid should give 12x12 sub-pixels")
    if icons.exists("app") then
        local c = icons.get("app", colors.black)
        assert(c, "the fallback icon did not load")
        assert(c.cols == icons.COLS and c.rows == icons.ROWS, "icon canvas has the wrong size")
        assert(icons.get("app", colors.black) == c, "the icon cache did not keep it")
        assert(icons.get("app", colors.white) ~= c, "the background must be part of the cache key")
    end
    assert(icons.get("no-such-icon", colors.black) == nil, "a missing icon should give nil")
    return true
end

return icons
