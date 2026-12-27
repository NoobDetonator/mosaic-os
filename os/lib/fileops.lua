-- File operations and context menus, in one place.
--
-- The desktop, the folder window and Files do the same things with the same names; with a copy
-- each, three equal menus would drift apart one at a time.
local fsx = require("lib.fsx")
local shortcut = require("lib.shortcut")
local clip = require("lib.clip")
local props = require("lib.props")
local registry = require("apps.registry")

local fileops = {}
fileops.DESKTOP_DIR = registry.DESKTOP_DIR

-- Folder entries ready for ui.iconview or for a list.
local short = {}
for _, a in ipairs(registry.builtin) do short[a.name] = a.short end

function fileops.entries(dir)
    local out = {}
    for _, it in ipairs(fsx.listDetailed(dir)) do
        local spec = shortcut.read(it.path)
        local name = shortcut.displayName(it.path, spec)
        out[#out + 1] = {
            name = name, short = spec and short[name],
            icon = shortcut.iconFor(it.path, it.isDir, spec),
            path = it.path, isDir = it.isDir, size = it.size, readOnly = it.readOnly, spec = spec,
        }
    end
    return out
end

function fileops.open(entry, x, y)
    if not entry then return end
    registry.openFile(entry.path, x, y)
end

-- ---------------------------------------------------------------- actions
-- All of them return true when they touched the disk, so the app knows it must reload.

function fileops.newFolder(dir)
    local ui = mosaic.ui
    local name = ui.prompt("Folder name:", "", "New folder")
    if not name or name == "" then return false end
    local path = "/" .. fs.combine(dir, shortcut.sanitize(name))
    if fs.exists(path) then ui.msgbox("Something with that name already exists.", "Oops") return false end
    local ok, err = pcall(fs.makeDir, path)
    if not ok then ui.msgbox(tostring(err), "Error") return false end
    return true
end

function fileops.newFile(dir)
    local ui = mosaic.ui
    local name = ui.prompt("File name:", "new.lua", "New file")
    if not name or name == "" then return false end
    local path = "/" .. fs.combine(dir, shortcut.sanitize(name))
    if not fs.exists(path) then fsx.write(path, "") end
    registry.openEditor(path)
    return true
end

function fileops.newShortcut(dir)
    local ui = mosaic.ui
    local p = ui.prompt("Path of the program or folder:", "/apps/", "New shortcut")
    if not p or p == "" then return false end
    local target = "/" .. fs.combine(p, "")
    if not fs.exists(target) then ui.msgbox("Does not exist: " .. target, "Oops") return false end
    local suggestion = fs.getName(target):gsub("%.lua$", "")
    local name = ui.prompt("Shortcut name:", suggestion, "New shortcut")
    if not name or name == "" then return false end
    local made, err = shortcut.create(dir, { name = name, path = target })
    if not made then ui.msgbox(tostring(err), "Error") return false end
    return true
end

function fileops.rename(entry)
    local ui = mosaic.ui
    local fresh = ui.prompt("New name:", entry.name, "Rename")
    if not fresh or fresh == "" or fresh == entry.name then return false end
    local dir = fs.getDir(entry.path)

    if entry.spec then
        -- Shortcut: the shown name and the file name change together, or the desktop would start
        -- lying about what is there.
        entry.spec.name = fresh
        if not shortcut.write(entry.path, entry.spec) then
            ui.msgbox("Could not save the shortcut.", "Error")
            return false
        end
        local target = fsx.uniqueName("/" .. fs.combine(dir, shortcut.sanitize(fresh) .. shortcut.EXT))
        if target ~= "/" .. fs.combine(entry.path, "") then
            local ok, err = pcall(fs.move, entry.path, target)
            if not ok then ui.msgbox(tostring(err), "Error") return false end
        end
        return true
    end

    local target = "/" .. fs.combine(dir, shortcut.sanitize(fresh))
    if fs.exists(target) then ui.msgbox("Something with that name already exists.", "Oops") return false end
    local ok, err = pcall(fs.move, entry.path, target)
    if not ok then ui.msgbox(tostring(err), "Error") return false end
    return true
end

function fileops.remove(entry)
    local ui = mosaic.ui
    local what = entry.spec and "the shortcut" or (entry.isDir and "the folder" or "the file")
    if not ui.confirm("Delete " .. what .. " " .. entry.name .. "?", "Confirm") then return false end
    local ok, err = pcall(fs.delete, entry.path)
    if not ok then ui.msgbox(tostring(err), "Error") return false end
    return true
end

