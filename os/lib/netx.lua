-- Talk between Mosaic computers: the protocol, request/answer and the scan.
--
--   local netx = mosaic.lib("netx")
--   local info = netx.ask(7, { type = "ping" })          -- one computer
--   local all = netx.askAll({ type = "ping" })           -- the whole network, one timeout
--
-- Two facts from the CC documentation that shape the design:
--
--   * `rednet.send` returning `true` **does not guarantee delivery**, and there is no ordering.
--     So every exchange is a request/answer with a timeout. Whoever does not answer is not
--     necessarily dead.
--   * any computer can **pretend to be another**. The correlation checks the sender along with
--     the request number, and a command that changes something needs the password.
local netx = {}

netx.PROTOCOL = "mosaic"

-- Default timeouts, in one place. Five seconds for a question to one computer (it may be busy), one
-- and a half to scan the network (everyone answers right away).
netx.TIMEOUT = 5
netx.SCAN_TIMEOUT = 1.5

-- ---------------------------------------------------------------- identity

-- Request number, unique. `os.epoch("utc")` alone gives two requests in the same millisecond the
-- same number, and the answer to one would match the wait of the other. The counter settles it, and
-- the computer id in front keeps two computers from generating the same number.
local counter = 0
function netx.newId()
    counter = counter + 1
    return os.getComputerID() .. "-" .. os.epoch("utc") .. "-" .. counter
end

-- Name and password are read NOW, on every call, and not kept in a local at the start of the
-- program: otherwise changing the password in Settings would do nothing until a restart.
function netx.name()
    return settings.get("mosaic.net.name") or os.getComputerLabel() or ("pc" .. os.getComputerID())
end

function netx.password()
    local s = settings.get("mosaic.net.password")
    if s == "" then return nil end
    return s
end

-- ---------------------------------------------------------------- modem

