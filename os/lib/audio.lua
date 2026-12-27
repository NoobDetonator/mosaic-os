-- Mosaic sound: speakers, system notes and DFPWM audio streams. `local audio = mosaic.lib("audio")`
--
-- Three layers, cheapest first:
--
--   audio.sfx("open")          a system sound. One note, no cost.
--   audio.note("bell", 3, 12)  a raw note.
--   audio.stream(name)         the PCM queue, for music.
--
-- Nothing here raises an error for missing hardware: without a speaker everything becomes silence.
-- The OS plays sounds on window events, and an `error` there would bring the compositor down.
local audio = {}

-- CC:T numbers, not our choices:
--   the speaker plays at 48 kHz, signed 8-bit samples (-128 to 127);
--   one playAudio call takes at most 128*1024 samples (~2.7 s);
--   DFPWM uses 1 bit per sample, so 16*1024 bytes give exactly that maximum.
audio.RATE = 48000
audio.MAX_SAMPLES = 128 * 1024
audio.CHUNK = 16 * 1024

-- The 16 note block instruments. playNote raises an error on an unknown name, which would look like
-- an app crash: better to check here.
audio.instruments = {
    harp = true, basedrum = true, snare = true, hat = true, bass = true, flute = true,
    bell = true, guitar = true, chime = true, xylophone = true, iron_xylophone = true,
    cow_bell = true, didgeridoo = true, bit = true, banjo = true, pling = true,
}