-- Creates a shortcut on the desktop. `spec` is the ready shortcut table.
function fileops.toDesktop(spec)
    local ui = mosaic.ui
    if not fs.isDir(fileops.DESKTOP_DIR) then fs.makeDir(fileops.DESKTOP_DIR) end
    local made, err = shortcut.create(fileops.DESKTOP_DIR, spec)
    if not made then ui.msgbox(tostring(err or "?"), "Error") return false end
    mosaic.notify("Shortcut created on the desktop")
    mosaic.emit("apps_changed")
    return true
end

-- Shortcut to a folder entry: if it already is a shortcut, copy its target instead of making a
-- shortcut to a shortcut.
function fileops.entryToDesktop(entry)
    local spec = entry.spec
    if spec then
        return fileops.toDesktop({ name = spec.name or entry.name, app = spec.app,
            path = spec.path, args = spec.args, icon = spec.icon })
    end
    return fileops.toDesktop({ name = entry.name, path = "/" .. fs.combine(entry.path, "") })
end

function fileops.paste(dir)
    local ui = mosaic.ui
    if not clip.has() then return false end
    local busy = #clip.paths > 1 and ui.busy("Pasting", "") or nil
    local ok, err = clip.paste(dir, busy and function(i, n, name) busy.set(i / n, name) end or nil)
    if busy then busy.close() end
    if not ok then ui.msgbox(tostring(err), "Paste") return false end
    return true
end

-- ---------------------------------------------------------------- menus
-- ctx = { dir = , refresh = function, desktop = bool, extra = { {text=, run=}, ... } }

function fileops.itemMenu(ctx, entry, x, y)
    local ui = mosaic.ui
    if not entry then return end
    local acts = {}
    local function add(text, run) acts[#acts + 1] = { text = text, run = run } end

    add("Open", function() fileops.open(entry, x, y) end)
    if not entry.isDir and not entry.spec then
        add("Open with...", function() registry.openWith(entry.path, x, y) end)
    end
    if entry.isDir and clip.has() then
        add("Paste in here", function() if fileops.paste(entry.path) then ctx.refresh() end end)
    end
    add("Cut", function() clip.cut(entry.path) end)
    add("Copy", function() clip.copy(entry.path) end)
    if not ctx.desktop then
        add("Shortcut on the desktop", function() fileops.entryToDesktop(entry) end)
    end
    add("Rename", function() if fileops.rename(entry) then ctx.refresh() end end)
    add("Delete", function() if fileops.remove(entry) then ctx.refresh() end end)
    add("Properties", function() props.show(entry.path, entry.spec) end)

    local idx = ui.menu(acts, x, y, 24, { maxH = #acts })
    ctx.refresh(true)
    if idx then acts[idx].run() end
end

function fileops.emptyMenu(ctx, x, y)
    local ui = mosaic.ui
    local acts = {}
    local function add(text, run) acts[#acts + 1] = { text = text, run = run } end

    add("New folder", function() if fileops.newFolder(ctx.dir) then ctx.refresh() end end)
    add("New file", function() if fileops.newFile(ctx.dir) then ctx.refresh() end end)
    add("New shortcut", function() if fileops.newShortcut(ctx.dir) then ctx.refresh() end end)
    if clip.has() then
        add("Paste (" .. clip.describe() .. ")", function() if fileops.paste(ctx.dir) then ctx.refresh() end end)
    end
    add("Update", function() ctx.refresh() end)
    for _, e in ipairs(ctx.extra or {}) do acts[#acts + 1] = e end

    local idx = ui.menu(acts, x, y, 22, { maxH = #acts })
    ctx.refresh(true)
    if idx then acts[idx].run() end
end

function fileops.demo()
    local dir = "/os/var/fileopsdemo"
    if fs.exists(dir) then fs.delete(dir) end
    fs.makeDir(dir)
    fsx.write(dir .. "/note.txt", "hi")
    fs.makeDir(dir .. "/folder")
    assert(shortcut.create(dir, { name = "Shortcut", app = "files" }), "the test shortcut was not created")

    local list = fileops.entries(dir)
    assert(#list == 3, "there should be three entries, got " .. #list)
    local byName = {}
    for _, e in ipairs(list) do byName[e.name] = e end
    assert(byName["folder"] and byName["folder"].icon == "folder", "a folder without the folder icon")
    assert(byName["note.txt"] and byName["note.txt"].icon == "file", "a txt without the generic icon")
    assert(byName["Shortcut"], "the shortcut should show the name stored inside it, without .lnk")
    assert(byName["Shortcut"].spec.app == "files", "the shortcut target was not read")
    assert(byName["Shortcut"].icon == "files", "the shortcut should use the app icon")

    fs.delete(dir)
    return true
end

return fileops
