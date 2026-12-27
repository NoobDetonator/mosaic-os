-- File manager.
local ui = mosaic.ui
local theme = mosaic.theme
local fsx = mosaic.lib("fsx")
local strutil = mosaic.lib("strutil")
local registry = mosaic.require("apps.registry")
local fileops = mosaic.lib("fileops")

local dir = ""   -- fs.combine convention: the root is "", never "/"
local f = ui.form()

-- Everything is anchored: the form resolves positions on every size change, and no widget is moved
-- by hand on term_resize.
local pathLabel = f:add(ui.label { x = 1, y = 1, w = "fill", text = "",
    bg = theme.inputBg, fg = theme.inputFg })
local list, status, refresh, open

-- The row goes in before the list: the list's fillTo needs to know where the row starts, and the
-- row only knows after finding out whether it wrapped.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Open", onClick = function() open(list:getSelected()) end },
    { text = "New fo&lder", alt = true, onClick = function()
        local name = ui.prompt("Folder name:", "", "New folder")
        if name and #name > 0 then fs.makeDir(fs.combine(dir, name)) refresh() end
    end },
    { text = "&New file", alt = true, onClick = function()
        local name = ui.prompt("File name:", "new.lua", "New file")
        if name and #name > 0 then
            local path = fs.combine(dir, name)
            if not fs.exists(path) then fsx.write(path, "") end
            mosaic.launchWith({ title = "Editor" }, "/rom/programs/edit.lua", path)
            refresh()
        end
    end },
    { text = "&Go to", alt = true, onClick = function()
        local p = ui.prompt("Path:", "/" .. dir, "Go to")
        if p then
            local clean = p:gsub("^/", "")
            if fs.isDir(clean) then dir = clean refresh() else ui.msgbox("Folder not found.", "Oops") end
        end
    end },
} })

status = f:add(ui.status { above = bar })

-- ---------------------------------------------------------------- sidebar
-- Fixed places and disks, as in Explorer. It goes in BEFORE the panel: the panel's fillTo only sees
-- widgets already added.
local SIDE_W = 13
local sideWanted = true    -- F9 turns it on and off

-- Below 46 columns the sidebar eats half the screen and the panel becomes useless, so it hides by
-- itself.
local function sideVisible(W)
    return sideWanted and W >= 46
end

local PLACES = {
    { name = "Home", path = "home" },
    { name = "Desktop", path = "home/desktop" },
    { name = "Programs", path = "home/programs" },
    { name = "Downloads", path = "home/downloads" },
    { name = "Images", path = "home/images" },
    { name = "Documents", path = "home/documents" },
    { name = "Apps", path = "apps" },
}

local side = f:add(ui.list { x = 1, y = 2, w = SIDE_W, fillTo = status, activateOnClick = true })
side.onLayout = function(self, W) self.visible = sideVisible(W) end

