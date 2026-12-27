-- Practical HTTP. `local httpx = mosaic.lib("httpx")`. Everything here uses positional arguments:
-- the `timeout` field and the table form of websocket are from 1.105, too new for our target.
local httpx = {}

local function readBody(res)
    local body = res.readAll()
    local code = res.getResponseCode()
    local headers = res.getResponseHeaders()
    res.close()
    return body, code, headers
end

function httpx.get(url, headers, binary)
    if not http then return nil, "the http API is disabled on this server" end
    local res, err = http.get(url, headers, binary)
    if not res then return nil, err or "request failed" end
    return readBody(res)
end

function httpx.post(url, body, headers)
    if not http then return nil, "the http API is disabled on this server" end
    local res, err = http.post(url, body, headers)
    if not res then return nil, err or "request failed" end
    return readBody(res)
end

function httpx.getJSON(url, headers)
    local body, code = httpx.get(url, headers)
    if not body then return nil, code end
    local ok, value = pcall(textutils.unserialiseJSON, body)
    if not ok or value == nil then return nil, "the answer is not valid JSON" end
    return value, code
end

function httpx.postJSON(url, tbl, headers)
    headers = headers or {}
    headers["Content-Type"] = headers["Content-Type"] or "application/json"
    local ok, body = pcall(textutils.serialiseJSON, tbl)
    if not ok then return nil, "could not convert to JSON: " .. tostring(body) end
    local res, code = httpx.post(url, body, headers)
    if not res then return nil, code end
    local ok2, value = pcall(textutils.unserialiseJSON, res)
    if not ok2 or value == nil then return res, code end
    return value, code
end

-- Downloads to a file. onProgress(bytes) is optional.
function httpx.download(url, path, headers)
    if not http then return false, "the http API is disabled on this server" end
    local res, err = http.get(url, headers, true)
    if not res then return false, err or "request failed" end
    local data = res.readAll()
    res.close()
    local dir = fs.getDir(path)
    if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
    local h = fs.open(path, "wb")
    if not h then return false, "could not write " .. path end
    h.write(data)
    h.close()
    return true, #data
end

-- Asynchronous version: fires and returns a "handle" to check on the http_success / http_failure
-- events. For apps that must not block. `binary` matters: on our target CC:T text mode passes the
-- body through UTF-8, and audio bytes do not survive that.
function httpx.requestAsync(url, body, headers, binary)
    if not http then return nil, "the http API is disabled on this server" end
    http.request(url, body, headers, binary and true or false)
    return url
end

-- Waits for an answer from `url` fired by requestAsync, with a timeout.
function httpx.await(url, timeout)
    local timer = os.startTimer(timeout or 15)
    while true do
        local ev, a, b = os.pullEvent()
        if ev == "http_success" and a == url then
            os.cancelTimer(timer)
            return readBody(b)
        elseif ev == "http_failure" and a == url then
            os.cancelTimer(timer)
            return nil, b or "failure"
        elseif ev == "timer" and a == timer then
            return nil, "timed out"
        end
    end
end

-- Downloads in binary mode and returns the string, without a file.
--
-- Separate from `get` because text mode passes the body through UTF-8, and from `download` because
-- an in-game computer has 1 MB of disk: music does not fit, it must be played as it passes.
function httpx.getBinary(url, headers)
    if not http then return nil, "the http API is disabled on this server" end
    local res, err = http.get(url, headers, true)
    if not res then return nil, err or "request failed" end
    local data = res.readAll()
    local code = res.getResponseCode()
    res.close()
    return data, code
end

-- ---------------------------------------------------------------- relay

-- The relay's HTTP address, derived from the websocket already configured. Two settings (one ws,
-- one http) would be two chances to disagree.
--
-- Returns nil when the relay is not set; the caller decides whether to degrade or warn.
function httpx.gateway()
    if not settings then return nil end
    local ws = settings.get("mosaic.relay.url")
    if not ws or ws == "" then return nil end
    local base = ws:gsub("^ws", "http"):gsub("/ws/computer$", "")
    return {
        url = base,
        token = settings.get("mosaic.relay.token"),
        headers = { ["Authorization"] = "Bearer " .. tostring(settings.get("mosaic.relay.token") or "") },
    }
end

-- Builds the URL of a relay route with its parameters already escaped.
function httpx.gatewayUrl(route, params)
    local g = httpx.gateway()
    if not g then return nil, "the relay is not set" end
    local parts = {}
    for k, v in pairs(params or {}) do
        parts[#parts + 1] = k .. "=" .. textutils.urlEncode(tostring(v))
    end
    local q = #parts > 0 and ("?" .. table.concat(parts, "&")) or ""
    return g.url .. route .. q, g.headers
end

-- Requests a relay route and returns the decoded table.
function httpx.gatewayJSON(route, params)
    local url, headers = httpx.gatewayUrl(route, params)
    if not url then return nil, headers end
    local doc, code = httpx.getJSON(url, headers)
    if not doc then return nil, code end
    -- The relay answers 502 with { error = "..." } when the site on the other side failed: that is
    -- a valid answer, not a network error, and the message is for the person to read.
    if type(doc) == "table" and doc.error then return nil, doc.error end
    return doc
end

function httpx.allowed(url)
    if not http then return false, "the http API is disabled on this server" end
    return http.checkURL(url)
end

function httpx.demo()
    -- With no network everything must return an error instead of crashing.
    if not http then
        assert(httpx.get("http://x") == nil, "get without http should return nil")
        assert(httpx.getBinary("http://x") == nil, "getBinary without http should return nil")
    end

    -- Turning ws:// into http:// is why gateway() exists.
    local before = settings and settings.get("mosaic.relay.url")
    if settings then
        settings.set("mosaic.relay.url", "ws://1.2.3.4:8765/ws/computer")
        settings.set("mosaic.relay.token", "abc")
        local g = httpx.gateway()
        assert(g and g.url == "http://1.2.3.4:8765", "gateway built the wrong URL: " .. tostring(g and g.url))
        assert(g.headers["Authorization"] == "Bearer abc", "gateway did not carry the token")

        local url = httpx.gatewayUrl("/api/music", { q = "a b" })
        assert(url == "http://1.2.3.4:8765/api/music?q=a+b" or url == "http://1.2.3.4:8765/api/music?q=a%20b",
            "the parameter was not escaped: " .. tostring(url))

        settings.set("mosaic.relay.url", "")
        assert(httpx.gateway() == nil, "with no relay set, gateway must return nil")
        if before then settings.set("mosaic.relay.url", before) end
    end
    return true
end

return httpx
