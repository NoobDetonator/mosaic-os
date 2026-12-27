-- A fake fleet, to check the cluster panel without starting five computers.
--
-- Replaces the function netd would publish (`mosaic.clusterNodes`) with one that returns made-up
-- nodes. Covers what the screen must draw: more than one group, turtles with and without fuel, a
-- node offline, a long name and the computer itself.
local M = {}

function M.install(api)
    settings.set("mosaic.cluster.role", "master")
    settings.set("mosaic.cluster.group", "base")

    local now = os.epoch("utc")
    local seg = 1000
    local nodes = {
        { id = 0, name = "Main", group = "base", kind = "computer", version = "0.2.0",
          free = 953000000, seen = now, since = now - 3600 * seg,
          peripherals = { "modem", "speaker" } },
        { id = 3, name = "Furnace room", group = "base", kind = "computer", version = "0.2.0",
          free = 940000000, seen = now - 2 * seg, since = now - 1800 * seg,
          peripherals = { "modem", "minecraft:furnace" } },
        { id = 7, name = "miner-north", group = "mine", kind = "turtle", version = "0.2.0",
          free = 900000000, seen = now - 1 * seg, since = now - 600 * seg,
          fuel = 18450, slot = 1, holding = "minecraft:coal",
          peripherals = { "modem" } },
        { id = 8, name = "miner-south", group = "mine", kind = "turtle", version = "0.2.0",
          free = 900000000, seen = now - 240 * seg, since = now - 900 * seg,
          fuel = 0, peripherals = { "modem" } },
        { id = 12, name = "greenhouse", group = "farm", kind = "turtle", version = "0.1.9",
          free = 880000000, seen = now - 4 * seg, since = now - 120 * seg,
          fuel = -1, peripherals = { "modem" } },
        { id = 21, name = "pocket", group = "farm", kind = "pocket", version = "0.2.0",
          free = 500000, seen = now - 3 * seg, since = now - 60 * seg },
    }

    -- `online` is computed, not stored: that is what the cluster really does, and storing it would
    -- leave the screen lying as soon as the clock moved.
    api.clusterNodes = function()
        -- api.lib and not require: plain `require` from here cannot see /os in package.path. Using
        -- the REAL cluster matters: the "who is online" rule tested here is the one the game runs.
        local cluster = api.lib("cluster")
        local t = cluster.roster()
        for _, n in ipairs(nodes) do
            local body = {}
            for k, v in pairs(n) do if k ~= "id" and k ~= "seen" and k ~= "since" then body[k] = v end end
            t:register(n.id, body, n.seen)
            t.nodes[n.id].since = n.since
        end
        return t:list(os.epoch("utc")), "master"
    end
    api.clusterForget = function(id)
        for i, n in ipairs(nodes) do if n.id == id then table.remove(nodes, i) return true end end
        return false
    end
end

return M