local function sideItems()
    local items = { { header = true, text = " Places" } }
    for _, p in ipairs(PLACES) do
        items[#items + 1] = { text = " " .. p.name, path = p.path }
    end
    items[#items + 1] = { separator = true }
    items[#items + 1] = { header = true, text = " Disks" }
    items[#items + 1] = { text = " Disk /", path = "" }
    -- hal.drives() also returns empty drives; only a mounted disk opens.
    for _, d in ipairs(mosaic.lib("hal").drives()) do
        if d.present and d.mount then
            items[#items + 1] = { text = " " .. strutil.ellipsis(d.label or "Floppy", SIDE_W - 2),
                                  path = d.mount:gsub("^/", ""), mount = d.mount }
        end
    end
    return items
end

list = f:add(ui.list {
    x = 1, y = 2, w = "fill", fillTo = status,
    render = function(item)
        if item.up then return " .. (back)" end
        local mark = item.isDir and "/" or " "
        local size = item.isDir and "" or strutil.bytes(item.size)
        local width = list.w
        local name = strutil.ellipsis(item.name, width - #size - 4)
        return mark .. strutil.pad(name, width - #size - 3) .. size
    end,
})

-- The panel takes what the sidebar leaves. An anchor alone cannot do it because x changes too: when
-- the sidebar hides, the panel starts at column 1 again.
list.onLayout = function(self, W)
    self.x = sideVisible(W) and (SIDE_W + 1) or 1
    self.w = math.max(4, W - self.x + 1)
end

side.onActivate = function(_, item)
    if not item or not item.path then return end
    if not fs.isDir(item.path) and item.path ~= "" then
        ui.msgbox("That folder does not exist:\n/" .. item.path, "Places")
        return
    end
    dir = item.path
    refresh()
end

-- fileops ctx: it is how the desktop, the folder window and this app share the same menus and
-- actions.
local ctx = { dir = dir, refresh = function(onlyDraw) refresh(true, onlyDraw) end }

function refresh(keep, onlyDraw)
    ctx.dir = dir
    if onlyDraw then f.dirty = true return end
    side:setItems(sideItems(), true)
    local items = {}
    if dir ~= "" then items[1] = { up = true, name = "..", path = fs.getDir(dir), isDir = true } end
    -- fileops.entries and not fsx.listDetailed: it resolves the friendly .lnk name and gives the
    -- `spec`, which the context menu uses to know it is a shortcut.
    for _, it in ipairs(fileops.entries(dir)) do items[#items + 1] = it end
    list:setItems(items, keep)
    pathLabel.text = " /" .. dir
    status.text = string.format(" %d items | %s free", #items - (items[1] and items[1].up and 1 or 0),
        strutil.bytes(fs.getFreeSpace("/")))
    f.dirty = true
end

function open(item, x, y)
    if not item then return end
    if item.isDir then
        dir = item.path
        refresh()
        return
    end
    registry.openFile(item.path, x, y)
end

list.onActivate = function(_, item) open(item) end

-- The menus are fileops' own, the same as on the desktop and in folder windows.
list.onContext = function(_, item, _, lx, ly)
    if not item or item.up then return end
    fileops.itemMenu(ctx, item, list.x + lx - 1, list.y + ly - 1)
end

list.onEmpty = function(_, btn, lx, ly)
    if btn == 2 then fileops.emptyMenu(ctx, list.x + lx - 1, list.y + ly - 1) end
end

-- File keys. Ctrl+X/C/V are free; the ones CC grabs are Ctrl+T, Ctrl+R and Ctrl+S.
local function selected()
    local it = list:getSelected()
    if it and not it.up then return it end
end

f.onEvent = function(_, ev, code)
    if ev == "key" and mosaic.ctrlHeld() then
        local it = selected()
        if code == keys.x and it then mosaic.lib("clip").cut(it.path) return true
        elseif code == keys.c and it then mosaic.lib("clip").copy(it.path) return true
        elseif code == keys.v then
            if fileops.paste(dir) then refresh(true) end
            return true
        end
    elseif ev == "key" and code == keys.f2 then
        local it = selected()
        if it and fileops.rename(it) then refresh(true) end
        return true
    elseif ev == "key" and code == keys.delete then
        local it = selected()
        if it and fileops.remove(it) then refresh(true) end
        return true
    elseif ev == "key" and code == keys.backspace and dir ~= "" then
        dir = fs.getDir(dir)
        refresh()
        return true
    elseif ev == "key" and code == keys.f9 then
        sideWanted = not sideWanted
        f:layout()
        f.dirty = true
        return true
    elseif ev == "key" and code == keys.f5 then
        refresh(true)
        return true
    elseif ev == "disk" or ev == "disk_eject" then
        -- A disk went in or out: the sidebar changes. If you were INSIDE what was ejected, staying
        -- there is a dead end, so go home.
        if ev == "disk_eject" and dir ~= "" and not fs.isDir(dir) then dir = "home" end
        refresh(true)
        return true
    elseif ev == "term_resize" then
        refresh(true)   -- the form already moved everything; only the footer text changes here
        return true
    end
end

refresh()
f:run()
