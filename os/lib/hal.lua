-- HAL: practical access to peripherals, with Advanced Peripherals 0.7 names (Minecraft 1.16.5).
-- `local hal = mosaic.lib("hal")`
local hal = {}

-- Type names per category. The first one that exists is used.
hal.types = {
    chatBox = { "chatBox" },
    playerDetector = { "playerDetector" },
    environmentDetector = { "environmentDetector" },
    energyDetector = { "energyDetector" },
    blockReader = { "blockReader" },
    geoScanner = { "geoScanner" },
    inventoryManager = { "inventoryManager" },
    redstoneIntegrator = { "redstoneIntegrator" },
    meBridge = { "meBridge" },
    rsBridge = { "rsBridge" },
    colonyIntegrator = { "colonyIntegrator" },
    nbtStorage = { "NBTStorage", "nbtStorage" },
    arController = { "arController" },
    monitor = { "monitor" },
    modem = { "modem" },
    speaker = { "speaker" },
    drive = { "drive" },
    printer = { "printer" },
}

-- Finds a peripheral by nickname (see hal.types) or by raw type.
function hal.find(kind)
    local names = hal.types[kind] or { kind }
    for _, t in ipairs(names) do
        local p = peripheral.find(t)
        if p then return p, t end
    end
    return nil
end

