-- Start menu (popup). Closes by itself when it loses focus.
local ui = mosaic.ui
local theme = mosaic.theme
local registry = mosaic.require("apps.registry")

local w, h = term.getSize()
local items = {}
for _, app in ipairs(registry.all()) do
    items[#items + 1] = { text = " " .. app.name, app = app }
end
items[#items + 1] = { separator = true }
items[#items + 1] = { text = " Keyboard pointer", action = function() mosaic.togglePointer() end }
items[#items + 1] = { text = " Shut down", action = function() mosaic.shutdown() end }
items[#items + 1] = { text = " Restart", action = function() mosaic.reboot() end }
items[#items + 1] = { text = " Exit to the shell", action = function()
    if ui.confirm("Close Mosaic OS and go back to the ROM shell?", "Exit") then mosaic.exitToShell() end
end }

local f = ui.form { bg = theme.appBg, fg = theme.appFg }
f:add(ui.label { x = 1, y = 1, w = w, text = " " .. mosaic.version.name, bg = theme.accent, fg = theme.accentFg })
local list = f:add(ui.list {
    x = 1, y = 2, w = w, h = h - 1, items = items, activateOnClick = true,
    onActivate = function(_, item)
        f:stop()
        if item.app then registry.open(item.app)
        elseif item.action then item.action() end
    end,
})
-- Right-click on a program: desktop shortcut and properties, without hunting for its file.
--
-- The menu is a ui.dialog in the SAME process. That matters: the kernel kills the popup when the
-- PROCESS loses focus, and a child window in here does not change process, so Start stays open
-- behind the menu.
list.onContext = function(_, item, _, lx, ly)
    if not item or not item.app then return end   -- separators and Shut down have no shortcut
    local app = item.app
    local acts = {
        { text = "Open", run = function() f:stop() registry.open(app) end },
        { text = "Create shortcut", run = function()   -- the popup is 24 columns wide: a longer name would be cut
            mosaic.lib("fileops").toDesktop({ name = app.name, app = app.id })
        end },
    }
    -- Terminal is action = "shell": there is no file, so there is nothing to show.
    if app.path and fs.exists(app.path) then
        acts[#acts + 1] = { text = "Properties", run = function()
            mosaic.lib("props").show(app.path)
        end }
    end
    local idx = ui.menu(acts, list.x + lx - 1, list.y + ly - 1, 24, { maxH = #acts })
    f.dirty = true
    if idx then acts[idx].run() end
end

f:setFocus(list)
f.onEvent = function(_, ev, code)
    if ev == "key" and code == keys.escape then f:stop() return true end
end
f:run()
