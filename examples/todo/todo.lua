-- @name    To-do
-- @version 1.0
-- @author  Mosaic OS
-- @about   A list of what still needs doing
-- @window  40x14
-- @icon    todo.nfp
-- @files   todo.nfp
-- @link    https://raw.githubusercontent.com/NoobDetonator/mosaic-os/master/examples/todo/todo.lua

-- Example program for the "Writing programs" guide (os/docs/04-your-programs.md). Copy the folder,
-- change the header and the body, and publish it in your own repository.
local ui = mosaic.ui
local fsx = mosaic.lib("fsx")

-- User data lives in /home: it survives updating and even removing the program.
local FILE = "/home/todo.json"
local items = fsx.readJSON(FILE, {})

local f = ui.form()
local list, status, bar

local function refresh()
    local open = 0
    for _, it in ipairs(items) do if not it.done then open = open + 1 end end
    list:setItems(items, list.selected ~= nil)
    status.text = string.format(" %d of %d to do", open, #items)
    -- A button with nothing to act on is dimmed, instead of clicking and doing nothing.
    for i = 2, 3 do bar.buttons[i].disabled = #items == 0 end
    f.dirty = true
end

local function save()
    local ok, err = fsx.writeJSON(FILE, items)
    if not ok then ui.msgbox("Not saved: " .. tostring(err), "To-do") end
    refresh()
end

local function add()
    local text = ui.prompt("What needs doing?", "", "New")
    if text and text:match("%S") then
        items[#items + 1] = { text = text, done = false }
        save()
    end
end

local function toggle()
    local it = list:getSelected()
    if it then it.done = not it.done save() end
end

local function remove()
    local it = list:getSelected()
    if it and ui.confirm("Delete \"" .. it.text .. "\"?", "To-do") then
        table.remove(items, list.selected)
        save()
    end
end

-- Bottom to top: buttons, footer, and the list with whatever is left.
bar = ui.row(f, { bottom = 0, items = {
    { text = "&New", onClick = add },
    { text = "&Done", onClick = toggle },
    { text = "De&lete", onClick = remove },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 1, w = "fill", fillTo = status,
    empty = "Nothing to do. New adds the first item.",
    render = function(it) return (it.done and " [x] " or " [ ] ") .. it.text end,
    onActivate = toggle })

f.onEvent = function(_, ev, key)
    if ev == "key" and key == keys.delete then remove() return true end
end

refresh()
f:run()
