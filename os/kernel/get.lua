-- `wget`, `pastebin` and `install` in the Mosaic Terminal (boot.lua creates the aliases).
--
-- wget and pastebin are still the ROM ones. The difference comes after: a program that showed up in
-- the folder is offered to the Programs menu instead of staying loose in the root. Nothing moves
-- without the person answering.
local ROM = { wget = "/rom/programs/http/wget.lua", pastebin = "/rom/programs/http/pastebin.lua" }
local cmd = arg and arg[0] or "install"
local args = { ... }

local registry = mosaic.require("apps.registry")
if not ROM[cmd] then
    local app = registry.byId("install")
    mosaic.launchWith({ title = app.name, w = app.w, h = app.h }, app.path, table.unpack(args))
    return
end

local fsx, programs, shortcut = mosaic.lib("fsx"), mosaic.lib("programs"), mosaic.lib("shortcut")
local dir = shell.dir()

local function snapshot()
    local files, folders = {}, {}
    for _, p in ipairs(programs.loose(dir)) do files[p.name] = p end
    for _, name in ipairs(fs.list(dir)) do folders[name] = fs.isDir(fs.combine(dir, name)) or nil end
    return files, folders
end
local function ask(text)
    write(text .. " (Y/n) ")
    return not read():lower():match("^%s*n")
end
local function say(color, text)
    term.setTextColor(color)
    print(text)
    term.setTextColor(colors.white)
end
-- Installs a file that is already here. Returns true if it went to the menu.
local function put(main, link)
    local plan, err = programs.prepare(main, link)
    if plan and plan.old and not plan.same
        and not ask(plan.name .. " is already in Programs. Replace it with this one?") then return false end
    local done
    if plan then done, err = programs.install(plan) end
    if not done then printError(err) return false end
    say(colors.lime, done.name .. " is in Programs. Here in the Terminal: " .. done.id)
    if plan.meta.startup == "yes" and not plan.old
        and ask("It asks to open with the computer, and again if it crashes. Allow?") then
        registry.setStartup({ id = "user:" .. done.id }, true)
    end
    mosaic.emit("apps_changed")
    return true
end

local function run()
    local files0, folders0 = snapshot()
    local startup0 = fsx.read("/startup.lua")
    shell.execute(ROM[cmd], table.unpack(args))

    local link = programs.parseLink(cmd .. " " .. table.concat(args, " "))
    local url = link and link.url

    -- An outside installer that takes over the boot: without this Mosaic would not come back on the
    -- next restart.
    local startup = fsx.read("/startup.lua")
    if startup0 and startup ~= startup0 and not (startup or ""):find("/os/boot.lua", 1, true) then
        print("")
        say(colors.yellow, "This installer replaced /startup.lua: Mosaic will no longer open at startup.")
        if ask("Restore the Mosaic one and keep the other in Programs?") then
            if not startup or put({ name = (args[2] and fs.getName(args[2]):gsub("%W.*$", "") or "other") .. "-startup.lua",
                data = startup }) then fsx.write("/startup.lua", startup0) end
        end
    end

    -- Inside /apps it is already in place; inside /os it is nobody's program.
    local top = "/" .. dir .. "/"
    if top:match("^/apps/") then mosaic.emit("apps_changed") return end
    if top:match("^/os/") or top:match("^/rom/") then return end

    local new, folders = {}, false
    local files1, folders1 = snapshot()
    for name, p in pairs(files1) do if not files0[name] then new[#new + 1] = p end end
    for name in pairs(folders1) do folders = folders or not folders0[name] end
    if #new == 0 and not folders then return end

    print("")
    if #new == 1 and not folders then
        if ask("Put " .. new[1].name .. " in Programs?")
            and put({ name = new[1].name, data = fsx.readBinary(new[1].path) }, not link.run and url or nil) then
            fs.delete(new[1].path)
        end
        return
    end

    -- Several files depend on each other by path: they stay where they are and get a shortcut.
    print("Several files arrived. Which one opens the program? (Enter = none)")
    local pick = read(nil, nil, function(s) return fs.complete(s, dir) end)
    if not pick:match("%S") then return end
    local path = shell.resolveProgram(pick) or shell.resolve(pick)
    if not fs.exists(path) or fs.isDir(path) then printError("Could not find " .. pick) return end
    local name = fs.getName(path):gsub("%.lua$", "")
    shortcut.create(registry.PROGRAMS_DIR, { name = name, path = "/" .. path })
    say(colors.lime, name .. " now has a shortcut in Programs.")
    mosaic.emit("apps_changed")
end
run()

-- Opened by Install, the window would close before anyone could read what the installer said.
if mosaic.holdOnError() then
    print("")
    say(colors.yellow, "Press any key to close.")
    os.pullEvent("key")
end
