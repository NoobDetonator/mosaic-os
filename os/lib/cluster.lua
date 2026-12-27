-- The cluster: role, group, heartbeat and the node table.
--
-- Only the RULES live here, with no network and no disk in the way: netd sends messages, the app
-- draws. That makes the part that decides who is online testable without two computers.
--
--   local cluster = mosaic.lib("cluster")
--   cluster.role()            -- "master" or "node"
--   cluster.heartbeat()       -- what this computer has to say about itself
--   local t = cluster.roster()
--   t:register(7, heartbeat, now)
--
-- The WHOLE DESIGN comes from one CC fact: when nobody is nearby the chunk unloads and the computer
-- **does not pause**; it loses its running state and comes back to an empty shell. So:
--
--   * the node PUSHES, the master does not ask. A reborn node simply starts checking in again;
--   * the master's table goes to DISK, or restarting the master would erase the whole fleet;
--   * nothing that matters stays only in memory.
local cluster = {}

-- How often, in seconds, a node checks in, and how many missed heartbeats count as offline. Three
-- on purpose: one missed is the network, two is bad luck, three is absence.
cluster.INTERVAL = 5
cluster.MISSING = 3

cluster.FILE = "/os/var/cluster/nodes.json"

-- ---------------------------------------------------------------- this computer

-- Every settings read goes through here. The self-check used to change the real `settings` and
-- restore them at the end, but "at the end" never comes when an assertion fails, and a
-- `settings.save()` in between sent the test value to DISK. Now the test swaps this function for a
-- fake table.
function cluster.config(key)
    return settings.get(key)
end

function cluster.role()
    local r = cluster.config("mosaic.cluster.role")
    return (r == "master") and "master" or "node"
end

function cluster.isMaster() return cluster.role() == "master" end

function cluster.group()
    local g = cluster.config("mosaic.cluster.group")
    if g == nil or g == "" then return "no group" end
    return g
end

-- The master id, when set. Without it the heartbeat goes out by broadcast and any master on the
-- network picks it up: a node works with nothing configured.
function cluster.masterId()
    local m = tonumber(cluster.config("mosaic.cluster.master"))
    return m
end

-- The kind comes from the environment, not from a setting: one less thing to get wrong.
function cluster.kind()
    if turtle then return "turtle" end
    if pocket then return "pocket" end
    return "computer"
end

-- Turtle fuel. `getFuelLevel` returns the string "unlimited" when the server turned consumption
-- off; it is not a number, and comparing it with a limit crashes the service.
function cluster.fuelText()
    if not turtle then return nil end
    local ok, v = pcall(turtle.getFuelLevel)
    if not ok then return nil end
    if v == "unlimited" then return -1 end        -- -1 means "unlimited"
    return tonumber(v)
end

