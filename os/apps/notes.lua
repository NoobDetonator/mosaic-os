-- Notes: text files in /home/notes.
local ui = mosaic.ui
local fsx = mosaic.lib("fsx")

local DIR = "/home/notes"
if not fs.exists(DIR) then fs.makeDir(DIR) end

local w, h = term.getSize()
local f = ui.form()
local list, preview, refresh

function refresh()
    local items = {}
    for _, name in ipairs(fs.list(DIR)) do items[#items + 1] = name end
    table.sort(items)
    list:setItems(items, true)
    f.dirty = true
end

-- The row finds out how many lines it takes; the preview anchors above it and the list fills the
-- rest.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Open", onClick = function()
        local n = list:getSelected()
        if n then list.onActivate(list, n) end
    end },
    { text = "&New", alt = true, onClick = function()
        local name = ui.prompt("Note title:", "", "New note")
        if name and #name > 0 then
            if not name:match("%.%w+$") then name = name .. ".txt" end
            local path = fs.combine(DIR, name)
            if not fs.exists(path) then fsx.write(path, "") end
            refresh()
            mosaic.launchWith({ title = name }, "/rom/programs/edit.lua", path)
        end
    end },
    { text = "&Delete", alt = true, onClick = function()
        local n = list:getSelected()
        if n and ui.confirm("Delete note " .. n .. "?", "Confirm") then
            fs.delete(fs.combine(DIR, n))
            refresh()
        end
    end },
    { text = "&Update", alt = true, onClick = function() refresh() end },
} })
preview = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 1, w = "fill", fillTo = preview,
    empty = "No notes yet. New creates the first one.",
    render = function(n) return " " .. n end })

list.onSelect = function(_, name)
    local data = fsx.read(fs.combine(DIR, name)) or ""
    preview.text = " " .. (data:gsub("\n", " ")):sub(1, list.w - 2)
end
list.onActivate = function(_, name)
    mosaic.launchWith({ title = name }, "/rom/programs/edit.lua", fs.combine(DIR, name))
end

-- No onResize: the form moves everything through the anchors.

refresh()
f:run()
