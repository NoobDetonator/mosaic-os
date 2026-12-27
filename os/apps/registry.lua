-- App registry: what shows in the Start menu, what each file type opens, and the seeding of the
-- default folders (desktop and Programs).
--
-- User apps: whatever is in /apps (lib/programs) joins by itself and gets a shortcut in Programs.
local shortcut = require("lib.shortcut")
local programs = require("lib.programs")
local fsx = require("lib.fsx")

local registry = {}

-- `short` is the name under the icon when the full one does not fit its 11 columns. `desktop =
-- true` means "seed the shortcut on the desktop"; the rest goes to Programs.
registry.builtin = {
    { id = "terminal", name = "Terminal", icon = ">_", color = colors.black, desktop = true, action = "shell" },
    { id = "files", name = "Files", icon = "[]", color = colors.yellow, desktop = true, path = "/os/apps/files.lua" },
    { id = "editor", name = "Editor", icon = "Ed", color = colors.orange, path = "/os/apps/editor.lua" },
    { id = "netcenter", name = "Network", icon = "()", color = colors.green, path = "/os/apps/netcenter.lua" },
    { id = "periph", name = "Peripherals", icon = "Pf", color = colors.purple, path = "/os/apps/periph.lua" },
    { id = "taskman", name = "Tasks", icon = "Tk", color = colors.red, path = "/os/apps/taskman.lua" },
    { id = "settings", name = "Settings", icon = "Se", color = colors.gray, desktop = true, path = "/os/apps/settings.lua" },
    { id = "help", name = "Help", icon = "?", color = colors.lightBlue, desktop = true, path = "/os/apps/help.lua", w = 50, h = 17 },
    { id = "notes", name = "Notes", icon = "No", color = colors.lime, path = "/os/apps/notes.lua" },
    { id = "calc", name = "Calculator", icon = "+-", color = colors.cyan, path = "/os/apps/calc.lua", w = 50, h = 17 },
    { id = "clock", name = "Clock", icon = "()", color = colors.blue, path = "/os/apps/clock.lua", w = 26, h = 10 },
    -- Wider than the default window: a YouTube song title is long, and cut in half you cannot tell
    -- what is queued.
    { id = "music", name = "Music", icon = "Mu", color = colors.magenta, path = "/os/apps/music.lua", w = 46, h = 14 },
    { id = "remote", name = "Remote control", short = "Remote", icon = "Rm", color = colors.magenta, path = "/os/apps/remote.lua" },
    -- 66 columns is what the whole row measures (mark, id, name, kind, version, state, fuel). Below
    -- 64 the app switches to the short layout and version and fuel disappear.
    { id = "cluster", name = "Cluster", icon = "Cl", color = colors.cyan, path = "/os/apps/cluster.lua", w = 66, h = 18 },
    { id = "install", name = "Install", icon = "+", color = colors.green, desktop = true, path = "/os/apps/install.lua", w = 48, h = 16 },
    { id = "pkg", name = "Update OS", short = "Update", icon = "Up", color = colors.brown, path = "/os/apps/pkg.lua" },
    { id = "paint", name = "Paint", icon = "Pt", color = colors.pink, path = "/rom/programs/fun/advanced/paint.lua", args = { "/home/drawing.nfp" } },
    { id = "lua", name = "Lua REPL", icon = "Lu", color = colors.lightGray, path = "/rom/programs/lua.lua" },
}

-- Which app opens each extension.
registry.assoc = {
    nfp = { id = "paint" },
    nft = { id = "paint" },
    lua = { ask = true },              -- asks Run or Edit
    txt = { id = "editor" }, md = { id = "editor" }, json = { id = "editor" },
    cfg = { id = "editor" }, log = { id = "editor" }, lst = { id = "editor" },
}

registry.FOLDER_APP = "/os/apps/folder.lua"
registry.EDITOR = "/rom/programs/edit.lua"

