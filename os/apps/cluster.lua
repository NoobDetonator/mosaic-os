-- Cluster panel: who is in the fleet, in what state, and what can be done to them.
--
-- The list comes from netd (`mosaic.clusterNodes`), which receives the heartbeats. This app only
-- draws and sends requests; it stores no fleet state, because "who is online" depends on the clock
-- and a stored value goes stale quietly.
--
-- Role and group are set in Settings; here they are only read.
local ui = mosaic.ui
local theme = mosaic.theme
local strutil = mosaic.lib("strutil")
local netx = mosaic.lib("netx")
local cluster = mosaic.lib("cluster")

local W = select(1, term.getSize())
local NARROW = W < 64

local f = ui.form()
local list, status, bar
local password                        -- asked once, reused while the window lives
local nodes = {}
local notice                        -- what the last scan found, shown until the next one

local header = f:add(ui.label { x = 2, y = 1, w = -2, text = "" })
local message = f:add(ui.label { x = 2, y = 2, w = -2, text = "", fg = theme.mutedFg })

-- ---------------------------------------------------------------- format

-- "~42s" / "~5m" / "~2h". Raw seconds soon pass a thousand and become noise.
local function ago(ms, now)
    local s = math.max(0, math.floor(((now or os.epoch("utc")) - (ms or 0)) / 1000))
    if s < 90 then return "~" .. s .. "s" end
    if s < 5400 then return "~" .. math.floor(s / 60) .. "m" end
    return "~" .. math.floor(s / 3600) .. "h"
end

local SHORT = { computer = "pc", turtle = "turtle", pocket = "pocket" }

-- Turtle fuel: -1 means unlimited (the server turned consumption off).
local function fuelText(n)
    if n.kind ~= "turtle" or n.fuel == nil then return nil end
    if n.fuel < 0 then return "inf" end
    return tostring(n.fuel)
end

local function lineOf(n, now)
    -- The mark says the essentials before any text: who I am, who is online, who is gone.
    local mark = (n.id == os.getComputerID()) and "*" or (n.online and ">" or "!")
    local state = n.online and "online" or ago(n.seen, now)
    local fuel = fuelText(n)
    if NARROW then
        -- No version and no fuel: at 51 columns they push out the name, which is what people look
        -- for.
        return string.format("%s #%-3d %-15s %-6s %s",
            mark, n.id, strutil.ellipsis(n.name or "?", 15),
            SHORT[n.kind] or "?", state)
    end
    return string.format("%s #%-3d %-18s %-7s %-6s %-9s%s",
        mark, n.id, strutil.ellipsis(n.name or "?", 18),
        SHORT[n.kind] or "?", tostring(n.version or "?"), state, fuel and ("fuel " .. fuel) or "")
end

-- ---------------------------------------------------------------- the list

