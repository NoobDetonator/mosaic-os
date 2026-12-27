-- Desktop: the /home/desktop folder drawn as an icon grid. It is a real folder: whatever is inside
-- shows up, and the same operations as Files work here, through lib/fileops.
local ui = mosaic.ui
local theme = mosaic.theme
local registry = mosaic.require("apps.registry")
local fileops = mosaic.lib("fileops")
local programs = mosaic.lib("programs")

local DIR = registry.DESKTOP_DIR

-- An install that lost /home has no folders: create and seed from scratch, or the desktop would
-- open empty with no explanation. reseed instead of seed because seeded.json may have survived the
-- loss, and a plain seed would refuse to recreate what it thinks it already made.
if not fs.isDir(DIR) then
    fs.makeDir(DIR)
    if not fs.isDir(registry.PROGRAMS_DIR) then fs.makeDir(registry.PROGRAMS_DIR) end
    registry.reseed()
end

-- Building the sub-pixel canvas costs 102x57 entries; keep the result by path+size.
local wallCache = nil

local function drawWallpaper(t, w, h)
    local path = settings.get("mosaic.wallpaper")
    if not path or not fs.exists(path) then wallCache = nil return end
    local key = path .. ":" .. w .. "x" .. h
    if not wallCache or wallCache.key ~= key then
        wallCache = { key = key }
        local ok, img = pcall(paintutils.loadImage, path)
        if ok and type(img) == "table" and #img > 0 then
            -- An image larger than the character grid is a high-resolution file: each file pixel
            -- becomes a sub-pixel. Smaller than that is a normal .nfp.
            if #img > h or #(img[1] or {}) > w then
                wallCache.canvas = mosaic.lib("pixel").fromImage(img, w, h, theme.desktopBg)
            else
                wallCache.img = img
            end
        end
    end
    if wallCache.canvas then
        wallCache.canvas:render(t, 1, 1)
    elseif wallCache.img then
        local prev = term.current()
        term.redirect(t)
        paintutils.drawImage(wallCache.img, 1, 1)
        term.redirect(prev)
    end
end

-- About: shows the vector logo, which lib/vector scales to the box. The only place in the OS where
-- the drawing must change size; small icons stay .nfp.
local function showAbout()
    local vector = mosaic.lib("vector")
    local shape = vector.load("/os/share/vectors/logo.lua")
    local v = mosaic.version
    local lines = {
        v.name .. " " .. v.version .. " (" .. v.codename .. ")",
        tostring(_HOST),
        "Computer #" .. os.getComputerID(),
        math.floor(fs.getFreeSpace("/") / 1024) .. " KB free",
    }
    if not shape then ui.msgbox(table.concat(lines, "\n"), "About") return end
    ui.dialog {
        title = "About", w = 40, h = 10,
        build = function(form, dlg)
            form.onDraw = function(_, t)
                t.setBackgroundColor(theme.dialogTitleBg)
                t.setTextColor(theme.dialogTitleFg)
                t.setCursorPos(1, 1)
                t.write(ui.pad(" About", dlg.w))
                vector.draw(t, shape, 2, 3, 6, 4, theme.dialogBg)
            end
            -- ui.text and not label: _HOST has 40 characters ("ComputerCraft 1.101.3 (Minecraft
            -- 1.16.5)") and does not fit beside the logo.
            form:add(ui.text { x = 10, y = dlg.contentY + 1, w = dlg.w - 11, h = dlg.h - 4,
                text = table.concat(lines, "\n"), focusable = false })
            form:add(ui.button { x = dlg.w - 6, y = dlg.h - 1, text = "&OK",
                onClick = function() dlg.close(true) end })
            form.defaultButton = form.widgets[#form.widgets]
        end,
    }
end

local f = ui.form { bg = theme.desktopBg, fg = theme.desktopFg }

f.onDraw = function(_, t)
    local w, h = t.getSize()
    drawWallpaper(t, w, h)
    local label = os.getComputerLabel() or ("Computer #" .. os.getComputerID())
    t.setCursorPos(math.max(1, w - #label), 1)
    t.setBackgroundColor(theme.desktopBg)
    t.setTextColor(theme.desktopFg)
    t.write(label)
end

-- Row 1 is for the computer name; the grid takes the rest and the anchors move it when the screen
-- changes size.
local view = f:add(ui.iconview {
    x = 1, y = 2, w = "fill", h = -1,
    bg = theme.desktopBg, fg = theme.desktopFg,
})

local function refresh(onlyDraw)
    if not onlyDraw then view:setEntries(fileops.entries(DIR), true) end
    f.dirty = true
end

local ctx = {
    dir = DIR,
    desktop = true,
    refresh = refresh,
    extra = {
        { text = "New program", run = function()
            local name = ui.prompt("Program name:", "", "New program")
            if not name or name == "" then return end
            local path, err = programs.create(name)
            if not path then ui.msgbox(err, "New program") return end
            mosaic.emit("apps_changed")
            registry.openEditor(path)
        end },
        { text = "Terminal", run = function() mosaic.shell() end },
        { text = "Settings", run = function()
            mosaic.launchWith({ title = "Settings" }, "/os/apps/settings.lua")
        end },
        { text = "About", run = showAbout },
    },
}

view.onActivate = function(_, entry) fileops.open(entry) end
view.onContext = function(_, entry, _, x, y) fileops.itemMenu(ctx, entry, x, y) end
view.onEmpty = function(_, btn, x, y)
    if btn == 2 then fileops.emptyMenu(ctx, x, y) end
end

f.onEvent = function(_, ev, a)
    if ev == "mosaic:apps_changed" then
        -- A new program in /apps gets a shortcut in Programs without a restart.
        registry.seed()
        refresh()
        return true
    elseif ev == "file_transfer" then
        -- The event carries functions, which cannot be passed as arguments: Install picks it up
        -- from here.
        programs.dropped = programs.readDrop(a)
        registry.open(registry.byId("install"))
        return true
    elseif ev == "disk" then
        mosaic.notify("Disk inserted in " .. tostring(a))
        return true
    elseif ev == "disk_eject" then
        mosaic.notify("Disk removed from " .. tostring(a))
        return true
    elseif ev == "terminate" then
        return true   -- the desktop does not close
    end
end

refresh()
f:run()