registry.DESKTOP_DIR = "/home/desktop"
registry.PROGRAMS_DIR = "/home/programs"
registry.SEED_FILE = "/os/var/seeded.json"

function registry.all()
    local out = {}
    for _, a in ipairs(registry.builtin) do
        if a.action or fs.exists(a.path) then out[#out + 1] = a end
    end
    for _, p in ipairs(programs.list()) do
        out[#out + 1] = { id = "user:" .. p.id, name = p.name, icon = p.name:sub(1, 2),
            color = colors.white, path = p.path, w = p.meta.w, h = p.meta.h }
    end
    return out
end

function registry.byId(id)
    if not id then return nil end
    for _, a in ipairs(registry.all()) do if a.id == id then return a end end
    return nil
end

function registry.open(app)
    if not app then return end
    if app.action == "shell" then return mosaic.shell() end
    if app.path then
        -- However it was opened, a program that starts with the computer comes back after an error.
        return mosaic.launchWith({ title = app.name, w = app.w, h = app.h,
            keep = function() return registry.startsUp(app) end }, app.path, table.unpack(app.args or {}))
    end
end

-- ---------------------------------------------------------------- starting with the computer
-- mosaic.autostart is a list of app ids; the path of a file also works.
local function autostart() return settings.get("mosaic.autostart") or {} end

function registry.startsUp(app)
    for _, v in ipairs(autostart()) do if v == app.id or v == app.path then return true end end
    return false
end

function registry.setStartup(app, on)
    local new = {}
    for _, v in ipairs(autostart()) do if v ~= app.id and v ~= app.path then new[#new + 1] = v end end
    if on then new[#new + 1] = app.id end
    settings.set("mosaic.autostart", new)
    settings.save()
end

function registry.startAll()
    for _, v in ipairs(autostart()) do
        local app
        for _, a in ipairs(registry.all()) do if a.id == v or a.path == v then app = a end end
        if app then registry.open(app)
        elseif fs.exists(v) then mosaic.launchWith({ keep = true }, v) end
    end
end

function registry.openFolder(path)
    local clean = "/" .. fs.combine(path, "")
    local name = fs.getName(clean)
    -- The default window is 70% of the screen and the grid is 12x5 per icon: Programs used to open
    -- showing 4 of its 12 programs. This size gives 4 columns by 3 rows at both 51x19 and 80x30.
    local W, H = mosaic.screenSize()
    return mosaic.launchWith({
        title = name ~= "" and name or "Disk",
        w = math.max(26, math.min(W - 2, 50)),
        h = math.max(11, math.min(H - 3, 19)),
    }, registry.FOLDER_APP, clean)
end

function registry.openEditor(path)
    return mosaic.launchWith({ title = "Editor" }, registry.EDITOR, path)
end

-- Opens whatever is at the path: folder, shortcut or file. (x, y) is only so the Run/Edit menu of a
-- .lua opens where the user clicked.
function registry.openFile(path, x, y)
    local ui = mosaic.ui
    local clean = "/" .. fs.combine(path, "")
    if not fs.exists(clean) then ui.msgbox("That item no longer exists.", "Oops") return end
    if fs.isDir(clean) then return registry.openFolder(clean) end

    local spec = shortcut.read(clean)
    if spec then return registry.openShortcut(spec, x, y) end

    local ext = clean:lower():match("%.([^.]+)$") or ""
    local a = registry.assoc[ext]
    if a and a.ask then
        local choices = { { text = "Run" }, { text = "Edit" }, { text = "Cancel" } }
        local idx = ui.menu(choices, x or 4, y or 4, 14)
        if idx == 1 then return mosaic.launch(clean)
        elseif idx == 2 then return registry.openEditor(clean) end
        return
    end
    if a and a.id then
        local app = registry.byId(a.id)
        if app and app.path and fs.exists(app.path) then
            return mosaic.launchWith({ title = app.name }, app.path, clean)
        end
    end
    return registry.openEditor(clean)
end

function registry.openShortcut(spec, x, y)
    local ui = mosaic.ui
    if spec.app then
        local app = registry.byId(spec.app)
        if not app then ui.msgbox("The program of this shortcut no longer exists.", "Shortcut") return end
        return registry.open(app)
    end
    if not spec.path then ui.msgbox("This shortcut has no target.", "Shortcut") return end
    local target = "/" .. fs.combine(spec.path, "")
    if not fs.exists(target) then ui.msgbox("The shortcut target is gone:\n" .. target, "Shortcut") return end
    if fs.isDir(target) then return registry.openFolder(target) end
    if spec.args and #spec.args > 0 then
        return mosaic.launchWith({ title = spec.name or fs.getName(target) }, target,
            table.unpack(spec.args))
    end
    return registry.openFile(target, x, y)
end

-- "Open with" menu.
function registry.openWith(path, x, y)
    local ui = mosaic.ui
    local clean = "/" .. fs.combine(path, "")
    local opts = {
        { text = "Editor", run = function() registry.openEditor(clean) end },
        { text = "Paint", run = function()
            local app = registry.byId("paint")
            if app then mosaic.launchWith({ title = "Paint" }, app.path, clean) end
        end },
        { text = "Run as a program", run = function() mosaic.launch(clean) end },
    }
    local idx = ui.menu(opts, x or 4, y or 4, 24)
    if idx then opts[idx].run() end
end

-- ---------------------------------------------------------------- seeding
-- Creates the default shortcuts once per id. What you delete does not come back on the next update:
-- /os/var/seeded.json keeps who was seeded, not who exists now.
function registry.seed()
    local seeded = fsx.readJSON(registry.SEED_FILE, {}) or {}
    local changed = false
    -- A program that left the disk takes its shortcuts along and is forgotten, so the shortcut
    -- comes back if it is reinstalled.
    local here, all = { __programs = true }, registry.all()
    for _, a in ipairs(all) do here[a.id] = true end
    local gone = {}
    for id in pairs(seeded) do if not here[id] then gone[#gone + 1] = id end end
    for _, id in ipairs(gone) do
        for _, dir in ipairs({ registry.DESKTOP_DIR, registry.PROGRAMS_DIR }) do
            for _, name in ipairs(fs.isDir(dir) and fs.list(dir) or {}) do
                local spec = shortcut.read(dir .. "/" .. name)
                if spec and spec.app == id then fs.delete(dir .. "/" .. name) end
            end
        end
        registry.setStartup({ id = id }, false)
        seeded[id] = nil
        changed = true
    end
    local function put(id, dir, spec)
        if seeded[id] then return end
        if fs.isDir(dir) and shortcut.create(dir, spec) then
            seeded[id] = true
            changed = true
        end
    end

    put("__programs", registry.DESKTOP_DIR,
        { name = "Programs", path = registry.PROGRAMS_DIR, icon = "folder" })
    local sh = mosaic and mosaic.proc.parentShell
    for _, a in ipairs(all) do
        put(a.id, a.desktop and registry.DESKTOP_DIR or registry.PROGRAMS_DIR,
            { name = a.name, app = a.id })
        -- An installed program is also a Terminal command, without taking the name of an existing
        -- one.
        local cmd = a.id:match("^user:(.+)")
        if cmd and sh and not sh.resolveProgram(cmd) then sh.setAlias(cmd, a.path) end
    end

    if changed then fsx.writeJSON(registry.SEED_FILE, seeded) end
    return changed
end

-- Starting over: forgets what was seeded and seeds again. Only for when the WHOLE desktop folder is
-- gone; deleting a single shortcut stays final, on purpose.
function registry.reseed()
    if fs.exists(registry.SEED_FILE) then fs.delete(registry.SEED_FILE) end
    return registry.seed()
end

return registry
