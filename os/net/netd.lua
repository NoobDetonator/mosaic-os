-- Local network between Mosaic computers (rednet, over wired or wireless modems). Runs as a hidden
-- service. Answers requests from other computers and lets you find who is on the network. Commands
-- that change something need the password (mosaic.net.password); with no password set, only queries
-- are answered.
local log = mosaic.lib("log").open("netd")
local netx = mosaic.lib("netx")
local cluster = mosaic.lib("cluster")

local PROTOCOL = netx.PROTOCOL
local myName = netx.name()

local side = netx.open()
if not side then
    log:warn("no modem connected; service on standby")
end
if side then
    rednet.host(PROTOCOL, myName)
    log:info("network open on", side, "as", myName)
end

-- State exposed to the Network app.
local peers = {}
mosaic.netStatus = function()
    return { side = side, name = myName, protected = netx.password() ~= nil, peers = peers }
end

-- Looks for other Mosaic computers: ONE broadcast and a single timeout for everyone to answer.
mosaic.netScan = function(timeout)
    if not side then return {} end
    peers = netx.peers(timeout)
    return peers
end

-- ---------------------------------------------------------------- cluster
-- ONE daemon, not two. `rednet_message` reaches every process, so a second service listening to the
-- same protocol would answer the same request twice.
--
-- The node PUSHES and the master does not ask: a node in an unloaded chunk does not warn and does
-- not pause, it just stops; when it comes back it checks in by itself.
local roster = cluster.isMaster() and cluster.load() or cluster.roster()
local rosterChanged = false

-- The fleet, for the cluster app to draw. Computed on the spot, never stored: "who is online"
-- depends on the clock.
mosaic.clusterNodes = function()
    local now = os.epoch("utc")
    return roster:list(now), cluster.role()
end

-- Removes from the list by hand. Only for a node that is never coming back; one that checks in
-- again reappears by itself.
mosaic.clusterForget = function(id)
    local had = roster:forget(id)
    if had then
        pcall(roster.save, roster)
        log:info("node", id, "removed from the list by hand")
    end
    return had
end

local function jot(id, heartbeat)
    local now = os.epoch("utc")
    local before = roster.nodes[id]
    local wasOnline = before and roster:online(before, now) or false
    local _, fresh = roster:register(id, heartbeat, now)
    -- Writes to disk only when the FLEET changes, not on each heartbeat: fuel and uptime change
    -- every time, and what must survive a restart is who exists.
    if fresh or not wasOnline then rosterChanged = true end
end

-- A heartbeat needs NO password when the master has none: a new node shows up in the list with
-- nothing configured. If the master has one, the heartbeat needs it like any other request.
local function receiveHeartbeat(msg, from)
    -- With a password set, the heartbeat must be signed like any other request: otherwise any
    -- computer could fill the fleet with made-up nodes.
    if netx.password() then
        local ok, err = netx.verify(msg, from)
        if not ok then return nil, err end
    end
    jot(from, msg.node or {})
    return { ok = true }
end

-- The password is read NOW, on each request, so a change in Settings holds without a restart.
local function allowed(msg, from)
    return netx.verify(msg, from)
end

local handlers = {}

function handlers.ping()
    return { name = myName, id = os.getComputerID(), label = os.getComputerLabel(),
        os = mosaic.version.name .. " " .. mosaic.version.version, uptime = os.clock() }
end

