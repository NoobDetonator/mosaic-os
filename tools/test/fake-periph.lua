-- Fake peripherals for the emulator: speaker and monitor.
--
-- The emulator has no peripherals at all, and headless CraftOS-PC refuses monitors with "Monitors
-- are not available in this mode". Without this, sound and multi-screen would have no test outside
-- the game.
--
-- It installs over the global peripheral functions, so it holds for the whole process. `find`
-- returns SEVERAL results, as varargs, like CC's.

-- The emulator runs on fengari (5.3) and CC on 5.1: covers both.
local unpack = table.unpack or unpack

local M = {}
M.items = {}          -- insertion order: { { name =, kinds =, obj = }, ... }

function M.add(name, kinds, obj)
    M.items[#M.items + 1] = { name = name, kinds = kinds, obj = obj }
    return obj
end

-- Removes a peripheral, like breaking the block in the game. Returns what was removed so the test
-- can attach it again and check that the system recovers.
function M.remove(name)
    for i, it in ipairs(M.items) do
        if it.name == name then
            table.remove(M.items, i)
            os.queueEvent("peripheral_detach", name)
            return it
        end
    end
end

function M.readd(it)
    M.items[#M.items + 1] = it
    os.queueEvent("peripheral", it.name)
    return it.obj
end

-- A speaker that writes down what it played instead of making noise.
--   spk.notes    list of { instrument, volume, pitch }
--   spk.samples  total samples accepted by playAudio
--   spk.full     when true, playAudio refuses (simulates the full in-game queue)
function M.speaker(name)
    local s = { notes = {}, sounds = {}, samples = 0, full = false, halted = 0 }
    s.playNote = function(instrument, volume, pitch)
        s.notes[#s.notes + 1] = { instrument, volume, pitch }
        return true
    end
    s.playSound = function(name, volume, pitch)
        s.sounds[#s.sounds + 1] = { name, volume, pitch }
        return true
    end
    s.playAudio = function(buffer)
        if s.full then return false end
        s.samples = s.samples + #buffer
        return true
    end
    s.stop = function() s.halted = s.halted + 1 end
    M.add(name, { "speaker" }, s)
    return s
end

-- Fake monitor: a real terminal inside (a window over its own buffer), so the compositor has
-- somewhere to write and the test has something to read.
--
-- `scale` changes the size as in the game: the larger the scale, the fewer characters fit.
function M.monitor(name, cols, rows)
    local m = { beeps = 0, scale = 1 }
    -- The parent is the native terminal, not the current one: a fake monitor is usually larger than
    -- its creator's window. It never shows on screen; it is only a buffer the test reads with
    -- getLine.
    local parent = (term.native and term.native()) or term.current()
    local base = window.create(parent, 1, 1, cols, rows, false)
    for k, v in pairs(base) do m[k] = v end

    m.getSize = function() return cols, rows end
    m.setTextScale = function(e)
        if type(e) ~= "number" or e < 0.5 or e > 5 or (e * 2) % 1 ~= 0 then
            error("Expected number between 0.5 and 5", 2)
        end
        -- The game recomputes the size from the scale. Here scale 1 is the requested size and the
        -- others are proportional, enough for the code that looks for a fitting scale to have a
        -- choice.
        m.scale = e
        cols = math.max(1, math.floor(m.baseCols / e))
        rows = math.max(1, math.floor(m.baseRows / e))
        base.reposition(1, 1, cols, rows)
        os.queueEvent("monitor_resize", name)
    end
    m.getTextScale = function() return m.scale end
    -- For the test to read what was drawn.
    m.getLine = function(y) return base.getLine(y) end
    m.baseCols, m.baseRows = cols, rows
    m.line = function(y)
        local ok, text = pcall(base.getLine, y)
        return ok and text or ""
    end
    m.screen = function()
        local t = {}
        for y = 1, rows do t[#t + 1] = m.line(y) end
        return table.concat(t, "\n")
    end
    -- A player's touch (right click on the monitor).
    m.play = function(x, y)
        m.beeps = m.beeps + 1
        os.queueEvent("monitor_touch", name, x, y)
    end

    M.add(name, { "monitor" }, m)
    return m
end

-- Fake HTTP, event based. The emulator has no network and CraftOS has a REAL one; neither can test
-- the music service, which needs known answers and no internet.
--
-- Replaces the global `http`, so it holds for the whole process.
--
--   local h = fake.http()
--   h.respond("/api/music", '{"id":"abc",...}')      -- matches part of the URL
--   h.respond("/api/audio/", function(url) return ... end)
function M.http()
    local h = { requests = {}, replies = {} }

    -- `status` >= 400 turns the request into http_failure WITH a body, which is how CC delivers a
    -- 502: the real reason is in the body, not in the event message.
    function h.respond(pattern, body, code)
        h.replies[#h.replies + 1] = { pattern = pattern, body = body, code = code }
    end

    local function findOne(url)
        -- Back to front: a new answer beats the old one for the same pattern, which is how the test
        -- changes what the relay "answers" halfway through.
        for i = #h.replies, 1, -1 do
            local r = h.replies[i]
            if url:find(r.pattern, 1, true) then
                local c = r.body
                if type(c) == "function" then c = c(url) end
                return c, r.code
            end
        end
    end

    local function handle(body, code)
        return {
            readAll = function() return body end,
            readLine = function() return (body:gmatch("[^\n]*")()) end,
            read = function(n) return body:sub(1, n or 1) end,
            close = function() end,
            getResponseCode = function() return code or 200 end,
            getResponseHeaders = function() return {} end,
        }
    end

    http = {
        checkURL = function() return true end,
        checkURLAsync = function() return true end,
        get = function(url)
            h.requests[#h.requests + 1] = url
            local c, status = findOne(url)
            if c then return handle(c, status) end
            return nil, "no fake answer for " .. url
        end,
        post = function(url) return nil, "unexpected post in the test: " .. url end,
        request = function(url)
            h.requests[#h.requests + 1] = url
            local c, status = findOne(url)
            if c and status and status >= 400 then
                os.queueEvent("http_failure", url, "Bad Gateway", handle(c, status))
            elseif c then
                os.queueEvent("http_success", url, handle(c))
            else
                os.queueEvent("http_failure", url, "no fake answer")
            end
        end,
        websocket = function() return false, "no websocket in the test" end,
        websocketAsync = function(url) os.queueEvent("websocket_failure", url, "no websocket in the test") end,
    }
    return h
end

function M.install()
    local function search(name)
        for _, it in ipairs(M.items) do if it.name == name then return it end end
    end

    peripheral.getNames = function()
        local n = {}
        for _, it in ipairs(M.items) do n[#n + 1] = it.name end
        return n
    end
    peripheral.isPresent = function(name) return search(name) ~= nil end
    peripheral.wrap = function(name)
        local it = search(name)
        return it and it.obj or nil
    end
    peripheral.getType = function(name)
        local it = search(name)
        if not it then return nil end
        return unpack(it.kinds)
    end
    peripheral.hasType = function(name, kind)
        local it = search(name)
        if not it then return nil end
        for _, t in ipairs(it.kinds) do if t == kind then return true end end
        return false
    end
    peripheral.getMethods = function(name)
        local it = search(name)
        if not it then return nil end
        local m = {}
        for k, v in pairs(it.obj) do if type(v) == "function" then m[#m + 1] = k end end
        return m
    end
    peripheral.getName = function(obj)
        for _, it in ipairs(M.items) do if it.obj == obj then return it.name end end
    end
    -- Varargs, like CC: `{ peripheral.find("monitor") }` must give all of them.
    peripheral.find = function(kind, filter)
        local out = {}
        for _, it in ipairs(M.items) do
            for _, t in ipairs(it.kinds) do
                if t == kind then
                    if not filter or filter(it.name, it.obj) then out[#out + 1] = it.obj end
                    break
                end
            end
        end
        return unpack(out)
    end
    peripheral.call = function(name, method, ...)
        local it = search(name)
        if not it or not it.obj[method] then error("No such method " .. tostring(method), 2) end
        return it.obj[method](...)
    end
end

return M
