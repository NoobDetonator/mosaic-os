-- Network center: relay state, Mosaic computers on the local network, messages and ping.
local ui = mosaic.ui
local theme = mosaic.theme
local strutil = mosaic.lib("strutil")
local netx = mosaic.lib("netx")

local PROTOCOL = netx.PROTOCOL
local w, h = term.getSize()
local f = ui.form()
local peers = {}

local relayLine = f:add(ui.label { x = 2, y = 1, w = -2, text = "" })
local relayInfo = f:add(ui.label { x = 2, y = 2, w = -2, text = "", fg = theme.mutedFg })
f:add(ui.label { x = 2, y = 4, w = -2, text = "Computers on the network:" })
local list, status, scan, refreshRelay

function refreshRelay()
    relayLine.fg, relayLine.bg = nil, nil
    local url = settings.get("mosaic.relay.url")
    if not url or url == "" then
        relayLine.text = "Relay: not set"
        relayLine.fg = theme.mutedFg
        relayInfo.text = "Set it up in Settings."
    else
        local st = mosaic.relayStatus and mosaic.relayStatus() or nil
        if st and st.connected then
            relayLine.text = "Relay: connected"
            relayInfo.text = string.format("%s | sent %d, received %d", strutil.ellipsis(url, w - 26), st.sent, st.received)
        else
            relayLine.text = "Relay: disconnected"
            relayLine.fg, relayLine.bg = theme.errorFg, theme.errorBg
            relayInfo.text = st and tostring(st.error or "trying to reconnect...") or strutil.ellipsis(url, w - 4)
        end
    end
    f.dirty = true
end

function scan()
    status.text = " Looking for computers..."
    f:draw()
    local st = mosaic.netStatus and mosaic.netStatus() or nil
    if not st or not st.side then
        status.text = " No modem on this PC."
        list:setItems({})
        f.dirty = true
        return
    end
    -- One broadcast and one timeout for the whole network. It used to be `rednet.lookup` and then
    -- one question per neighbour, a second each: with ten computers the screen froze for ten
    -- seconds.
    peers = netx.peers()
    list:setItems(peers)
    status.text = string.format(" %d computer(s) | modem on %s | me: #%d %s",
        #peers, st.side, os.getComputerID(), st.name)
    f.dirty = true
end

local function ask(peer, msg)
    return netx.ask(peer.id, msg)
end

-- Order: the row measures its own height, the footer anchors above it, the list fills the rest.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Search", onClick = function() scan() end },
    { text = "&Actions", alt = true, onClick = function()
        local p = list:getSelected()
        if p then list.onActivate(list, p) end
    end },
    { text = "Se&ttings", alt = true, onClick = function()
        mosaic.launchWith({ title = "Settings" }, "/os/apps/settings.lua")
    end },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list {
    x = 1, y = 5, w = "fill", fillTo = status,
    empty = "Nobody answered yet. Search asks again.",
    render = function(p)
        return string.format(" #%-4d %-16s %s", p.id, strutil.ellipsis(p.name or "?", 16), p.os or "")
    end,
})

list.onActivate = function(_, peer)
    if not peer then return end
    local actions = {
        { text = "Details", run = function()
            local info, err = ask(peer, { type = "info" })
            if not info then ui.msgbox(tostring(err), "Error") return end
            ui.msgbox(string.format("#%d %s\nFree space: %s\nPeripherals: %d\nProcesses: %d\nDay %s",
                peer.id, tostring(info.name), strutil.bytes(info.free), #(info.peripherals or {}),
                info.procs or 0, tostring(info.day)), "Computer #" .. peer.id)
        end },
        { text = "Send message", run = function()
            local text = ui.prompt("Message:", "", "Message")
            if text and #text > 0 then
                local ok, err = ask(peer, { type = "notify", text = text, secs = 8 })
                if not ok then ui.msgbox(tostring(err), "Error") else mosaic.notify("Message sent") end
            end
        end },
        { text = "Run Lua", run = function()
            local code = ui.prompt("Lua code:", "return os.getComputerLabel()", "Remote")
            if not code then return end
            local pass = ui.prompt("Remote computer password:", "", "Password", { mask = "*" })
            if not pass then return end
            local res, err = ask(peer, netx.sign({ type = "exec", code = code }, pass))
            if not res then ui.msgbox(tostring(err), "Error") return end
            ui.msgbox((res.output ~= "" and res.output .. "\n" or "") ..
                table.concat(res.returns or {}, "\n"), "Result")
        end },
        { text = "Remote terminal", run = function()
            mosaic.launchWith({ title = "Remote #" .. peer.id }, "/os/apps/remote.lua", tostring(peer.id))
        end },
    }
    local idx = ui.menu(actions, 4, 8, 20)
    f.dirty = true
    if idx then actions[idx].run() f.dirty = true end
end

f.onEvent = function(_, ev)
    if ev == "mosaic:relay_state" then refreshRelay() return true end
    -- No term_resize: the form anchors take care of it.
end

refreshRelay()
scan()
f:run()
