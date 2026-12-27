-- Music service: holds the queue and plays. The `music` app is only its face, so the queue survives
-- the window.
--
-- Talks to the relay, which downloads and converts to DFPWM. The in-game computer asks for ready 16
-- KiB chunks and pushes them to the speaker.
--
-- Commands arrive as events:  os.queueEvent("mosaic:music_cmd", cmd, arg)
-- State comes out through:    mosaic.musicStatus()  and the event  mosaic:music_state
local audio = mosaic.lib("audio")
local httpx = mosaic.lib("httpx")
local log = mosaic.lib("log").open("music")

-- Two chunks ahead. Each is ~2.7 s of sound, so this gives ~5 s for the HTTP request to go and come
-- back, enough on a home network without wasting memory.
local PREFETCH = 2
local HEARTBEAT = 1
-- Lets a whole chunk play while the next one goes to the game client.
local BUFFER_SECONDS = audio.MAX_SAMPLES / audio.RATE + 0.1

local queue = {}                 -- { { id, title, author, duration, chunks } }
local current = 0                 -- queue index, 0 = nothing
local playing = false
local st                        -- audio.stream of the current track
local nextChunk = 1
local buffer = {}               -- raw chunks already downloaded, waiting for the speaker
local requestingAudio              -- url of the chunk in flight
local requestingMeta               -- url of the lookup in flight
local pendingQuery             -- what the user asked for and is still being prepared
local pendingTitle            -- title returned by the relay, only for display
local preparing                -- state text ("searching", "converting"...)
local attempts = 0
local lastError
local waitingSpeaker              -- queue ready, only missing the speaker

local state = {}
local function publish()
    state.playing = playing
    state.current = current
    state.track = queue[current]
    state.queue = queue
    state.preparing = preparing
    state.query = pendingTitle or pendingQuery
    state.error = lastError
    os.queueEvent("mosaic:music_state")
end

-- Speaker, relay and played time are questions about the WORLD, not about the service, so they are
-- answered on the spot instead of being stored by publish(). Stored, they went stale: at boot there
-- is no speaker yet, and in the game people attach peripherals with the computer on.
mosaic.musicStatus = function()
    state.hasSound = audio.has()
    state.relay = httpx.gateway() ~= nil
    state.seconds = st and st:seconds() or 0
    return state
end

-- ---------------------------------------------------------------- playback

local function stopStream(drained)
    -- At a natural end the Minecraft client may still have audio in its own buffer.
    if st and not drained then st:stop() end
    st = nil
    buffer = {}
    requestingAudio = nil
    nextChunk = 1
    attempts = 0
end

local function startTrack(i, drained)
    stopStream(drained)
    current = i or 0
    local f = queue[current]
    if not f then playing = false publish() return end
    -- A new stream per track: the decoder keeps stream state, and reusing it between songs sounds
    -- wrong.
    st = audio.stream()
    if not st:ok() then
        -- A missing speaker is NOT an error: it is hardware that is not there yet. It does not go
        -- to `lastError` because the app has a better line for it.
        --
        -- It stays marked so the heartbeat tries again: the song must start by itself when a
        -- speaker shows up.
        if not audio.has() then
            waitingSpeaker = true
            -- Clears the previous error: the situation changed, and an old error on screen is worse
            -- than none.
            lastError = nil
        else
            -- This is a real error: there is a speaker and it still failed. In practice only on
            -- servers with CC:T older than 1.100, which has no cc.audio.dfpwm.
            lastError = st.err
        end
        playing = false
        publish()
        return
    end
    waitingSpeaker = false
    playing = true
    lastError = nil
    publish()
end

local function requestChunk()
    if not playing or requestingAudio or not st then return end
    local f = queue[current]
    if not f then return end
    if #buffer >= PREFETCH then return end
    if nextChunk > (f.chunks or 0) then return end
    local url, headers = httpx.gatewayUrl("/api/audio/" .. f.id .. "/" .. nextChunk)
    if not url then lastError = "the relay is not set" playing = false publish() return end
    requestingAudio = url
    httpx.requestAsync(url, nil, headers, true)
end

local function feed()
    if not st or not playing then return end
    if st:bufferedSeconds() > BUFFER_SECONDS or (st:queueSize() or 0) >= 2 then return end
    if st.pending then st:retry() return end
    local piece = table.remove(buffer, 1)
    if piece then st:offer(piece) end
end

local function finished()
    local f = queue[current]
    return playing and f and nextChunk > f.chunks and #buffer == 0 and st and st:drained()
end

local function playNext(drained)
    if current < #queue then startTrack(current + 1, drained) else stopStream(drained) playing = false current = 0 publish() end
end

-- ---------------------------------------------------------------- queue

local function clearPreparing()
    pendingQuery, pendingTitle, preparing = nil, nil, nil
end

local function requestMeta(query)
    local url, headers = httpx.gatewayUrl("/api/music", { q = query })
    if not url then
        clearPreparing()
        lastError = "the relay is not set"
        publish()
        return
    end
    if not pendingQuery then lastError = nil end
    pendingQuery = query
    preparing = preparing or "requesting"
    requestingMeta = url
    httpx.requestAsync(url, nil, headers)
    publish()
end

