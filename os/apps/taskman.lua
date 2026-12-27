-- Task manager: lists processes, focuses, ends and kills them.
local ui = mosaic.ui
local strutil = mosaic.lib("strutil")

local f = ui.form()
local list, info, refresh, selectedId

-- "ID, name, state": the name gets what is left of the window.
local function row(id, name, state)
    return string.format("%3s  %s %-7s ", id, ui.pad(name, math.max(6, list.w - 14)), state)
end
local function describe(p)
    local state = p.daemon and "service" or (p.hidden and "hidden" or (p.minimized and "min" or (p.focused and "focus" or "")))
    return row(p.id, p.title, state)
end

local head = f:add(ui.label { x = 1, y = 1, w = "fill" })

function refresh()
    local items = mosaic.list()
    local keep = list.selected
    list:setItems(items, true)
    if keep and keep > #items then list.selected = #items end
    info.text = string.format(" %d processes | %s free on disk", #items, strutil.bytes(fs.getFreeSpace("/")))
    f.dirty = true
end

function selectedId()
    local it = list:getSelected()
    return it and it.id
end

-- Order matters: the row finds out how many lines it takes, the footer anchors above it, and the
-- list fills down to the footer.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Focus", onClick = function() local id = selectedId() if id then mosaic.focus(id) end end },
    { text = "&End", onClick = function()
        local id = selectedId()
        if id then mosaic.terminate(id) refresh() end
    end },
    { text = "&Kill", alt = true, onClick = function()
        local id = selectedId()
        if id and id ~= mosaic.current() and ui.confirm("Kill process " .. id .. " without warning?") then
            mosaic.kill(id)
        end
        refresh()
    end },
    { text = "&Update", alt = true, onClick = function() refresh() end },
} })
info = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 2, w = "fill", fillTo = info, render = describe })
list.onLayout = function() head.text = row("ID", "Name", "State") end

local timer = os.startTimer(1)
f.onEvent = function(_, ev, id)
    if ev == "timer" and id == timer then
        timer = os.startTimer(1)
        refresh()
        return true
    elseif ev == "proc_exit" then
        refresh()
        return true
    end
end

refresh()
f:run()