function handlers.info()
    local hal = mosaic.lib("hal")
    return { name = myName, id = os.getComputerID(), free = fs.getFreeSpace("/"),
        peripherals = hal.list(), procs = #mosaic.list(), day = os.day(), time = os.time() }
end

function handlers.chat(msg, from)
    mosaic.notify("[" .. tostring(msg.from or from) .. "] " .. tostring(msg.text), 8)
    return { received = true }
end

function handlers.exec(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    local env = setmetatable({}, { __index = _G })
    local buffer = {}
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        buffer[#buffer + 1] = table.concat(parts, "\t")
    end
    local fn, lerr = load(msg.code or "", "=rednet", "t", env)
    if not fn then return nil, "syntax error: " .. tostring(lerr) end
    local res = table.pack(pcall(fn))
    if not res[1] then return nil, tostring(res[2]) end
    local values = {}
    for i = 2, res.n do values[#values + 1] = tostring(res[i]) end
    return { output = table.concat(buffer, "\n"), returns = values }
end

function handlers.launch(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    if not fs.exists(msg.path) then return nil, "file not found" end
    return { pid = mosaic.launch(msg.path) }
end

function handlers.notify(msg)
    mosaic.notify(tostring(msg.text), tonumber(msg.secs))
    return { shown = true }
end

function handlers.sendFile(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    local path = msg.path or ("/home/received_" .. os.epoch("utc") .. ".txt")
    local dir = fs.getDir(path)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local h = fs.open(path, "w")
    if not h then return nil, "could not write" end
    h.write(msg.content or "")
    h.close()
    -- `quiet` for fleet updates: dozens of files would be dozens of notices on the node's screen.
    if not msg.quiet then mosaic.notify("File received: " .. path, 6) end
    return { path = path, size = #(msg.content or "") }
end

function handlers.getFile(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    local h = fs.open(msg.path, "r")
    if not h then return nil, "could not read " .. tostring(msg.path) end
    local content = h.readAll()
    h.close()
    return { path = msg.path, content = content }
end

function handlers.beat(msg, from)
    if not cluster.isMaster() then return nil, "this computer is not the master" end
    return receiveHeartbeat(msg, from)
end

-- Who am I in the cluster. Lets the app ask a node without going through the master.
function handlers.whoami()
    return { role = cluster.role(), group = cluster.group(), node = cluster.heartbeat() }
end

-- Deletes a system file at the master's request. Needs the password, unlike the inventory: reading
-- a hash changes nothing, deleting does.
--
-- `cluster.canDelete` decides what MAY be deleted, not this handler: it is an allow list, in a
-- place where the self-check can test every case.
function handlers.deleteFile(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    local target = cluster.canDelete(msg.path)
    if not target then return nil, "this path cannot be deleted: " .. tostring(msg.path) end
    if not fs.exists(target) then return { path = target, alreadyDone = true } end
    if fs.isDir(target) then return nil, "this is a folder: " .. target end
    local okDel, errDel = pcall(fs.delete, target)
    if not okDel then return nil, tostring(errDel) end
    log:info("deleted at the request of", from, target)
    return { path = target }
end

-- This computer's system, file by file, with sha1. A query, so no password: hashes of open code are
-- no secret, and requiring one would block updating a fleet that has none yet.
--
-- It keeps netd busy for up to ~2 s of CPU, which is why it runs on demand and never periodically.
function handlers.inventory()
    local files, n, bytes = cluster.inventory()
    return { version = mosaic.version and mosaic.version.version or "?",
        files = files, count = n, bytes = bytes }
end

function handlers.shutdown(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    os.queueEvent("netd_shutdown")
    return { ok = true }
end

-- Restarting exists because `mosaic.lib` caches modules: a new file on the node changes nothing
-- until it boots.
--
-- The event goes to the queue instead of restarting here because the answer must go out FIRST.
function handlers.reboot(msg, from)
    local ok, err = allowed(msg, from)
    if not ok then return nil, err end
    os.queueEvent("netd_reboot")
    return { ok = true }
end

-- ---------------------------------------------------------------- loop

-- The heartbeat goes out by broadcast when no master is set, and directly when one is.
local function beat()
    if not side then return end
    -- Never touch the id after signing: it is part of the signature.
    local body = netx.sign({ type = "beat", node = cluster.heartbeat() })
    if cluster.isMaster() then
        -- The master also joins its own list, or it would not show in its own panel.
        jot(os.getComputerID(), body.node)
    end
    local target = cluster.masterId()
    if target then rednet.send(target, body, PROTOCOL)
    elseif not cluster.isMaster() then rednet.broadcast(body, PROTOCOL) end
end

local heartbeatTimer = os.startTimer(cluster.INTERVAL)
beat()

while true do
    local ev = table.pack(os.pullEventRaw())
    local name = ev[1]

    -- A name changed in Settings holds without a restart: announce again with the new name.
    if side then
        local current = netx.name()
        if current ~= myName then
            pcall(rednet.unhost, PROTOCOL)
            myName = current
            rednet.host(PROTOCOL, myName)
            log:info("renamed to", myName)
        end
    end

    if name == "rednet_message" then
        local from, msg, protocol = ev[2], ev[3], ev[4]
        if protocol == PROTOCOL and type(msg) == "table" and msg.type then
            local handler = handlers[msg.type]
            if handler then
                local ok, result, err = pcall(handler, msg, from)
                if not ok then
                    rednet.send(from, { id = msg.id, ok = false, error = tostring(result) }, PROTOCOL)
                elseif result == nil then
                    rednet.send(from, { id = msg.id, ok = false, error = tostring(err) }, PROTOCOL)
                else
                    rednet.send(from, { id = msg.id, ok = true, result = result }, PROTOCOL)
                end
            else
                -- A type this computer does not know: ANSWER saying so instead of staying silent.
                -- Silence makes the caller wait the whole timeout and suspect the network, when it
                -- is just an older Mosaic.
                rednet.send(from, { id = msg.id, ok = false,
                    error = "this computer does not know '" .. tostring(msg.type)
                        .. "' (older Mosaic?)" }, PROTOCOL)
            end
        end

    elseif name == "peripheral" or name == "peripheral_detach" then
        -- ALWAYS call netx.open(). Reopening only when the known modem was gone meant that
        -- attaching a second modem left it closed and half the network invisible. netx.open() skips
        -- the ones already open.
        local before = side
        side = netx.open()
        if side and not before then
            rednet.host(PROTOCOL, myName)
            log:info("modem reconnected on", side)
        end

    elseif name == "timer" and ev[2] == heartbeatTimer then
        heartbeatTimer = os.startTimer(cluster.INTERVAL)
        pcall(beat)
        if rosterChanged and cluster.isMaster() then
            rosterChanged = false
            pcall(function() roster:save() end)
        end

    elseif name == "netd_shutdown" then
        os.shutdown()

    elseif name == "netd_reboot" then
        os.reboot()

    elseif name == "terminate" then
        -- a service does not die on Ctrl+T
    end
end
