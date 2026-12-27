-- Remote terminal: sends Lua commands to another Mosaic computer over the local network.
local ui = mosaic.ui
local theme = mosaic.theme

local netx = mosaic.lib("netx")
local PROTOCOL = netx.PROTOCOL
local args = { ... }
local peerId = tonumber(args[1])
local w = term.getSize()
local history = {}
local password

if not peerId then
    term.setBackgroundColor(theme.appBg)
    term.clear()
    local s = ui.prompt("Remote computer ID:", "", "Remote terminal")
    peerId = tonumber(s)
    if not peerId then return end
end

mosaic.setTitle(nil, "Remote #" .. peerId)

local f = ui.form()
local list = f:add(ui.list { x = 1, y = 1, w = "fill", h = -3, items = history, render = function(l) return " " .. l end })
f:add(ui.label { x = 1, bottom = 2, w = "fill", text = " Lua code (Enter sends):", fg = theme.mutedFg })
local box = f:add(ui.textbox { x = 2, bottom = 1, w = -2 })

local function log(line)
    for _, l in ipairs(mosaic.lib("strutil").wrap(line, w - 2)) do history[#history + 1] = l end
    while #history > 300 do table.remove(history, 1) end
    list:setItems(history)
    list.selected = #history
    list:ensureVisible()
    f.dirty = true
end

local function ask(msg)
    return netx.ask(peerId, msg)
end

local function send()
    local code = box.text
    if code == "" then return end
    box:setText("")
    log("> " .. code)
    if not password then
        password = ui.prompt("Password of computer #" .. peerId .. ":", "", "Password", { mask = "*" })
        if not password then log("(cancelled)") return end
    end
    local res, err = ask(netx.sign({ type = "exec", code = code }, password))
    if not res then
        log("error: " .. tostring(err))
        -- A wrong password arrives as "invalid signature": it is all the other side can say without
        -- confirming which password would be right.
        if tostring(err):find("password") or tostring(err):find("signature") then password = nil end
        return
    end
    if res.output and res.output ~= "" then log(res.output) end
    for _, v in ipairs(res.returns or {}) do log("= " .. v) end
end

box.onEnter = send
f:setFocus(box)

local ok, info = pcall(ask, { type = "ping" })
if ok and info then
    log("Connected to " .. tostring(info.name) .. " (" .. tostring(info.os) .. ")")
else
    log("Could not reach computer #" .. peerId .. ".")
    log("Check that it has a modem and the network service on.")
end
log("")

f.onEvent = function(_, ev)
    if ev == "term_resize" then
        w = term.getSize()     -- the anchors move things; only the line wrapping changes here
    end
end

f:run()