function hal.findAll(kind)
    local names = hal.types[kind] or { kind }
    local out = {}
    for _, t in ipairs(names) do
        for _, p in ipairs({ peripheral.find(t) }) do out[#out + 1] = p end
    end
    return out
end

function hal.has(kind) return hal.find(kind) ~= nil end

-- Lists everything connected: { {name=, type=, methods=n}, ... }
function hal.list()
    local out = {}
    for _, name in ipairs(peripheral.getNames()) do
        local methods = peripheral.getMethods(name)
        out[#out + 1] = {
            name = name,
            type = peripheral.getType(name) or "?",
            methods = methods and #methods or 0,
            side = not name:find("_") and name or nil,
        }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- ---------------------------------------------------------------- energy
-- Works with energyDetector (AP), Powah/Mekanism cells and any block with CC:T's generic
-- energy_storage interface.
function hal.energy(target)
    local p = target
    if type(p) == "string" then p = peripheral.wrap(p) end
    if not p then p = peripheral.find("energy_storage") or hal.find("energyDetector") end
    if not p then return nil end
    local info = { stored = 0, capacity = 0, rate = nil }
    if p.getEnergy then info.stored = p.getEnergy() or 0 end
    if p.getEnergyCapacity then info.capacity = p.getEnergyCapacity() or 0 end
    if p.getEnergyStored then info.stored = p.getEnergyStored() or info.stored end
    if p.getEnergyMaxStored then info.capacity = p.getEnergyMaxStored() or info.capacity end
    if p.getTransferRate then info.rate = p.getTransferRate() end
    if p.getTransferRateLimit then info.limit = p.getTransferRateLimit() end
    info.percent = info.capacity > 0 and (info.stored / info.capacity * 100) or 0
    return info
end

-- ---------------------------------------------------------------- inventories
-- Adds up the items of every connected inventory (or of a given one). Returns {
-- ["minecraft:iron_ingot"] = { count = 12, name = ..., display = ... }, ... }
function hal.items(source)
    local invs = {}
    if source then
        local p = type(source) == "string" and peripheral.wrap(source) or source
        if p then invs[1] = p end
    else
        invs = { peripheral.find("inventory") }
    end
    local totals = {}
    for _, inv in ipairs(invs) do
        if inv.list then
            for slot, item in pairs(inv.list()) do
                local entry = totals[item.name]
                if not entry then
                    entry = { name = item.name, count = 0, slots = {} }
                    totals[item.name] = entry
                end
                entry.count = entry.count + item.count
                entry.slots[#entry.slots + 1] = slot
            end
        end
    end
    return totals
end

-- Total of one item across every inventory.
function hal.countItem(name)
    local t = hal.items()
    return t[name] and t[name].count or 0
end

-- ---------------------------------------------------------------- ME / RS bridge
-- One interface for Applied Energistics (meBridge) and Refined Storage (rsBridge).
function hal.storage()
    local bridge, kind = hal.find("meBridge")
    if bridge then kind = "me" else bridge, kind = hal.find("rsBridge"), "rs" end
    if not bridge then return nil end
    local s = { raw = bridge, kind = kind }
    function s.items() return bridge.listItems and bridge.listItems() or {} end
    function s.item(filter) return bridge.getItem and bridge.getItem(filter) or nil end
    function s.count(name)
        local it = s.item({ name = name })
        return it and it.amount or 0
    end
    function s.craft(filter) return bridge.craftItem and bridge.craftItem(filter) or nil end
    function s.isCrafting(filter) return bridge.isItemCrafting and bridge.isItemCrafting(filter) or false end
    function s.energy()
        if bridge.getEnergyStorage then
            return { stored = bridge.getEnergyStorage() or 0, capacity = bridge.getMaxEnergyStorage and bridge.getMaxEnergyStorage() or 0 }
        end
        return nil
    end
    function s.exportTo(filter, direction) return bridge.exportItem and bridge.exportItem(filter, direction) or nil end
    function s.importFrom(filter, direction) return bridge.importItem and bridge.importItem(filter, direction) or nil end
    return s
end

-- ---------------------------------------------------------------- chat / players
function hal.chat(message, prefix)
    local box = hal.find("chatBox")
    if not box then return false, "no chatBox connected" end
    return box.sendMessage(message, prefix or "Mosaic")
end

function hal.chatTo(player, message, prefix)
    local box = hal.find("chatBox")
    if not box then return false, "no chatBox connected" end
    if box.sendMessageToPlayer then return box.sendMessageToPlayer(message, player, prefix or "Mosaic") end
    return false, "chatBox has no sendMessageToPlayer"
end

function hal.players()
    local d = hal.find("playerDetector")
    if not d then return {} end
    return d.getOnlinePlayers and d.getOnlinePlayers() or {}
end

function hal.playersNear(range)
    local d = hal.find("playerDetector")
    if not d or not d.getPlayersInRange then return {} end
    return d.getPlayersInRange(range or 16)
end

-- ---------------------------------------------------------------- redstone
-- Takes computer sides ("top") or a connected redstoneIntegrator.
function hal.setRedstone(side, on, integrator)
    if integrator then
        local p = type(integrator) == "string" and peripheral.wrap(integrator) or integrator
        if p and p.setOutput then p.setOutput(side, on) return true end
        return false
    end
    redstone.setOutput(side, on and true or false)
    return true
end

function hal.getRedstone(side, integrator)
    if integrator then
        local p = type(integrator) == "string" and peripheral.wrap(integrator) or integrator
        if p and p.getInput then return p.getInput(side) end
        return false
    end
    return redstone.getInput(side)
end

function hal.pulse(side, secs)
    hal.setRedstone(side, true)
    sleep(secs or 0.2)
    hal.setRedstone(side, false)
end

-- ---------------------------------------------------------------- monitors

-- Every monitor, WITH its name and current size. The name is what comes in `monitor_touch` and
-- `peripheral_detach`, and it tells which app is on which wall. That is why `hal.findAll` cannot be
-- used: it loses the name.
function hal.monitors()
    local out = {}
    if not peripheral then return out end
    local ok, names = pcall(peripheral.getNames)
    if not ok or not names then return out end
    for _, name in ipairs(names) do
        if peripheral.getType(name) == "monitor" then
            local m = peripheral.wrap(name)
            -- A monitor broken in the game between getNames and wrap: leave it out, do not crash.
            local okSize, w, h = pcall(function() return m.getSize() end)
            if m and okSize then
                out[#out + 1] = { name = name, p = m, w = w, h = h }
            end
        end
    end
    return out
end

-- The largest text scale that still fits the content: large text reads from afar, but must not
-- squeeze what is written. Measured on the server: a 2x2 monitor only works at 0.5 (36x10); a
-- larger one takes 1 and reads much better from afar.
function hal.fitMonitor(m, minW, minH, wideW)
    minW, minH = minW or 26, minH or 8
    -- If the smallest scale gives a wide screen, it wins: the only one that allows a two-column
    -- layout.
    if wideW then
        local ok = pcall(m.setTextScale, 0.5)
        if ok and select(1, m.getSize()) >= wideW then return 0.5 end
    end
    -- Otherwise the LARGEST scale that still fits: on a small monitor, reading from afar beats
    -- squeezing.
    for _, s in ipairs({ 5, 4, 3, 2, 1.5, 1, 0.5 }) do
        if pcall(m.setTextScale, s) then
            local mw, mh = m.getSize()
            if mw >= minW and mh >= minH then return s end
        end
    end
    pcall(m.setTextScale, 0.5)
    return 0.5
end

-- Prepares a monitor: scale, clear, and returns the object.
function hal.monitor(scale, name)
    local mon = name and peripheral.wrap(name) or peripheral.find("monitor")
    if not mon then return nil end
    if scale then mon.setTextScale(scale) end
    mon.setBackgroundColor(colors.black)
    mon.setTextColor(colors.white)
    mon.clear()
    mon.setCursorPos(1, 1)
    return mon
end

-- ---------------------------------------------------------------- environment
function hal.environment()
    local d = hal.find("environmentDetector")
    if not d then return nil end
    local env = {}
    local function try(key, fn) if fn then local ok, v = pcall(fn) if ok then env[key] = v end end end
    try("time", d.getTime)
    try("biome", d.getBiome)
    try("raining", d.isRaining)
    try("thunder", d.isThunder)
    try("sunny", d.isSunny)
    try("moon", d.getMoonName)
    try("dimension", d.getDimension)
    try("light", d.getDayLightLevel)
    try("radiation", d.getRadiationRaw)
    return env
end

-- ---------------------------------------------------------------- drives (floppy)
-- Returns one item per disk drive, empty or not. `mount` is where CC mounted the disk (/disk,
-- /disk2, ...), which is what the Files sidebar opens.
--
-- The `disk` API is only a stub in the JS emulator: test disks on CraftOS-PC or in the game, never
-- in `tools/test.js`.
function hal.drives()
    local out = {}
    if not disk then return out end
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.getType(name) == "drive" then
            local ok, present = pcall(disk.isPresent, name)
            present = ok and present or false
            local d = { side = name, present = present }
            if present then
                local function try(fn) local o, v = pcall(fn, name) return o and v or nil end
                d.mount = try(disk.getMountPath)
                d.id = try(disk.getID)
                d.hasData = try(disk.hasData) or false
                d.hasAudio = try(disk.hasAudio) or false
                d.label = try(disk.getLabel)
                if not d.label or d.label == "" then
                    d.label = d.hasAudio and "Music disc" or ("Floppy " .. tostring(d.id or "?"))
                end
            end
            out[#out + 1] = d
        end
    end
    return out
end

return hal