-- Every connected modem, and what each one is.
function netx.modems()
    local out = {}
    for _, s in ipairs(peripheral.getNames()) do
        if peripheral.getType(s) == "modem" then
            local m = peripheral.wrap(s)
            local noCable = false
            if m and m.isWireless then
                local ok, v = pcall(m.isWireless)
                noCable = ok and v or false
            end
            out[#out + 1] = { side = s, wireless = noCable }
        end
    end
    return out
end

-- Opens ALL modems, not the first one found. A real server computer had TWO, a wireless one below
-- and a wired one behind. The order of `getNames` is no promise, so opening "the first" could leave
-- half the fleet unreachable with no error on screen.
--
-- rednet accepts several open modems: a message comes in through any of them and goes out through
-- all.
function netx.open()
    local opened = {}
    for _, m in ipairs(netx.modems()) do
        if not rednet.isOpen(m.side) then pcall(rednet.open, m.side) end
        if rednet.isOpen(m.side) then opened[#opened + 1] = m.side end
    end
    return opened[1], opened
end

-- The first modem, for whoever only needs to know whether there is one.
function netx.side()
    local m = netx.modems()[1]
    return m and m.side or nil
end

-- ---------------------------------------------------------------- asking

-- ---------------------------------------------------------------- signature
-- The password does NOT travel. What goes is a SIGNATURE: HMAC-SHA1 of the content, with the
-- password as the key. Without the password nobody can produce it, and listening to the network
-- does not reveal it.
--
-- Signing alone is not enough, because a signed message captured today would still be valid
-- tomorrow. Two locks against replay:
--   * `t` - the clock. Every computer on a server reads the same os.epoch("utc"), so the
--     window can be short.
--   * `id` - the request number, kept until it leaves the window. Repeated: refused.
--
-- The signature also covers the sender, checked against the one rednet reports: otherwise another
-- computer's message could be resent as if it were yours.
--
-- sha1 lives in lib/update because the installer runs BEFORE the system exists and cannot require
-- anything.
netx.WINDOW = 60          -- seconds of tolerance between the sender's clock and the reader's

local BLOCK = 64          -- SHA-1 block size, for the HMAC

local function bin(hex)
    return (hex:gsub("%x%x", function(b) return string.char(tonumber(b, 16)) end))
end

local function padding(key, value)
    local out = {}
    for i = 1, BLOCK do out[i] = string.char(bit32.bxor(key:byte(i) or 0, value)) end
    return table.concat(out)
end

function netx.hmac(secret, text)
    local sha1 = require("lib.update").sha1
    local k = secret
    if #k > BLOCK then k = bin(sha1(k)) end
    return sha1(padding(k, 0x5c) .. bin(sha1(padding(k, 0x36) .. text)))
end

-- Deterministic text of the message. `pairs` gives a different order on each call, so signing the
-- output of any serialiser would give different signatures for the SAME message. Keys are sorted,
-- and the type goes in with the value so the number 1 and the string "1" do not produce the same
-- text.
local function canon(v)
    if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
    local ks = {}
    for k in pairs(v) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(ks) do
        if k ~= "mac" then out[#out + 1] = tostring(k) .. "=" .. canon(v[k]) end
    end
    return "{" .. table.concat(out, ",") .. "}"
end

-- Requests already accepted, to refuse repeats. Entries go away when they leave the window.
local seen = {}
local function repeated(id, now)
    for k, t in pairs(seen) do
        if now - t > netx.WINDOW * 1000 then seen[k] = nil end
    end
    if seen[id] then return true end
    seen[id] = now
    return false
end

-- Signs the request. With no password it does not sign, and the other side's `verify` refuses it.
-- `secret` is optional: the remote terminal and the Network Center ask the user for the OTHER
-- computer's password, and that is the one that must sign the request.
function netx.sign(msg, secret)
    msg.password = nil        -- never again; if something still sets it, it goes away here
    msg.id = msg.id or netx.newId()
    secret = secret or netx.password()
    if not secret then return msg end
    -- `de` is the sender. Old nodes check this same key: renaming it would lock them out of updates.
    msg.de = os.getComputerID()
    msg.t = os.epoch("utc")
    msg.mac = netx.hmac(secret, canon(msg))
    return msg
end

-- Checks the signature. Returns false and the reason, so the message reaches whoever asked.
function netx.verify(msg, from)
    local secret = netx.password()
    if not secret then
        return false, "this computer does not accept remote commands (no password set)"
    end
    if type(msg) ~= "table" or type(msg.mac) ~= "string" then
        return false, "request without a signature (is the other computer on an old Mosaic?)"
    end
    if msg.de ~= from then return false, "sender does not match" end
    local t = tonumber(msg.t)
    local now = os.epoch("utc")
    if not t or math.abs(now - t) > netx.WINDOW * 1000 then
        return false, "request outside the time window"
    end
    -- Check the signature BEFORE noting the id: otherwise anyone could fill the repeat list with
    -- made-up requests and knock out the real ones.
    if netx.hmac(secret, canon(msg)) ~= msg.mac then return false, "invalid signature" end
    if repeated(msg.id, now) then return false, "repeated request" end
    return true
end

-- Asks ONE computer and waits for its answer.
--
-- Drops whatever is not the expected answer instead of giving up: on a busy network the first
-- message to arrive is almost never yours.
function netx.ask(id, msg, timeout)
    if not netx.open() then return nil, "no modem on this computer" end
    msg.id = msg.id or netx.newId()
    rednet.send(id, msg, netx.PROTOCOL)

    local finish = os.clock() + (timeout or netx.TIMEOUT)
    while true do
        local rest = finish - os.clock()
        if rest <= 0 then break end
        local from, reply = rednet.receive(netx.PROTOCOL, rest)
        if from == nil then break end
        -- Sender AND request number. The number alone is not enough: another computer could answer
        -- instead, on purpose or by mistake.
        if from == id and type(reply) == "table" and reply.id == msg.id then
            if reply.ok then return reply.result or true end
            return nil, reply.error or "error with no description"
        end
    end
    return nil, "no answer from computer #" .. tostring(id)
end

-- Asks the WHOLE NETWORK and gathers every answer within ONE timeout: a single broadcast that
-- everyone answers at once, instead of one question per neighbour in line.
--
-- Returns a list { { id, ok, result, error } } sorted by id, so the rows on screen do not move on
-- every scan.
function netx.askAll(msg, timeout)
    if not netx.open() then return {} end
    msg.id = netx.newId()
    rednet.broadcast(msg, netx.PROTOCOL)

    local finish = os.clock() + (timeout or netx.SCAN_TIMEOUT)
    local seen, output = {}, {}
    while true do
        local rest = finish - os.clock()
        if rest <= 0 then break end
        local from, reply = rednet.receive(netx.PROTOCOL, rest)
        if from == nil then break end
        if type(reply) == "table" and reply.id == msg.id and not seen[from] then
            seen[from] = true
            output[#output + 1] = { id = from, ok = reply.ok == true,
                                  result = reply.result, error = reply.error }
        end
    end
    table.sort(output, function(a, b) return a.id < b.id end)
    return output
end

-- Who is on the network, with what netd's `ping` returns. One broadcast, one timeout.
function netx.peers(timeout)
    local out = {}
    for _, r in ipairs(netx.askAll({ type = "ping" }, timeout)) do
        if r.ok and type(r.result) == "table" then
            local p = r.result
            out[#out + 1] = { id = r.id, name = p.name, label = p.label, os = p.os,
                              uptime = p.uptime }
        else
            -- It answered something that is not a valid ping: still alive, and it would vanish from
            -- the list if dropped here.
            out[#out + 1] = { id = r.id }
        end
    end
    return out
end

-- ---------------------------------------------------------------- self-check

function netx.demo()
    -- Request numbers do not repeat, not even in the same millisecond.
    local a, b = netx.newId(), netx.newId()
    assert(a ~= b, "two requests in a row got the same number: " .. a)

    -- The name falls back to the label or the id when nothing is set.
    assert(netx.name() ~= nil and netx.name() ~= "", "the name can never be empty")

    -- An empty password counts as none: settings keeps "" when the field is cleared.
    local before = settings.get("mosaic.net.password")
    settings.set("mosaic.net.password", "")
    assert(netx.password() == nil, "an empty password must count as no password")
    settings.set("mosaic.net.password", "abc")
    assert(netx.password() == "abc", "the password was not read on the spot")
    -- And it is read on the spot: a change here holds on the next call, without a restart.
    settings.set("mosaic.net.password", "xyz")
    assert(netx.password() == "xyz", "the password stayed stuck on the old value")
    -- KNOWN VALUES, not just internal consistency: a wrong sha1 signs and checks against itself
    -- without complaint. These numbers come from FIPS 180-1 and RFC 2202.
    local sha1 = require("lib.update").sha1
    assert(sha1("abc") == "a9993e364706816aba3e25717850c26c9cd0d89d", "wrong sha1('abc')")
    assert(sha1("") == "da39a3ee5e6b4b0d3255bfef95601890afd80709", "wrong sha1('')")
    assert(netx.hmac("Jefe", "what do ya want for nothing?")
        == "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79", "wrong HMAC for RFC 2202 case 2")
    assert(netx.hmac(string.rep(string.char(0x0b), 20), "Hi There")
        == "b617318655057264e28bc0b6fb378c8ef146be00", "wrong HMAC for RFC 2202 case 1")
    -- A key longer than the 64-byte block must go through sha1 first; a long password lands right
    -- there.
    assert(netx.hmac(string.rep("k", 80), "test")
        == "977fb92febe26ee9eb5fab1b64de0291e8b47b67", "wrong HMAC with a long key")

    -- THE PASSWORD MUST NOT LEAVE IN THE MESSAGE.
    local me0 = os.getComputerID()
    local signed = netx.sign({ type = "exec" })
    assert(signed.password == nil, "the password leaked inside the request")
    assert(type(signed.mac) == "string" and #signed.mac == 40, "the signature is missing")
    assert(netx.verify(signed, me0) == true, "its own signature was not accepted")

    -- Changed content breaks the signature.
    local touched = {}
    for k, v in pairs(signed) do touched[k] = v end
    touched.type = "shutdown"
    touched.id = netx.newId()
    assert(netx.verify(touched, me0) == false, "accepted a tampered request")

    -- The SAME request does not count twice: otherwise recording a message and resending it later
    -- would be enough to control someone else's computer.
    assert(netx.verify(signed, me0) == false, "accepted the same request twice")

    -- Pretending to be another sender does not work: the sender is part of the signature.
    local other = netx.sign({ type = "exec" })
    assert(netx.verify(other, me0 + 1) == false, "accepted a request with a swapped sender")

    -- An old request does not count: a signature captured today is no good tomorrow.
    local oldRequest = netx.sign({ type = "exec" })
    oldRequest.t = oldRequest.t - (netx.WINDOW + 5) * 1000
    assert(netx.verify(oldRequest, me0) == false, "accepted a request outside the time window")

    -- Another secret, another signature: the remote terminal case, which signs with the target
    -- computer's password.
    local withOtherSecret = netx.sign({ type = "exec" }, "someone-elses-password")
    assert(netx.verify(withOtherSecret, me0) == false, "a signature made with another password was accepted")
    assert(netx.hmac("key", "abc") ~= netx.hmac("key2", "abc"), "hmac ignored the key")
    assert(#netx.hmac("key", "abc") == 40, "hmac should come out as 40 hex digits")
    if before == nil then settings.unset("mosaic.net.password")
    else settings.set("mosaic.net.password", before) end

    -- A fake network: an in-memory bus in place of rednet, to exercise the correlation without a
    -- modem. Keeps the real one and restores it at the end.
    local real = rednet
    local queue = {}
    local me = os.getComputerID()
    local function deliver(from, msg) queue[#queue + 1] = { from, msg } end
    rednet = {
        isOpen = function() return true end,
        open = function() end,
        send = function(id, msg) deliver(id, msg) return true end,
        broadcast = function(msg) deliver(-1, msg) end,
        receive = function(_, _)
            local item = table.remove(queue, 1)
            if not item then return nil end
            return item[1], item[2]
        end,
    }
    -- `open` walks through `netx.modems`, so the modem is fake here too.
    local realModems, realSide = netx.modems, netx.side
    netx.modems = function() return { { side = "fake", wireless = true } } end
    netx.side = function() return "fake" end

    -- An answer from the right computer with the right number: accepted.
    local request = { type = "ping" }
    queue = {}
    rednet.send = function(_, msg) queue[#queue + 1] = { 7, { id = msg.id, ok = true, result = { name = "seven" } } } end
    local r1 = netx.ask(7, request, 1)
    assert(r1 and r1.name == "seven", "the good answer did not get through")

    -- An answer from the WRONG computer with the right number: ignored.
    queue = {}
    rednet.send = function(_, msg)
        queue[#queue + 1] = { 99, { id = msg.id, ok = true, result = { name = "impostor" } } }
    end
    local r2, e2 = netx.ask(7, { type = "ping" }, 0.2)
    assert(r2 == nil and e2, "an answer from another computer must not be accepted")

    -- Wrong request number, right sender: also ignored (a late answer to an earlier question).
    queue = {}
    rednet.send = function(_, _)
        queue[#queue + 1] = { 7, { id = "old", ok = true, result = { name = "late" } } }
    end
    local r3 = netx.ask(7, { type = "ping" }, 0.2)
    assert(r3 == nil, "a late answer to another request must not be accepted")

    -- An error on the other side becomes the second return, not an exception.
    queue = {}
    rednet.send = function(_, msg) queue[#queue + 1] = { 7, { id = msg.id, ok = false, error = "no password" } } end
    local r4, e4 = netx.ask(7, { type = "exec" }, 1)
    assert(r4 == nil and e4 == "no password", "the error from the other side did not arrive: " .. tostring(e4))

    -- askAll: gathers everyone, ignores repeats, and returns in id order.
    queue = {}
    rednet.broadcast = function(msg)
        queue[#queue + 1] = { 12, { id = msg.id, ok = true, result = { name = "twelve" } } }
        queue[#queue + 1] = { 3, { id = msg.id, ok = true, result = { name = "three" } } }
        queue[#queue + 1] = { 12, { id = msg.id, ok = true, result = { name = "twelve again" } } }
        queue[#queue + 1] = { 8, { id = "another request", ok = true, result = {} } }
    end
    local all = netx.askAll({ type = "ping" }, 1)
    assert(#all == 2, "there should be two distinct computers, got " .. #all)
    assert(all[1].id == 3 and all[2].id == 12, "the list must be sorted by id")
    assert(all[1].result.name == "three", "answers were swapped between computers")

    -- Nobody answers: an empty list, without hanging.
    queue = {}
    rednet.broadcast = function() end
    assert(#netx.askAll({ type = "ping" }, 0.2) == 0, "no answers must give an empty list")

    -- open() opens ALL modems, not just the first.
    local fakeOpened = {}
    rednet.isOpen = function(s) return fakeOpened[s] == true end
    rednet.open = function(s) fakeOpened[s] = true end
    netx.modems = function()
        return { { side = "bottom", wireless = true }, { side = "back", wireless = false } }
    end
    local first, allModems = netx.open()
    assert(#allModems == 2, "open() must open both modems, opened " .. #allModems)
    assert(first == "bottom", "the first one returned must be the first on the list")
    assert(fakeOpened["back"] and fakeOpened["bottom"], "one of the modems was not opened")

    rednet = real
    netx.modems, netx.side = realModems, realSide
    assert(me == os.getComputerID(), "the test must not change the computer's identity")
    return true
end

return netx
