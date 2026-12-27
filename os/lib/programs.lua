-- The user's programs: read, install, update and remove.
--
-- They live in /apps, OUTSIDE /os: updating or reinstalling the system never touches them. A
-- program is one file (/apps/x.lua) or, when it brings more along, a folder (/apps/x/x.lua + the
-- rest).
--
-- What it is comes written at the top of the file itself, in comments. Everything is optional:
--
--   -- @name    Farm                           name in the menu and window
--   -- @version 1.2
--   -- @author  Someone
--   -- @about   Turns the crops on and off
--   -- @window  40x14                          window size
--   -- @icon    farm.nfp                       a 12x12 file of the program, or a system icon name
--   -- @files   farm.nfp, lib/water.lua        what else to download, relative to the link's folder
--   -- @link    https://.../farm.lua           where to update from
--   -- @startup yes                            asks, on install, to open with the computer
--
-- An expected failure (wrong link, full disk) comes back as `nil, reason`; nothing here raises.
local fsx = require("lib.fsx")
local httpx = require("lib.httpx")
local icons = require("lib.icons")

local programs = {}
programs.DIR = "/apps"
programs.LINKS = "/apps/links.json"      -- { [id] = link }: where each one was installed from

-- Root files that belong to the computer, not loose programs.
local SYSTEM = { ["startup"] = true, ["startup.lua"] = true, ["startup.old.lua"] = true, ["install.lua"] = true }

