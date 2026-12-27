-- Peripheral browser: lists them, shows their methods and lets you call one.
local ui = mosaic.ui
local hal = mosaic.lib("hal")
local strutil = mosaic.lib("strutil")

local w, h = term.getSize()
local f = ui.form()

local list, info, refresh, showMethods

function refresh()
    local items = hal.list()
    list:setItems(items, true)
    info.text = string.format(" %d items. Right-click: actions", #items)
    f.dirty = true
end

local function callMethod(name, method)
    local argstr = ui.prompt("Arguments (Lua, comma separated):", "", method)
    if argstr == nil then return end
    local chunk, err = load("return " .. (argstr == "" and "" or argstr), "=args", "t", {})
    local args = {}
    if argstr ~= "" then
        if not chunk then ui.msgbox("Invalid arguments: " .. tostring(err), "Error") return end
        local ok, res = pcall(function() return table.pack(chunk()) end)
        if not ok then ui.msgbox("Invalid arguments: " .. tostring(res), "Error") return end
        args = res
    end
    local ok, res = pcall(function()
        return table.pack(peripheral.call(name, method, table.unpack(args, 1, args.n or #args)))
    end)
    if not ok then ui.msgbox(tostring(res), "Call failed") return end
    local parts = {}
    for i = 1, (res.n or #res) do
        local v = res[i]
        parts[#parts + 1] = type(v) == "table" and textutils.serialise(v) or tostring(v)
    end
    ui.msgbox(#parts > 0 and table.concat(parts, "\n") or "(no return value)", method)
end

function showMethods(item)
    local methods = peripheral.getMethods(item.name)
    if not methods then ui.msgbox("The peripheral is gone.", "Oops") refresh() return end
    table.sort(methods)
    local opts = {}
    for _, m in ipairs(methods) do opts[#opts + 1] = { text = " " .. m } end
    local idx = ui.menu(opts, 2, 3, math.min(w - 4, 28), { maxH = h - 5 })
    f.dirty = true
    if idx then callMethod(item.name, methods[idx]) f.dirty = true end
end

-- Order: the row measures its own height, the footer anchors above it, the list fills the rest.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Methods", onClick = function()
        local it = list:getSelected()
        if it then showMethods(it) end
    end },
    { text = "&Update", alt = true, onClick = function() refresh() end },
    { text = "&Summary", alt = true, onClick = function()
        local lines = {}
        local e = hal.energy()
        if e then
            lines[#lines + 1] = string.format("Energy: %s / %s (%.0f%%)",
                strutil.short(e.stored), strutil.short(e.capacity), e.percent)
        end
        local st = hal.storage()
        if st then lines[#lines + 1] = "Storage: bridge " .. st.kind:upper() .. " connected" end
        local players = hal.players()
        if #players > 0 then lines[#lines + 1] = "Players online: " .. table.concat(players, ", ") end
        local env = hal.environment()
        if env then
            lines[#lines + 1] = string.format("Environment: %s, rain=%s", tostring(env.biome), tostring(env.raining))
        end
        if hal.has("chatBox") then lines[#lines + 1] = "Chat Box ready (hal.chat)" end
        ui.msgbox(#lines > 0 and table.concat(lines, "\n") or "No special peripheral detected.", "Summary")
    end },
} })
info = f:add(ui.status { above = bar })
list = f:add(ui.list {
    x = 1, y = 1, w = "fill", fillTo = info,
    empty = "No peripherals. Attach one to the computer, or connect it by modem and cable.",
    render = function(it) return string.format(" %-22s %s", strutil.ellipsis(it.name, 22), it.type) end,
})

list.onActivate = function(_, item) if item then showMethods(item) end end
list.onContext = function(_, item, _, lx, ly)
    if not item then return end
    local actions = {
        { text = "Methods", run = function() showMethods(item) end },
        { text = "Copy name", run = function()
            ui.msgbox('peripheral.wrap("' .. item.name .. '")', "Use it in your program")
        end },
        { text = "Mirror on monitor", run = function()
            if item.type ~= "monitor" then ui.msgbox("That is not a monitor.", "Oops") return end
            mosaic.launchWith({ title = "Monitor" }, "/os/apps/mirror.lua", item.name)
        end },
    }
    local idx = ui.menu(actions, lx + 2, ly + 2, 18)
    f.dirty = true
    if idx then actions[idx].run() end
end

f.onEvent = function(_, ev)
    if ev == "peripheral" or ev == "peripheral_detach" then refresh() return true end
    -- No term_resize: the form anchors take care of it.
end

refresh()
f:run()
