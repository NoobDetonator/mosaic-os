-- Install: from a link, by dragging files in, or by collecting what was left loose on the computer.
--
-- The only place that adds and removes programs (lib/programs, in /apps). The system itself is
-- updated by the "Update OS" app.
local ui, theme = mosaic.ui, mosaic.theme
local registry = mosaic.require("apps.registry")
local programs = mosaic.lib("programs")
local fsx, strutil, shortcut = mosaic.lib("fsx"), mosaic.lib("strutil"), mosaic.lib("shortcut")

local args = { ... }
local f = ui.form()
local box, list, status, bar

local function warn(text) ui.msgbox(tostring(text), "Install") f.dirty = true end
local function changed() mosaic.emit("apps_changed") end

-- ---------------------------------------------------------------- the list
-- What each row allows. `open` and `add` are never true together: Enter does whichever is.
local CAN = {
    program = { open = true, update = true, remove = true },
    loose = { add = true },
}

local function onSelect()
    local it = list:getSelected()
    local can = it and CAN[it.kind] or {}
    for _, b in ipairs(bar.buttons) do if b.need then b.disabled = not can[b.need] end end
    status.text = it and " " .. (it.note or "") or ""
    f.dirty = true
end

local function refresh()
    local items = {}
    local function section(title, rows)
        if #rows == 0 then return end
        items[#items + 1] = { header = true, text = " " .. title }
        for _, r in ipairs(rows) do items[#items + 1] = r end
    end
    local mine, loose = {}, {}
    for _, p in ipairs(programs.list()) do
        mine[#mine + 1] = { kind = "program", text = p.name, right = p.meta.version or "", program = p,
            note = p.meta.about or p.path }
    end
    for _, l in ipairs(programs.loose("/")) do
        loose[#loose + 1] = { kind = "loose", text = l.name, right = "loose", loose = l,
            note = "Not in place: Add takes it to Programs" }
    end
    section("Your programs", mine)
    section("Loose on this computer", loose)
    local had = list.selected
    list:setItems(items, true)
    list:select(had or 2)
    onSelect()      -- the row may be the same while the program is another
end

-- ---------------------------------------------------------------- installing
local function install(main, link, extras)
    local plan, err = programs.prepare(main, link, extras)
    if not plan then return warn(err) end
    if plan.same then return warn(plan.name .. " is already here, in this same version.") end
    local m, old = plan.meta, plan.old
    local text = old and ("Replace " .. old.name .. " " .. (old.meta.version or "") .. " with ") or "Install "
    text = text .. plan.name .. " " .. (m.version or "") .. (m.author and " of " .. m.author or "") .. "?\n"
        .. (m.about and m.about .. "\n" or "")
        .. strutil.bytes(plan.bytes) .. (link and ", from " .. link:match("^https?://([^/]+)") or "")
    if not ui.confirm(text, "Install", { w = 40 }) then f.dirty = true return end
    local p, why = programs.install(plan)
    if not p then return warn(why) end
    if m.startup == "yes" and not old and ui.confirm(p.name
        .. " asks to open with the computer, and again if it crashes. Allow?", "Install", { w = 40 }) then
        registry.setStartup({ id = "user:" .. p.id }, true)
    end
    mosaic.notify(p.name .. " is in Programs")
    changed()
    return true
end

local function fromLink(text)
    local link, err = programs.parseLink(text)
    if not link then return warn(err) end
    local busy = ui.busy("Install", "Downloading...")
    local main, why = programs.download(link)
    busy.close()
    if not main then return warn(why) end
    local named, file = programs.meta(main.data).name, main.name:lower()
    -- An outside installer spreads its files on its own: it runs in the Terminal, and get.lua
    -- offers whatever shows up.
    if not named and (link.run or file:match("^install") or file:match("^setup")) then
        if ui.confirm("This link is an installer of its own. Run it now in a window?", "Install") then
            mosaic.proc.runCommand("wget run " .. link.url, { title = "Installer", holdOnError = true })
        end
        f.dirty = true
        return
    end
    if not named and not link.name then
        local name = ui.prompt("Program name:", (main.name:gsub("%.lua$", "")), "Install")
        if not name or name == "" then f.dirty = true return end
        main.name = name .. ".lua"
    end
    if install(main, link.url) then box:setText("") end
end

local function fromDrop(files)
    local mains, sure = programs.mains(files)
    if #mains == 0 then return warn("None of these files is a program (.lua).") end
    if not sure then
        local items = { "Each file is a program" }
        for _, m in ipairs(mains) do items[#items + 1] = "Just one, opened by " .. m.name end
        local i = ui.menu(items, 2, 3, 30)
        f.dirty = true
        if not i then return end
        if i > 1 then mains = { mains[i - 1] } end
    end
    for _, m in ipairs(mains) do
        local extras = files
        if #mains > 1 then
            -- Several programs at once: each takes only what it asks for.
            local wants = {}
            for _, rel in ipairs(programs.meta(m.data).files) do wants[fs.getName(rel):lower()] = true end
            extras = {}
            for _, x in ipairs(files) do if wants[x.name:lower()] then extras[#extras + 1] = x end end
        end
        install(m, nil, extras)
    end
end

-- ---------------------------------------------------------------- buttons
local function open()
    registry.open(registry.byId("user:" .. list:getSelected().program.id))
end

local function addLoose(l)
    local i = ui.menu({ "Move to Programs", "Only create a shortcut" }, 2, 3, 24)
    if i == 1 then
        if install({ name = l.name, data = fsx.readBinary(l.path) }) then fs.delete(l.path) end
    elseif i == 2 then
        shortcut.create(registry.PROGRAMS_DIR, { name = l.name:gsub("%.lua$", ""), path = l.path })
        mosaic.notify("Shortcut created in Programs")
        changed()
    end
end

local function add()
    addLoose(list:getSelected().loose)
    refresh()
end

local function updateProgram()
    local p = list:getSelected().program
    local url = programs.linkOf(p)
    if not url then return warn(p.name .. " does not say where it came from. Paste the new link above.") end
    local busy = ui.busy("Update", "Downloading...")
    local main, err = programs.download({ url = url, name = p.id .. ".lua" })
    busy.close()
    if not main then return warn(err) end
    install(main, url)
end

local function remove()
    local it = list:getSelected()
    if not ui.confirm("Remove " .. it.text .. " from this computer?"
        .. (it.program.dir and " Its folder goes too." or ""), "Remove") then return end
    local done, err = programs.remove(it.program.id)
    if not done then warn(err) end
    changed()
    refresh()
end

-- ---------------------------------------------------------------- the window
f:add(ui.label { x = 2, y = 1, w = -2, text = "Program link, or the wget command:" })
local go = f:add(ui.button { right = 1, y = 2, text = "&Install", onClick = function() fromLink(box.text) end })
box = f:add(ui.textbox { x = 2, y = 2, w = -go.w - 3, onEnter = function(_, t) fromLink(t) end })
f:add(ui.label { x = 2, y = 3, w = -2, text = "Or drag the files onto this window.", fg = theme.mutedFg })

bar = ui.row(f, { bottom = 0, items = {
    { text = "&Open", need = "open", onClick = open },
    { text = "A&dd", need = "add", onClick = add },
    { text = "&Update", need = "update", onClick = updateProgram },
    { text = "&Remove", need = "remove", onClick = remove },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 4, w = "fill", fillTo = status,
    empty = "No programs of yours yet. Paste a link or drag a file in.",
    render = function(it)
        if it.header then return it.text end
        local right = it.right .. " "
        return ui.pad("  " .. it.text, list.w - #right - 1) .. right
    end,
    onSelect = onSelect,
    onActivate = function(_, it)
        if CAN[it.kind].open then open() elseif CAN[it.kind].add then add() end
    end })
f:setFocus(box)

f.onEvent = function(_, ev, a)
    if ev == "file_transfer" then
        fromDrop(programs.readDrop(a))
        return true
    elseif ev == "mosaic:apps_changed" then
        refresh()
    end
end

refresh()
f:draw()
-- Came from the Terminal (install <link>) or from files dropped on the desktop.
if #args > 0 then
    box:setText(table.concat(args, " "))
    fromLink(box.text)
elseif programs.dropped then
    local files = programs.dropped
    programs.dropped = nil
    fromDrop(files)
end
f:run()