local function handleMeta(body)
    local ok, doc = pcall(textutils.unserialiseJSON, body)
    if not ok or type(doc) ~= "table" then
        lastError = "the relay answer is not JSON"
        clearPreparing()
        publish()
        return
    end
    if doc.error then
        lastError = doc.error
        clearPreparing()
        publish()
        return
    end
    -- Still preparing: the relay says so and we ask again soon. Converting takes 20 to 60 s, and a
    -- CC request dies at 30, so the relay does not wait.
    if doc.wait then
        preparing = doc.state or "preparing"
        if doc.title and doc.title ~= "" then pendingTitle = doc.title end
        publish()
        return
    end
    local bytes = tonumber(doc.bytes) or 0
    queue[#queue + 1] = {
        id = doc.id, title = doc.title or "untitled", author = doc.author or "",
        duration = bytes > 0 and bytes * 8 / audio.RATE or (tonumber(doc.duration) or 0),
        chunks = tonumber(doc.chunks) or 0,
    }
    log:info("queued: " .. tostring(doc.title))
    clearPreparing()
    lastError = nil
    if not playing then startTrack(#queue) else publish() end
end

local function command(cmd, arg)
    if cmd == "add" and arg and arg ~= "" then
        if requestingMeta or pendingQuery then
            lastError = "wait for the previous song to be ready"
            publish()
        else
            requestMeta(arg)
        end
    elseif cmd == "play" then
        if #queue == 0 then return end
        if current == 0 then startTrack(1)
        elseif not playing and st and st:ok() and st:resume() then
            playing = true
            publish()
            feed()
            requestChunk()
        end
    elseif cmd == "pause" then
        if playing then
            playing = false
            if st then st:pause() end
            publish()
        end
    elseif cmd == "play_index" then
        local i = tonumber(arg)
        if i and queue[i] then startTrack(i) end
    elseif cmd == "next" then
        if current < #queue then startTrack(current + 1) end
    elseif cmd == "prev" then
        if current > 1 then startTrack(current - 1) elseif current == 1 then startTrack(1) end
    elseif cmd == "stop" then
        stopStream() playing = false current = 0 publish()
    elseif cmd == "remove" then
        local i = tonumber(arg)
        if i and queue[i] then
            table.remove(queue, i)
            if i == current then
                if queue[i] then startTrack(i) else stopStream() playing = false current = 0 publish() end
            elseif i < current then
                current = current - 1 publish()
            else
                publish()
            end
        end
    elseif cmd == "clear" then
        stopStream() queue = {} current = 0 playing = false publish()
    end
end

-- ---------------------------------------------------------------- loop

publish()
local heartbeat = os.startTimer(HEARTBEAT)

while true do
    local ev = { os.pullEvent() }
    local name = ev[1]

    if name == "mosaic:music_cmd" then
        command(ev[2], ev[3])

    elseif name == "speaker_audio_empty" then
        -- The event says WHICH speaker is free; ignoring it hangs with more than one.
        if st and st:owns(ev[2]) then
            feed()
            requestChunk()
            if finished() then playNext(true) end
        end

    elseif name == "http_success" and ev[2] == requestingAudio then
        requestingAudio = nil
        attempts = 0
        local h = ev[3]
        local data = h and h.readAll()
        if h then h.close() end
        if data and #data > 0 then
            buffer[#buffer + 1] = data
            nextChunk = nextChunk + 1
        else
            -- Empty body = end of the file on the relay's side.
            nextChunk = math.huge
        end
        feed()
        requestChunk()

    elseif name == "http_failure" and ev[2] == requestingAudio then
        requestingAudio = nil
        attempts = attempts + 1
        if attempts >= 3 then
            lastError = "could not download the audio: " .. tostring(ev[3])
            log:error(lastError)
            playNext()
        else
            requestChunk()
        end

    elseif name == "http_success" and ev[2] == requestingMeta then
        requestingMeta = nil
        local h = ev[3]
        local body = h and h.readAll()
        if h then h.close() end
        handleMeta(body or "")

    elseif name == "http_failure" and ev[2] == requestingMeta then
        requestingMeta = nil
        -- CC delivers the failed RESPONSE as the fourth argument, and the relay puts the real
        -- reason in the 502 body. Without reading it the screen only said "Bad Gateway".
        local h = ev[4]
        local body = h and h.readAll()
        if h then pcall(h.close) end
        local ok, doc = pcall(textutils.unserialiseJSON, body or "")
        lastError = (ok and type(doc) == "table" and doc.error)
            or ("the relay did not answer: " .. tostring(ev[3]))
        clearPreparing()
        publish()

    elseif name == "timer" and ev[2] == heartbeat then
        heartbeat = os.startTimer(HEARTBEAT)
        -- Someone attached the speaker later: start playing by itself.
        if waitingSpeaker and audio.has() and queue[current] then
            startTrack(current)
        end
        -- The heartbeat exists because `speaker_audio_empty` does not guarantee progress: if an
        -- event got lost in CC's 256-slot queue, the music would stop silently forever.
        if playing then
            feed()
            requestChunk()
            if finished() then playNext(true) end
        end
        -- Keep asking while the relay prepares.
        if pendingQuery and not requestingMeta then requestMeta(pendingQuery) end
        if playing or pendingQuery then publish() end
    end
end