-- What this computer has to say about itself: the body of the heartbeat.
function cluster.heartbeat()
    local netx = require("lib.netx")
    local hal = require("lib.hal")
    local b = {
        name = netx.name(),
        group = cluster.group(),
        kind = cluster.kind(),
        version = mosaic.version and mosaic.version.version or "?",
        free = fs.getFreeSpace("/"),
        uptime = os.clock(),
    }
    local okP, list = pcall(hal.list)
    if okP and type(list) == "table" then
        local names = {}
        for _, p in ipairs(list) do names[#names + 1] = p.type or p.name or "?" end
        table.sort(names)
        b.peripherals = names
    end
    if turtle then
        b.fuel = cluster.fuelText()
        local okS, s = pcall(turtle.getSelectedSlot)
        if okS then
            b.slot = s
            local okI, item = pcall(turtle.getItemDetail, s)
            if okI and item then b.holding = item.name end
        end
    end
    return b
end

-- ---------------------------------------------------------------- inventory
-- What the system IS, file by file, with each sha1. It lets the master say "your /os/lib/ui.lua is
-- not the same as mine" without downloading anything.
--
-- Measured on the server (CC:T 1.101.3): 341 KB/s, so well under 2 s of CPU for the whole system
-- and 147 ms for the largest file, against CC's 7 s per resume.
--
-- /os/var is left out: it is runtime state (logs, seeded.json), different on each computer.
cluster.ROOTS = { "/startup.lua", "/os" }
cluster.IGNORE = { ["os/var"] = true }

function cluster.inventory()
    local update = require("lib.update")
    local out, n, bytes = {}, 0, 0
    local function walk(path)
        if cluster.IGNORE[path] then return end
        if not fs.exists(path) then return end
        if fs.isDir(path) then
            for _, name in ipairs(fs.list(path)) do walk(fs.combine(path, name)) end
            return
        end
        local h = fs.open(path, "r")
        if not h then return end
        local data = h.readAll() or ""
        h.close()
        out["/" .. path] = update.sha1(data)
        n, bytes = n + 1, bytes + #data
    end
    for _, r in ipairs(cluster.ROOTS) do walk((r:gsub("^/", ""))) end
    return out, n, bytes
end

-- What is missing or different on the OTHER computer, compared with this one. Returns the list of
-- paths to send and the list of leftovers there.
--
-- `startup.lua` goes LAST on purpose: if the transfer dies halfway, the node has a mixed system but
-- a boot that still works, and `wget run install.lua` fixes it. Half a startup.lua means walking to
-- the block in the world.
function cluster.diff(mine, theirs)
    local toSend, leftover = {}, {}
    for path, hash in pairs(mine) do
        if theirs[path] ~= hash then toSend[#toSend + 1] = path end
    end
    for path in pairs(theirs) do
        if mine[path] == nil then leftover[#leftover + 1] = path end
    end
    table.sort(toSend, function(a, b)
        local sa, sb = a == "/startup.lua", b == "/startup.lua"
        if sa ~= sb then return sb end
        return a < b
    end)
    table.sort(leftover)
    return toSend, leftover
end

-- A path the master may ask a node to DELETE. Returns the normalised path, or false.
--
-- This is the only destructive thing that travels over the network, so it is an allow list:
--
--   * only inside /os, which is what the inventory covers. /home holds the PERSON's files;
--   * never /os/var, which is runtime state and in nobody's inventory;
--   * never startup.lua, because deleting the boot leaves the computer unreachable.
--
-- `fs.combine(p, "")` normalises and resolves "..", so "/os/../home/x" does not escape: it becomes
-- "home/x" and falls outside /os.
function cluster.canDelete(path)
    if type(path) ~= "string" or path == "" then return false end
    local ok, cleaned = pcall(fs.combine, path, "")
    if not ok or cleaned == "" then return false end
    if cleaned ~= "os" and cleaned:sub(1, 3) ~= "os/" then return false end
    if cleaned == "os" then return false end                       -- the whole of /os, never
    if cleaned == "os/var" or cleaned:sub(1, 7) == "os/var/" then return false end
    return "/" .. cleaned
end

-- ---------------------------------------------------------------- node table

local Roster = {}
Roster.__index = Roster

function cluster.roster(nodes)
    return setmetatable({ nodes = nodes or {} }, Roster)
end

-- Stores a node's heartbeat. `now` comes from outside (milliseconds) so the self-check can move the
-- clock without waiting.
function Roster:register(id, heartbeat, now)
    id = tonumber(id)
    if not id then return nil end
    local n = self.nodes[id] or { id = id, since = now }
    n.id = id
    n.seen = now
    -- Only what we know how to draw, and only in the right type. The heartbeat comes from the
    -- network: a field of an unexpected type would break the list sorting and take the panel down.
    -- A missing field does NOT erase what was known, except for what the turtle holds, which must
    -- be able to become "nothing".
    local EXPECTED = {
        name = "string", group = "string", kind = "string", version = "string",
        free = "number", uptime = "number", fuel = "number", slot = "number",
        holding = "string", peripherals = "table",
    }
    for k, kind in pairs(EXPECTED) do
        local v = (heartbeat or {})[k]
        if type(v) == kind then n[k] = v end
    end
    if type(heartbeat) == "table" and heartbeat.holding == nil then n.holding = nil end
    local fresh = self.nodes[id] == nil
    self.nodes[id] = n
    return n, fresh
end

function Roster:forget(id)
    id = tonumber(id)
    local had = self.nodes[id] ~= nil
    self.nodes[id] = nil
    return had
end

-- Online = checked in within the last MISSING heartbeats.
function Roster:online(n, now)
    return (now - (n.seen or 0)) <= cluster.INTERVAL * cluster.MISSING * 1000
end

-- The list ready to draw: by group, and by id inside the group. Sorted because `pairs` returns a
-- different order on each call, and the row you were about to click would move under the pointer.
function Roster:list(now)
    local out = {}
    for _, n in pairs(self.nodes) do
        n.online = self:online(n, now)
        out[#out + 1] = n
    end
    table.sort(out, function(a, b)
        local ga, gb = a.group or "no group", b.group or "no group"
        if ga ~= gb then return ga < gb end
        return a.id < b.id
    end)
    return out
end

function Roster:count(now)
    local total, online = 0, 0
    for _, n in pairs(self.nodes) do
        total = total + 1
        if self:online(n, now) then online = online + 1 end
    end
    return total, online
end

-- Disk. Restarting the master must not erase the fleet: a node in an unloaded chunk sends no
-- heartbeat at all, so the master would not know it exists.
function Roster:save(path)
    path = path or cluster.FILE
    local dir = fs.getDir(path)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local h = fs.open(path, "w")
    if not h then return false end
    local list = {}
    for _, n in pairs(self.nodes) do list[#list + 1] = n end
    h.write(textutils.serialiseJSON({ nodes = list }))
    h.close()
    return true
end

function cluster.load(path)
    path = path or cluster.FILE
    local t = cluster.roster()
    if not fs.exists(path) then return t end
    local h = fs.open(path, "r")
    if not h then return t end
    local body = h.readAll()
    h.close()
    local ok, data = pcall(textutils.unserialiseJSON, body)
    if not ok or type(data) ~= "table" or type(data.nodes) ~= "table" then return t end
    for _, n in ipairs(data.nodes) do
        if tonumber(n.id) then t.nodes[tonumber(n.id)] = n end
    end
    return t
end

-- ---------------------------------------------------------------- self-check

function cluster.demo()
    local t = cluster.roster()
    local t0 = 1000000

    -- The first heartbeat comes in as a new node.
    local n, fresh = t:register(7, { name = "seven", group = "mine", kind = "turtle", fuel = 500 }, t0)
    assert(fresh == true and n.name == "seven", "the first heartbeat should count as new")
    local _, fresh2 = t:register(7, { name = "seven", fuel = 480 }, t0 + 5000)
    assert(fresh2 == false, "a second heartbeat from the same node is not a new node")
    assert(t.nodes[7].fuel == 480, "the new heartbeat should update the fuel")
    assert(t.nodes[7].group == "mine", "a field missing from the new heartbeat must not vanish")
    assert(t.nodes[7].since == t0, "'since' must be the one from the first time")

    -- Three missed heartbeats = offline. Two still count as online.
    local win = cluster.INTERVAL * cluster.MISSING * 1000
    assert(t:online(t.nodes[7], t0 + 5000 + win), "inside the window it is still online")
    assert(not t:online(t.nodes[7], t0 + 5000 + win + 1), "past the window: offline")

    -- Order: by group, and by id inside the group.
    t:register(3, { name = "three", group = "mine" }, t0)
    t:register(9, { name = "nine", group = "farm" }, t0)
    t:register(1, { name = "one", group = "farm" }, t0)
    local list = t:list(t0)
    local order = {}
    for _, x in ipairs(list) do order[#order + 1] = x.group .. "/" .. x.id end
    assert(table.concat(order, " ") == "farm/1 farm/9 mine/3 mine/7",
        "wrong order: " .. table.concat(order, " "))

    -- The count separates who is online from who is gone.
    local total, online = t:count(t0 + win + 1)
    assert(total == 4, "there should be four nodes, got " .. total)
    assert(online == 1, "only 7 checked in later; 1 should be online, got " .. online)

    assert(t:forget(3) == true and t.nodes[3] == nil, "forget did not remove the node")
    assert(t:forget(3) == false, "forgetting twice must not claim it removed something")

    -- Disk: saving and loading must give back the same fleet.
    local tmp = "/tmp_cluster_test.json"
    assert(t:save(tmp), "could not save the roster")
    local t2 = cluster.load(tmp)
    local a, b = t2:count(t0)
    assert(a == 3, "loaded " .. a .. " nodes, should be 3")
    assert(t2.nodes[7].name == "seven" and t2.nodes[7].group == "mine", "the fields did not come back")
    assert(b >= 0, "count must not blow up after loading")
    fs.delete(tmp)

    -- A missing file gives an empty table, not an error: a new master starts from zero.
    assert(select(1, cluster.load("/does/not/exist.json"):count(t0)) == 0,
        "with no file it should start with an empty fleet")

    -- A broken file must not bring the service down either.
    local h = fs.open(tmp, "w") h.write("{this is not json") h.close()
    assert(select(1, cluster.load(tmp):count(t0)) == 0, "broken json should become an empty fleet")
    fs.delete(tmp)

    -- Role and group come from the settings, with unsurprising defaults. Uses FAKE settings: a test
    -- does not reconfigure the machine it runs on.
    local real = cluster.config
    local fake = {}
    cluster.config = function(k) return fake[k] end
    local okTest, errText = pcall(function()
        assert(cluster.role() == "node", "with nothing set, the computer is a node, not a master")
        assert(not cluster.isMaster(), "with nothing set, nobody is the master")
        fake["mosaic.cluster.role"] = "master"
        assert(cluster.isMaster(), "the master role did not take")
        fake["mosaic.cluster.group"] = ""
        assert(cluster.group() == "no group", "an empty group needs a name, or the list has no header")
        fake["mosaic.cluster.group"] = "north-mine"
        assert(cluster.group() == "north-mine", "the group was not read")
        fake["mosaic.cluster.master"] = "7"
        assert(cluster.masterId() == 7, "the master id was not read as a number")
    end)
    -- ALWAYS restores, even when the assertion fails.
    cluster.config = real
    assert(okTest, errText)
    assert(cluster.config == real, "the self-check did not restore the settings reader")

    -- Difference between two inventories: what to send and what is left over.
    local mine = { ["/startup.lua"] = "aaa", ["/os/a.lua"] = "bbb", ["/os/b.lua"] = "ccc" }
    local theirs = { ["/startup.lua"] = "aaa", ["/os/a.lua"] = "XXX", ["/os/old.lua"] = "zzz" }
    local toSend, leftover = cluster.diff(mine, theirs)
    assert(table.concat(toSend, " ") == "/os/a.lua /os/b.lua",
        "wrong diff: " .. table.concat(toSend, " "))
    assert(table.concat(leftover, " ") == "/os/old.lua", "did not find the leftover file")

    -- Equal files stay out of the list: updating an up-to-date node must send nothing.
    assert(#select(1, cluster.diff(mine, mine)) == 0, "sent a file to a node that was already identical")

    -- And startup.lua goes LAST, always. Half a startup means walking to the block in the world.
    local m2 = cluster.diff({ ["/startup.lua"] = "1", ["/os/z.lua"] = "1", ["/os/a.lua"] = "1" }, {})
    assert(m2[#m2] == "/startup.lua", "startup.lua must be last, got " .. tostring(m2[#m2]))
    assert(m2[1] == "/os/a.lua", "the rest stays in alphabetical order")

    -- Deleting over the network is the only destructive thing here, so the rule is tested closely.
    assert(cluster.canDelete("/os/apps/old.lua") == "/os/apps/old.lua", "refused a legitimate path")
    assert(cluster.canDelete("os/apps/old.lua") == "/os/apps/old.lua", "it also works without the leading slash")
    assert(cluster.canDelete("/startup.lua") == false, "deleting the boot file would leave the node unreachable")
    assert(cluster.canDelete("/home/photo.nfp") == false, "the person's files are never deleted")
    assert(cluster.canDelete("/os/var/log/kernel.log") == false, "/os/var is runtime state")
    assert(cluster.canDelete("/os/var") == false, "nor the whole of /os/var")
    assert(cluster.canDelete("/os") == false, "never the whole of /os")
    assert(cluster.canDelete("/") == false, "never the root")
    assert(cluster.canDelete("") == false, "empty is not a path")
    assert(cluster.canDelete(nil) == false, "nil is not a path")
    assert(cluster.canDelete(42) == false, "a number is not a path")
    -- Escaping with ".." is the classic way: fs.combine resolves it before the rule looks.
    assert(cluster.canDelete("/os/../home/x") == false, "escaped /os through ..")
    assert(cluster.canDelete("/os/apps/../../startup.lua") == false, "reached the boot file through ..")
    assert(cluster.canDelete("/os/apps/../var/log/x") == false, "reached /os/var through ..")

    -- The heartbeat says the basics about this computer, with no network needed.
    local b2 = cluster.heartbeat()
    assert(b2.name and b2.name ~= "", "the heartbeat needs a name")
    assert(b2.kind == "computer" or b2.kind == "turtle" or b2.kind == "pocket",
        "unexpected kind: " .. tostring(b2.kind))
    assert(type(b2.free) == "number", "the heartbeat must report the free space")

    return true
end

return cluster