-- System sounds: { instrument, volume, pitch }. Pitch in semitones, 0 to 24 (12 = F#). Short on
-- purpose: a system sound that lasts is one that annoys.
audio.sounds = {
    click   = { "hat", 0.4, 18 },
    open    = { "bell", 0.6, 16 },
    close   = { "bell", 0.6, 10 },
    error     = { "bass", 1.0, 2 },
    notice    = { "pling", 0.8, 14 },
    boot     = { "chime", 1.0, 12 },
}

-- ---------------------------------------------------------------- hardware

-- Every speaker, WITH its name. The `speaker_audio_empty` event says which speaker is free, and the
-- loop from the documentation ("while not playAudio do pullEvent end") ignores that and hangs with
-- more than one.
--
-- That is why hal.findAll is not used: it returns the objects and loses the name.
function audio.speakers()
    local out = {}
    if not peripheral then return out end
    local ok, names = pcall(peripheral.getNames)
    if not ok or not names then return out end
    for _, name in ipairs(names) do
        if peripheral.getType(name) == "speaker" then
            local p = peripheral.wrap(name)
            if p then out[#out + 1] = { name = name, p = p } end
        end
    end
    return out
end

function audio.first()
    local list = audio.speakers()
    return list[1]
end

function audio.has() return audio.first() ~= nil end

-- On or off. The key does not exist in the emulator (boot defines it), so a missing key counts as
-- on.
function audio.enabled()
    if not settings then return true end
    local v = settings.get("mosaic.sound.enabled")
    if v == nil then return true end
    return v and true or false
end

function audio.volume()
    local v = settings and tonumber(settings.get("mosaic.sound.volume"))
    if not v then return 1.0 end
    if v < 0 then return 0 end
    if v > 3 then return 3 end
    return v
end

-- ---------------------------------------------------------------- notes

-- One note. Returns true if it played.
--
-- Game limit: 8 notes per tick per speaker. Past that, playNote returns false instead of playing:
-- not an error, just a full queue.
function audio.note(instrument, volume, pitch, spk)
    if not audio.enabled() then return false end
    if not audio.instruments[instrument] then return false end
    spk = spk or audio.first()
    if not spk then return false end
    local vol = (volume or 1) * audio.volume()
    if vol <= 0 then return false end
    if vol > 3 then vol = 3 end
    local ok, played = pcall(spk.p.playNote, instrument, vol, pitch or 12)
    return ok and played == true
end

-- A game sound, by event name ("minecraft:entity.player.levelup"). One at a time: returns false if
-- a sound is already playing.
function audio.sound(name, volume, pitch, spk)
    if not audio.enabled() then return false end
    spk = spk or audio.first()
    if not spk then return false end
    local vol = (volume or 1) * audio.volume()
    if vol <= 0 then return false end
    if vol > 3 then vol = 3 end
    local p = pitch or 1
    if p < 0.5 then p = 0.5 elseif p > 2 then p = 2 end
    local ok, played = pcall(spk.p.playSound, name, vol, p)
    return ok and played == true
end

-- System sound by short name. This is the one the kernel calls.
function audio.sfx(name, spk)
    local s = audio.sounds[name]
    if not s then return false end
    return audio.note(s[1], s[2], s[3], spk)
end

-- ---------------------------------------------------------------- codec

-- The DFPWM decoder comes from the ROM (cc.audio.dfpwm, CC:T 1.100+). Our emulator lacks it, so its
-- absence cannot be an error: returns nil and the caller decides.
function audio.decoder()
    if not require then return nil, "no require" end
    local ok, dfpwm = pcall(require, "cc.audio.dfpwm")
    if not ok or type(dfpwm) ~= "table" or not dfpwm.make_decoder then
        return nil, "cc.audio.dfpwm is not available"
    end
    return dfpwm.make_decoder()
end

-- ---------------------------------------------------------------- stream

local Stream = {}
Stream.__index = Stream

local function playbackTime()
    return os.epoch("utc") / 1000
end

-- An audio stream for ONE speaker.
--
-- There is no loop inside, on purpose. A Mosaic process is a cooperative coroutine: a "while not
-- playAudio do pullEvent end" in here would eat the app's events. The caller owns the loop:
--
--   local st = audio.stream()
--   st:offer(chunk)                       -- returns false if the speaker is full
--   ...on the speaker_audio_empty event:
--   if st:owns(eventName) then st:retry() end
--
-- opts.decoder exists for the test: with a fake decoder the whole queue logic runs in the emulator,
-- which has no real codec.
function audio.stream(spk, opts)
    opts = opts or {}
    spk = spk or audio.first()
    local dec = opts.decoder
    local err
    if not dec then dec, err = audio.decoder() end
    return setmetatable({
        spk = spk,
        name = spk and spk.name or nil,
        decode = dec,
        injected = opts.decoder ~= nil,
        err = (not dec) and (err or "no decoder") or nil,
        pending = nil,      -- decoded buffer the speaker refused
        samples = 0,        -- total accepted by the speaker
        playUntil = nil,    -- when the last accepted part should finish playing
        volume = opts.volume,
    }, Stream)
end

function Stream:ok() return self.spk ~= nil and self.decode ~= nil end

-- The speaker_audio_empty event carries the name of the speaker that is free.
function Stream:owns(name) return name == nil or name == self.name end

-- Pushes whatever is stuck. true = empty, the next chunk can go.
function Stream:retry()
    if not self.pending then return true end
    if not self:ok() then return false end
    -- `or 1` and not `and ... or nil`: a stream created without its own volume, which is how musicd
    -- creates the music one, sent nil to playAudio, the game assumed 1.0, and the volume in
    -- Settings did NOTHING for music.
    local vol = (self.volume or 1) * audio.volume()
    if vol > 3 then vol = 3 end
    local ok, accepted = pcall(self.spk.p.playAudio, self.pending, vol)
    if not ok then self.err = tostring(accepted) return false end
    if not accepted then return false end
    local now = playbackTime()
    self.playUntil = math.max(self.playUntil or now, now) + #self.pending / audio.RATE
    self.samples = self.samples + #self.pending
    self.pending = nil
    return true
end

-- Offers a raw DFPWM chunk. Returns true if the speaker accepted it. False is NOT an error: the
-- queue is full. Keep it and call retry() on the next speaker_audio_empty. Calling offer with
-- something stuck raises an error, because audio lost in silence becomes a crackle nobody can
-- trace.
function Stream:offer(chunk)
    if not self:ok() then return false end
    if self.pending then error("offer with a pending chunk: call retry first", 2) end
    if type(chunk) ~= "string" or #chunk == 0 then return false end
    local ok, buf = pcall(self.decode, chunk)
    if not ok or type(buf) ~= "table" then
        self.err = "decoding failed"
        return false
    end
    self.pending = buf
    return self:retry()
end

-- Cuts the sound and clears the queue. The decoder is NOT reused: it keeps stream state, and going
-- on with it in the next song sounds wrong (the cc.audio.dfpwm documentation warns about it).
function Stream:stop()
    self.pending = nil
    self.samples = 0
    self.playUntil = nil
    self.pausedAt = nil
    if self.spk then pcall(self.spk.p.stop) end
    -- An injected decoder (test) stays: swapping it for a ROM one would kill the fake stream.
    if not self.injected then self.decode = audio.decoder() end
end

function Stream:pause()
    if self.pausedAt then return end
    local p = self.spk and self.spk.p
    if p and p.speakerResume and pcall(p.speakerPause) then
        self.pausedAt = playbackTime()
    else
        self:stop()
    end
end

function Stream:resume()
    if not self.pausedAt then return true end
    if not pcall(self.spk.p.speakerResume) then return false end
    if self.playUntil then
        self.playUntil = self.playUntil + (playbackTime() - self.pausedAt)
    end
    self.pausedAt = nil
    return true
end

-- Both playAudio and the HQ Speakers counter may include sound still in a buffer. Estimates the
-- time heard at 48 kHz and freezes when there is no audio left to play.
function Stream:bufferedSeconds()
    if not self.playUntil then return 0 end
    return math.max(0, self.playUntil - (self.pausedAt or playbackTime()))
end

function Stream:seconds()
    return math.max(0, self.samples / audio.RATE - self:bufferedSeconds())
end

-- Size of the internal queue of mod speakers (nil on the vanilla CC:T speaker).
function Stream:queueSize()
    local p = self.spk and self.spk.p
    if p and type(p.speakerQueueSize) == "function" then
        local ok, q = pcall(p.speakerQueueSize)
        if ok and type(q) == "number" then return q end
    end
    return nil
end

-- The server queue may drain while the Minecraft client still has sound.
function Stream:drained()
    if self.pending or self:bufferedSeconds() > 0 or (self:queueSize() or 0) > 0 then
        return false
    end
    local p = self.spk and self.spk.p
    if p and type(p.speakerIsPlaying) == "function" then
        local ok, pl = pcall(p.speakerIsPlaying)
        if ok and pl == true then return false end
    end
    return true
end

-- ---------------------------------------------------------------- self-check

function audio.demo()
    assert(audio.CHUNK * 8 == audio.MAX_SAMPLES,
        "the DFPWM math broke: 1 bit per sample")
    assert(audio.instruments.harp and not audio.instruments.violin,
        "wrong instrument table")
    for name, s in pairs(audio.sounds) do
        assert(audio.instruments[s[1]], "system sound with an invalid instrument: " .. name)
        assert(s[2] >= 0 and s[2] <= 3, "volume outside 0..3 in " .. name)
        assert(s[3] >= 0 and s[3] <= 24, "pitch outside 0..24 in " .. name)
    end

    -- With no hardware none of this may raise an error, only return false.
    assert(audio.note("harp") == false or audio.has(), "note without a speaker should return false")
    assert(audio.sfx("missing") == false, "sfx accepted a name that does not exist")

    -- The queue, with a fake speaker and decoder: the logic the emulator can cover. The real
    -- decoder only exists in the ROM, and CraftOS exercises it.
    local accepted, volumes, full = {}, {}, true
    local fake = { name = "speaker_7", p = {
        playAudio = function(buf, vol)
            if full then return false end
            accepted[#accepted + 1] = #buf
            volumes[#volumes + 1] = vol
            return true
        end,
        stop = function() end,
    } }
    local st = audio.stream(fake, { decoder = function(s) return { #s } end })
    assert(st:ok(), "a stream with fake parts should be ready")
    assert(st:owns("speaker_7"), "the stream did not recognise its own speaker")
    assert(not st:owns("speaker_1"), "the stream accepted an event from another speaker")

    -- Full speaker: offer returns false and the chunk stays pending, it does not vanish.
    assert(st:offer("abc") == false, "offer should fail when the speaker is full")
    assert(st.pending ~= nil, "the refused chunk vanished instead of staying pending")
    assert(st.samples == 0, "it counted a sample that was not played")

    -- Free: the pending one goes in, and nothing was lost on the way.
    full = false
    assert(st:retry() == true, "retry failed with a free speaker")
    assert(#accepted == 1 and accepted[1] == 1, "the buffer that went in is not the one that was stuck")
    assert(st.pending == nil, "pending was not cleared after playing")
    assert(st.samples == 1, "wrong sample count: " .. st.samples)

    -- THE SETTINGS VOLUME MUST REACH THE SPEAKER. A stream with no volume of its own is the music
    -- case, the one that used to send nil.
    assert(volumes[1] ~= nil, "the stream sent nil as volume; the Settings control has no effect")
    local volumeBefore = settings and settings.get("mosaic.sound.volume")
    if settings then
        settings.set("mosaic.sound.volume", 2)
        full = false
        st:offer("q")
        assert(volumes[#volumes] == 2, "volume 2 did not reach playAudio: " .. tostring(volumes[#volumes]))
        settings.set("mosaic.sound.volume", 0)
        st:offer("w")
        assert(volumes[#volumes] == 0, "volume 0 did not reach playAudio: " .. tostring(volumes[#volumes]))
        if volumeBefore then settings.set("mosaic.sound.volume", volumeBefore)
        else settings.unset("mosaic.sound.volume") end
    end

    -- Offering with something stuck is a programming error, not silence.
    full = true
    st:offer("xy")
    local okErr = pcall(st.offer, st, "zz")
    assert(not okErr, "offer with a pending chunk should raise an error")

    return true
end

return audio