local function refresh()
    local role = cluster.role()
    local me = os.getComputerID()
    header.text = string.format("Role: %s | Group: %s | Me: #%d %s",
        role, cluster.group(), me, netx.name())

    if not mosaic.clusterNodes then
        message.text = "Network is off. Turn it on in Settings."
        list:setItems({})
        status.text = " No netd."
        f.dirty = true
        return
    end

    nodes = select(1, mosaic.clusterNodes()) or {}
    local now = os.epoch("utc")

    -- One header per group. The list already comes sorted by group and then id (on purpose: with
    -- `pairs` the row you were about to click would move by itself).
    local items, currentGroup, online = {}, nil, 0
    for _, n in ipairs(nodes) do
        local g = n.group or "no group"
        if g ~= currentGroup then
            currentGroup = g
            items[#items + 1] = { header = true, text = " " .. g }
        end
        if n.online then online = online + 1 end
        items[#items + 1] = { node = n, text = lineOf(n, now),
            fg = (not n.online) and theme.mutedFg or nil }
    end
    list:setItems(items, true)

    message.fg = notice and theme.toastFg or theme.mutedFg
    message.bg = notice and theme.toastBg or nil
    if notice then
        message.text = notice
    elseif #nodes == 0 then
        message.text = role == "master"
            and "No nodes yet. They show up within 5s."
            or "This is a node. The fleet shows on the master."
    else
        message.text = ""
    end
    status.text = string.format(" %d node(s), %d online | %s", #nodes, online,
        role == "master" and "this is the master" or ("master: "
            .. (cluster.masterId() and ("#" .. cluster.masterId()) or "not set")))
    f.dirty = true
end

-- ---------------------------------------------------------------- actions

-- Commands that change something need the password. It is asked once and signs the following
-- requests; it does NOT travel in the message (netx puts an HMAC signature in its place).
local function askPassword()
    if password then return password end
    password = ui.prompt("Network password:", "", "Password", { mask = "*" })
    return password
end

local function send(id, msg)
    local s = askPassword()
    if not s then return nil, "cancelled" end
    local r, err = netx.ask(id, netx.sign(msg, s))
    -- A wrong password arrives as "invalid signature": forgetting the stored one lets the person
    -- try again without closing the window.
    if not r and tostring(err):find("signature") then password = nil end
    return r, err
end

local function details(n)
    local lines = {
        string.format("#%d  %s", n.id, tostring(n.name)),
        "Group: " .. tostring(n.group),
        "Type: " .. tostring(n.kind) .. "   Version: " .. tostring(n.version),
        "State: " .. (n.online and "online" or ("offline, seen " .. ago(n.seen))),
        "Seen: " .. ago(n.seen) .. "   Known since: " .. ago(n.since),
        "Free: " .. strutil.bytes(n.free or 0),
    }
    if n.kind == "turtle" then
        lines[#lines + 1] = "Fuel: " .. (fuelText(n) or "?")
        if n.holding then lines[#lines + 1] = "Holding: " .. tostring(n.holding) end
    end
    local p = n.peripherals
    if p and #p > 0 then lines[#lines + 1] = "Peripherals: " .. table.concat(p, ", ") end
    ui.msgbox(table.concat(lines, "\n"), "Node #" .. n.id)
end

-- Restarts the whole group. One by one, because a broadcast does not say who obeyed, and knowing
-- who was left out is the point.
local function restartGroup(group)
    local targets = {}
    for _, n in ipairs(nodes) do
        if (n.group or "no group") == group and n.online and n.id ~= os.getComputerID() then
            targets[#targets + 1] = n
        end
    end
    if #targets == 0 then ui.msgbox("No node in this group is online.", group) return end
    if not ui.confirm("Restart " .. #targets .. " node(s) of '" .. group .. "'?", "Cluster") then return end
    local ok, failed = 0, {}
    for _, n in ipairs(targets) do
        status.text = " Restarting #" .. n.id .. "..."
        f:draw()
        local r, err = send(n.id, { type = "reboot" })
        if r then ok = ok + 1 else failed[#failed + 1] = "#" .. n.id .. ": " .. tostring(err) end
    end
    ui.msgbox(ok .. " restarting." ..
        (#failed > 0 and ("\nFailed:\n" .. table.concat(failed, "\n")) or ""), "Cluster")
    refresh()
end

-- Deploys the system: the master makes the node identical to itself.
--
-- Compares SHA-1 file by file: measured on the server, hashing the whole system takes 1.8 s, well
-- within CC's 7 s, and it catches files with the same size and different content.
--
-- The master downloads nothing: it sends what it HAS. Only the master needs internet, and only to
-- update itself.
local function deploy(targets)
    local s = askPassword()
    if not s then return end
    local busy = ui.busy("Updating", "reading my own system...")
    local okMine, mine = pcall(cluster.inventory)
    if not okMine then busy.close() ui.msgbox("Could not read my own system: " .. tostring(mine), "Error") return end

    local summary = {}
    for _, n in ipairs(targets) do
        busy.set(0, "#" .. n.id .. ": asking what it has...")
        -- Generous timeout: the node spends ~1.8 s just computing its hashes.
        local inv, err = netx.ask(n.id, { type = "inventory" }, 20)
        -- A node that cannot answer the inventory is exactly the OLD node, the one that most needs
        -- the update. With no inventory, everything is sent. startup.lua still goes last.
        local noInventory = not inv or type(inv.files) ~= "table"
        if noInventory and not netx.modems()[1] then
            summary[#summary + 1] = "#" .. n.id .. ": no modem here"
        else
            local theirs = noInventory and {} or inv.files
            local toSend, leftover = cluster.diff(mine, theirs)
            local notice1 = noInventory
                and (" (it could not say what it has: " .. tostring(err) .. "; sent everything)") or ""
            if #toSend == 0 then
                summary[#summary + 1] = "#" .. n.id .. ": already the same"
                    .. (#leftover > 0 and (", with " .. #leftover .. " extra file(s)") or "")
            else
                local sent, failure = 0, nil
                for i, path in ipairs(toSend) do
                    busy.set(i / #toSend, "#" .. n.id .. " " .. path)
                    local h = fs.open(path, "r")
                    local data = h and h.readAll() or nil
                    if h then h.close() end
                    if not data then failure = path .. ": could not read it here" break end
                    local r, e = netx.ask(n.id, netx.sign(
                        { type = "sendFile", path = path, content = data, quiet = true }, s), 15)
                    if not r then failure = path .. ": " .. tostring(e) break end
                    sent = sent + 1
                end
                summary[#summary + 1] = string.format("#%d: %d of %d file(s)%s%s%s",
                    n.id, sent, #toSend,
                    #leftover > 0 and (", " .. #leftover .. " extra there") or "",
                    failure and ("  STOPPED AT " .. failure) or "", notice1)
                -- Restart only if everything went through: `mosaic.lib` caches modules, so a new
                -- file only counts after a boot, but restarting in the middle of a broken transfer
                -- is worse.
                if not failure then
                    netx.ask(n.id, netx.sign({ type = "reboot" }, s), 5)
                    summary[#summary] = summary[#summary] .. ", restarting"
                end
            end
        end
    end
    busy.close()
    ui.msgbox(table.concat(summary, "\n"), "Fleet update")
    refresh()
end

-- Cleans up leftovers: files that exist on the node and no longer exist on the master.
--
-- SEPARATE from updating, on purpose. Updating only adds and overwrites, so it is safe to repeat;
-- deleting cannot be undone.
--
-- The list shows BEFORE the confirmation: "delete 12 files" is not enough information to say yes.
local function clean(node)
    local s = askPassword()
    if not s then return end
    local busy = ui.busy("Cleaning", "reading my own system...")
    local okMine, mine = pcall(cluster.inventory)
    if not okMine then busy.close() ui.msgbox(tostring(mine), "Error") return end
    busy.set(0, "asking the node...")
    local inv, err = netx.ask(node.id, { type = "inventory" }, 20)
    busy.close()
    if not inv or type(inv.files) ~= "table" then
        ui.msgbox("The node did not answer: " .. tostring(err), "Error") return
    end

    local _, leftover = cluster.diff(mine, inv.files)
    -- The node decides what it accepts to delete; showing only what it will accept avoids promising
    -- a clean-up that comes back full of refusals.
    local targets = {}
    for _, path in ipairs(leftover) do
        if cluster.canDelete(path) then targets[#targets + 1] = path end
    end
    local protectedFiles = #leftover - #targets
    if #targets == 0 then
        ui.msgbox("Nothing to clean on #" .. node.id .. "."
            .. (protectedFiles > 0 and ("\n\n" .. protectedFiles .. " extra file(s), but outside /os: those are never deleted.") or ""),
            "Clean up")
        return
    end

    local sample = {}
    for i = 1, math.min(#targets, 10) do sample[#sample + 1] = targets[i] end
    if #targets > 10 then sample[#sample + 1] = "... and more: " .. (#targets - 10) end
    if not ui.confirm("Delete from #" .. node.id .. ":\n\n" .. table.concat(sample, "\n")
        .. "\n\nThis cannot be undone.", "Clean up") then return end

    busy = ui.busy("Cleaning #" .. node.id, "")
    local deleted, failures = 0, {}
    for i, path in ipairs(targets) do
        busy.set(i / #targets, path)
        local r, e = netx.ask(node.id, netx.sign({ type = "deleteFile", path = path }, s), 10)
        if r then deleted = deleted + 1 else failures[#failures + 1] = path .. ": " .. tostring(e) end
    end
    busy.close()
    ui.msgbox(deleted .. " of " .. #targets .. " deleted."
        .. (protectedFiles > 0 and ("\n" .. protectedFiles .. " outside /os were kept.") or "")
        .. (#failures > 0 and ("\n\nFailed:\n" .. table.concat(failures, "\n")) or ""), "Clean up")
end

local function actions(n)
    if not n then return end
    local items = {
        { text = "Details", run = function() details(n) end },
        { text = "Remote terminal", run = function()
            mosaic.launchWith({ title = "Remote #" .. n.id }, "/os/apps/remote.lua", tostring(n.id))
        end },
        { text = "Run Lua", run = function()
            local code = ui.prompt("Lua code:", "return os.getComputerLabel()", "Node #" .. n.id)
            if not code then return end
            local r, err = send(n.id, { type = "exec", code = code })
            if not r then ui.msgbox(tostring(err), "Error") return end
            ui.msgbox(((r.output or "") ~= "" and r.output .. "\n" or "")
                .. table.concat(r.returns or {}, "\n"), "Result")
        end },
        { text = "Update this node", run = function()
            if not ui.confirm("Make #" .. n.id .. " identical to this computer?", "Cluster") then return end
            deploy({ n })
        end },
        { text = "Update group " .. (n.group or "no group"), run = function()
            local targets = {}
            for _, x in ipairs(nodes) do
                if (x.group or "no group") == (n.group or "no group")
                    and x.online and x.id ~= os.getComputerID() then targets[#targets + 1] = x end
            end
            if #targets == 0 then ui.msgbox("No node in this group is online.", "Cluster") return end
            if not ui.confirm("Update " .. #targets .. " node(s)?", "Cluster") then return end
            deploy(targets)
        end },
        { text = "Clean up leftovers", run = function() clean(n) end },
        { text = "Restart", run = function()
            if not ui.confirm("Restart node #" .. n.id .. "?", "Cluster") then return end
            local r, err = send(n.id, { type = "reboot" })
            ui.msgbox(r and "Restarting." or tostring(err), "Node #" .. n.id)
            refresh()
        end },
        { text = "Restart group " .. (n.group or "no group"), run = function()
            restartGroup(n.group or "no group")
        end },
        { text = "Forget this node", run = function()
            -- Only makes sense for a node that is never coming back: the list is kept on disk, and
            -- a broken computer would stay as a red reminder forever.
            if not ui.confirm("Remove #" .. n.id .. " from the list?\nIt comes back if it checks in again.",
                "Cluster") then return end
            if mosaic.clusterForget then mosaic.clusterForget(n.id) end
            refresh()
        end },
    }
    local idx = ui.menu(items, 3, 4, math.min(W - 6, 34), { maxH = 10 })
    if idx and items[idx] then items[idx].run() end
end

-- ---------------------------------------------------------------- layout
-- Order matters: the row measures its own height, the footer anchors above it, and the list fills
-- the rest. `fillTo` only sees what is already in the form.
--
-- Scan: who answers on the network but is NOT in the fleet, and why. It exists because of a real
-- case: two computers set as master. A master never checks in (only nodes push), so each one saw
-- only itself and NOTHING warned about it.
local function search()
    status.text = " Searching the network..."
    f:draw()
    local inFleet = {}
    for _, n in ipairs(nodes) do inFleet[n.id] = true end
    local outside, otherMasters = {}, 0
    for _, p in ipairs(netx.peers()) do
        if not inFleet[p.id] then
            local r = netx.ask(p.id, { type = "whoami" }, 2)
            local reason
            if not r then reason = "answers ping but does not know the cluster (old version?)"
            elseif r.role == "master" then
                otherMasters = otherMasters + 1
                reason = "is also set as MASTER, so it never checks in"
            else reason = "is a node of group '" .. tostring(r.group) .. "' but never reached this one" end
            outside[#outside + 1] = string.format("#%d %s\n   %s", p.id, tostring(p.name or "?"), reason)
        end
    end
    if #outside == 0 then
        notice = nil
        ui.msgbox("Every computer that answered is in the fleet.", "Scan")
    else
        notice = otherMasters > 0
            and (otherMasters .. " other master(s) on the network: see Search.")
            or (#outside .. " computer(s) outside the fleet - see Search.")
        ui.msgbox("Outside the fleet:\n\n" .. table.concat(outside, "\n"), "Scan")
    end
    refresh()
end

bar = ui.row(f, { bottom = 0, items = {
    { text = "&Update", onClick = function() refresh() end },
    { text = "&Search", alt = true, onClick = function() search() end },
    { text = "&Actions", alt = true, onClick = function()
        local it = list:getSelected()
        actions(it and it.node)
    end },
    { text = "Se&ttings", alt = true, onClick = function()
        mosaic.launchWith({ title = "Settings" }, "/os/apps/settings.lua")
    end },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 3, w = "fill", fillTo = status, items = {},
    empty = "Computers of the group show up here once they reach the master.",
    onActivate = function(_, item) actions(item and item.node) end })

-- Redraws by itself: a node drops without notice, and a frozen screen lies. Only while the window
-- is in front; netd keeps counting heartbeats anyway.
local HEARTBEAT = 2
local t = os.startTimer(HEARTBEAT)
f.onEvent = function(_, ev, a)
    if ev == "timer" and a == t then
        t = os.startTimer(HEARTBEAT)
        if mosaic.focused() == mosaic.current() then refresh() end
        return true
    end
end

refresh()
f:run()