-- ---------------------------------------------------------------- header
function programs.meta(source)
    local meta = { files = {} }
    for line in (source .. "\n"):gmatch("(.-)\r?\n") do
        if line:match("%S") and not line:match("^%s*%-%-") then break end
        local key, value = line:match("^%s*%-%-+%s*@(%a+)%s+(.-)%s*$")
        if key == "files" then
            for f in value:gmatch("[^,%s]+") do meta.files[#meta.files + 1] = f end
        elseif key == "window" then
            local w, h = value:match("^(%d+)%s*x%s*(%d+)$")
            meta.w, meta.h = tonumber(w), tonumber(h)
        elseif key then
            meta[key] = value
        end
    end
    return meta
end

local function slug(s)
    return (tostring(s):lower():gsub("[^%w_%-]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

local function baseName(name) return (fs.getName(name):gsub("%.[lL][uU][aA]$", "")) end

-- ---------------------------------------------------------------- what is installed
-- The registry asks for the list for every icon it opens: the header is only read again if the file
-- changed.
local seen = {}
local function metaOf(path)
    local a = fs.attributes(path)
    local stamp = tostring(a.size) .. ":" .. tostring(a.modified or a.modification)
    if not seen[path] or seen[path].stamp ~= stamp then
        seen[path] = { stamp = stamp, meta = programs.meta(fsx.read(path) or "") }
    end
    return seen[path].meta
end

function programs.find(id)
    local path, dir = programs.DIR .. "/" .. id .. ".lua", nil
    if not fs.exists(path) or fs.isDir(path) then
        dir = programs.DIR .. "/" .. id
        path = dir .. "/" .. id .. ".lua"
        if not fs.exists(path) then return nil end
    end
    local meta = metaOf(path)
    local image = meta.icon or id
    if image:match("%.nfp$") then image = (dir or programs.DIR) .. "/" .. image end
    return { id = id, name = meta.name or id, path = path, dir = dir, meta = meta, image = image }
end

function programs.list()
    local out, had = {}, {}
    if not fs.isDir(programs.DIR) then return out end
    for _, f in ipairs(fs.list(programs.DIR)) do
        local id = f:match("^(.+)%.lua$") or f
        local p = not had[id] and programs.find(id)
        if p then had[id] = true out[#out + 1] = p end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

-- Where this program updates from: the link the person used beats the one the author wrote.
function programs.linkOf(p)
    return (fsx.readJSON(programs.LINKS, {}) or {})[p.id] or p.meta.link
end

-- ---------------------------------------------------------------- pasted link
-- Takes the bare link or the whole command the author published ("wget run https://..."). Returns {
-- url, name, run }: `run` means the command runs instead of saving.
function programs.parseLink(text)
    local words = {}
    for word in tostring(text or ""):gmatch("%S+") do
        words[#words + 1] = (word:gsub("^[\"']", ""):gsub("[\"']$", ""))
    end
    local cmd, at, run = words[1], 1, false
    if cmd == "wget" or cmd == "pastebin" or cmd == "install" then
        at = 2
        if words[2] == "run" then at, run = 3, true
        elseif cmd == "pastebin" and words[2] == "get" then at = 3 end
    end
    local url = words[at]
    if not url then return nil, "Paste the program link first." end
    if cmd == "pastebin" and not url:find("/", 1, true) then url = "https://pastebin.com/raw/" .. url end
    if not url:find("://", 1, true) and url:match("^[%w%-]+%.[%w%-%.]+/") then url = "https://" .. url end
    if not url:match("^https?://[^/]+/.") then return nil, "That does not look like a link: " .. url end
    -- A site page becomes the file address: that is the link people copy from the browser.
    url = url:gsub("^https?://pastebin%.com/(%w+)$", "https://pastebin.com/raw/%1")
        :gsub("^https?://github%.com/([^/]+/[^/]+)/blob/", "https://raw.githubusercontent.com/%1/")
        :gsub("^(https?://gist%.github%.com/[^/]+/%w+)$", "%1/raw")
    return { url = url, name = not run and words[at + 1] or nil, run = run }
end

local function fetch(url)
    local body, code = httpx.get(url, nil, true)
    if not body then return nil, "Download failed (" .. tostring(code) .. "): " .. url end
    return body
end

-- Downloads the main file. Returns { name, data }.
function programs.download(link)
    local data, err = fetch(link.url)
    if not data then return nil, err end
    return { name = link.name or link.url:gsub("[?#].*$", ""):match("([^/]+)/*$"), data = data }
end

-- ---------------------------------------------------------------- loose and dragged files
-- Of the files that arrived together, which ones open a program. More than one without @name is
-- ambiguous: several programs, or one with libraries; the person knows (`sure` = false).
function programs.mains(files)
    local named, lua = {}, {}
    for _, f in ipairs(files) do
        if f.name:lower():match("%.lua$") or not f.name:find(".", 1, true) then
            lua[#lua + 1] = f
            if programs.meta(f.data).name then named[#named + 1] = f end
        end
    end
    if #named > 0 then return named, true end
    return lua, #lua <= 1
end

-- Reads the files of a file_transfer event (CC:T 1.101+).
function programs.readDrop(transfer)
    local out = {}
    for _, f in ipairs(transfer.getFiles()) do
        out[#out + 1] = { name = f.getName(), data = f.readAll() or "" }
        f.close()
    end
    return out
end

-- Programs left in a folder (usually the root) by wget, pastebin or edit.
function programs.loose(dir)
    local out = {}
    for _, name in ipairs(fs.list(dir or "/")) do
        local path = "/" .. fs.combine(dir or "/", name)
        if not SYSTEM[name:lower()] and (name:lower():match("%.lua$") or not name:find(".", 1, true))
            and not fs.isDir(path) then
            local data = fsx.readBinary(path) or ""
            if data:match("%S") and load(data, "=" .. name, "t", {}) then
                out[#out + 1] = { name = name, path = path }
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- installing
-- Checks everything BEFORE writing: the file is Lua, the extras exist, it fits the disk.
--   main   = { name, data }          link = where it came from, or nil
--   extras = list of { name, data } that arrived along (drag); all go into the program
-- Returns a plan for programs.install, or nil and the reason.
function programs.prepare(main, link, extras)
    if main.data:match("^%s*<[!%a]") then
        return nil, "This link opens a page, not the file. On GitHub, use the Raw button."
    end
    local fn, err = load(main.data, "=" .. main.name, "t", {})
    if not fn then return nil, "Not a Lua program: " .. tostring(err) end
    local meta = programs.meta(main.data)
    local id = slug(meta.name or baseName(main.name))
    if id == "" then id = "program" end
    local plan = { id = id, name = meta.name or id, meta = meta, link = link, files = {},
        old = programs.find(id), bytes = 0 }

    local names, came = {}, {}
    for _, rel in ipairs(meta.files) do names[#names + 1] = rel names[fs.getName(rel):lower()] = true end
    for _, f in ipairs(extras or {}) do
        local n = fs.getName(f.name)
        came[n:lower()] = f.data
        if f.name ~= main.name and not names[n:lower()] then names[#names + 1] = n end
    end

    if #names == 0 then
        plan.files[1] = { path = programs.DIR .. "/" .. id .. ".lua", data = main.data }
    else
        plan.dir = programs.DIR .. "/" .. id
        plan.files[1] = { path = plan.dir .. "/" .. id .. ".lua", data = main.data }
        local base = (link or meta.link or ""):gsub("[?#].*$", ""):match("^(https?://.+/)[^/]*$")
        for _, rel in ipairs(names) do
            -- The name comes from outside: only a simple path, inside the program's folder.
            if not rel:match("^[%w%._%-/]+$") or fs.combine(rel, "") ~= rel or rel:find("..", 1, true) then
                return nil, "Invalid file name: " .. rel .. ". Use only letters, numbers, dots and dashes."
            end
            local data = came[fs.getName(rel):lower()]
            if not data and not base then return nil, "Missing file " .. rel .. ". Drag them all together." end
            if not data then
                data, err = fetch(base .. rel)
                if not data then return nil, err end
            end
            plan.files[#plan.files + 1] = { path = plan.dir .. "/" .. rel, data = data }
        end
    end

    plan.same = plan.old ~= nil
    for _, f in ipairs(plan.files) do
        plan.bytes = plan.bytes + math.max(500, #f.data)
        plan.same = plan.same and fs.exists(f.path) and fsx.readBinary(f.path) == f.data
    end
    return plan
end

local function writeBinary(path, data)
    fs.makeDir(fs.getDir(path))
    local h, err = fs.open(path, "wb")
    if not h then error(err or path, 0) end
    local ok, why = pcall(h.write, data)
    pcall(h.close)
    if not ok then error(why, 0) end
end

local function setLink(id, link)
    local links = fsx.readJSON(programs.LINKS, {}) or {}
    links[id] = link
    fsx.writeJSON(programs.LINKS, links)
end

-- Writes the plan. New files go to a staging folder first: a full disk shows up there, with the old
-- version still whole. What the program saved in its folder stays where it is.
function programs.install(plan)
    if fs.getFreeSpace("/") < plan.bytes + 1500 then
        return nil, string.format("Disk full: needs %d KB free.", math.ceil((plan.bytes + 1500) / 1024))
    end
    local new = programs.DIR .. "/.new"
    local ok, err = pcall(function()
        fs.delete(new)
        for i, f in ipairs(plan.files) do writeBinary(new .. "/" .. i, f.data) end
        local keep = {}
        for i, f in ipairs(plan.files) do
            keep[f.path] = true
            fs.makeDir(fs.getDir(f.path))
            if fs.exists(f.path) then fs.delete(f.path) end
            fs.move(new .. "/" .. i, f.path)
        end
        local old = plan.old
        if old then
            -- A file the old version brought and the new one no longer does.
            if not keep[old.path] then fs.delete(old.path) end
            for _, rel in ipairs(old.dir and old.meta.files or {}) do
                local path = old.dir .. "/" .. rel
                if not keep[path] and fs.exists(path) then fs.delete(path) end
            end
        end
        setLink(plan.id, plan.link)
    end)
    pcall(fs.delete, new)
    icons.clearCache()
    if not ok then return nil, tostring(err) end
    return programs.find(plan.id)
end

-- Removes the program and its folder. The shortcut goes by itself, in registry.seed().
function programs.remove(id)
    local p = programs.find(id)
    if not p then return nil, "That program is not here." end
    local ok, err = pcall(fs.delete, p.dir or p.path)
    if not ok then return nil, tostring(err) end
    setLink(id, nil)
    icons.clearCache()
    return true
end

-- Starting point of "New program": a window that already opens, ready to have its body replaced.
programs.TEMPLATE = [==[
-- @name %s
-- @version 1.0
-- @about What it does, in one line
-- @window 36x10

local ui = mosaic.ui
local f = ui.form()

-- Bottom to top: each anchor only sees what was already added.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Count", onClick = function() f.count() end },
    { text = "&Close", alt = true, onClick = function() f:stop() end },
} })
local status = f:add(ui.status { above = bar, text = " Ready." })
f:add(ui.label { x = 2, y = 2, text = "Your program starts here." })

local n = 0
function f.count()
    n = n + 1
    status.text = " Clicks: " .. n
    f.dirty = true
end

f:run()
]==]

-- Creates the program from the template. Returns the path; if it already exists, just the path.
function programs.create(name)
    local id = slug(name)
    if id == "" then return nil, "Choose a name with letters." end
    local p = programs.find(id)
    if p then return p.path end
    local path = programs.DIR .. "/" .. id .. ".lua"
    local ok, err = fsx.write(path, (programs.TEMPLATE:gsub("%%s", function() return name end)))
    if not ok then return nil, err end
    return path
end

function programs.demo()
    local m = programs.meta("-- @name New Farm\n--@version 1.2\n-- @window 40x14\n-- @files a.nfp, lib/b.lua\n\nlocal x\n-- @name Other\n")
    assert(m.name == "New Farm" and m.version == "1.2" and m.w == 40 and m.h == 14, "header read wrong")
    assert(#m.files == 2 and m.files[2] == "lib/b.lua", "@files read wrong")
    assert(programs.meta("print(1)\n-- @name X").name == nil, "the header only counts before the code")
    assert(slug("New Farm!") == "new-farm", "wrong id: " .. slug("New Farm!"))

    local function url(s) local l = programs.parseLink(s) return l and l.url end
    assert(url("wget https://x.com/a.lua b") == "https://x.com/a.lua", "wget command")
    assert(programs.parseLink("wget https://x.com/a.lua b").name == "b", "name given to wget")
    assert(programs.parseLink("wget run https://x.com/i.lua").run, "wget run executes")
    assert(url("pastebin get AbC123 foo") == "https://pastebin.com/raw/AbC123", "pastebin code")
    assert(url("https://pastebin.com/AbC123") == "https://pastebin.com/raw/AbC123", "pastebin page")
    assert(url("https://github.com/u/r/blob/main/d/a.lua")
        == "https://raw.githubusercontent.com/u/r/main/d/a.lua", "GitHub page")
    assert(not url("") and not url("hello there"), "random text is not a link")
    return true
end

return programs
