-- Folder window: the same grid as the desktop, for the contents of one folder. Takes the path as an
-- argument (registry.openFolder calls it that way).
local ui = mosaic.ui
local registry = mosaic.require("apps.registry")
local fileops = mosaic.lib("fileops")
local strutil = mosaic.lib("strutil")

local args = { ... }
local dir = "/" .. fs.combine(args[1] or "/home", "")

local function titleFor(path)
    local n = fs.getName(path)
    return n ~= "" and (n:gsub("^%l", string.upper)) or "Disk"
end

-- registry.openFolder already sends the title, but a direct caller (a shortcut to the app) does
-- not, and the window would be called "folder".
mosaic.setTitle(nil, titleFor(dir))

local f = ui.form()

-- Order matters: each anchor only sees widgets already added, so the footer goes in before the grid
-- that stretches down to it.
local footer = f:add(ui.status { bottom = 0 })
local view = f:add(ui.iconview { x = 1, y = 1, w = "fill", fillTo = footer,
    empty = "Empty folder. Right-click to create or paste files here." })

local function refresh(onlyDraw)
    if not onlyDraw then view:setEntries(fileops.entries(dir), true) end
    local n = #(view.entries or {})
    -- The full name of the selected item: only 11 letters fit under the icon.
    local sel = view:getSelected()
    footer.text = string.format(" %s  |  %d %s", strutil.ellipsis(sel and sel.name or dir, 30), n,
        n == 1 and "item" or "items")
    f.dirty = true
end
view.onSelect = function() refresh(true) end

local ctx = { dir = dir, refresh = refresh }

view.onActivate = function(_, entry) fileops.open(entry) end
view.onContext = function(_, entry, _, x, y) fileops.itemMenu(ctx, entry, x, y) end
view.onEmpty = function(_, btn, x, y)
    if btn == 2 then fileops.emptyMenu(ctx, x, y) end
end

f.onEvent = function(_, ev, a)
    if ev == "mosaic:apps_changed" then
        refresh()
    elseif ev == "key" then
        if a == keys.backspace then
            -- Goes up one level in the SAME window; opening another at each level would clutter the
            -- taskbar.
            local parent = "/" .. fs.combine(dir, "..")
            if parent ~= dir then
                dir = parent
                ctx.dir = dir
                mosaic.setTitle(nil, titleFor(dir))
                view.selected = 1
                view.scroll = 0
                refresh()
            end
            return true
        elseif a == keys.f5 then
            refresh()
            return true
        end
    end
end

refresh()
f:run()
