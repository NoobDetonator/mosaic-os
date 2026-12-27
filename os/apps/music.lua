-- Music player. The queue and the sound live in the `musicd` service; this is only the face.
--
-- Closing this window does not stop the music, on purpose: the Stop button does.
local ui = mosaic.ui
local theme = mosaic.theme

local function cmd(c, a) os.queueEvent("mosaic:music_cmd", c, a) end

local function status()
    return (mosaic.musicStatus and mosaic.musicStatus()) or nil
end

local function time(seg)
    seg = math.max(0, math.floor(tonumber(seg) or 0))
    return string.format("%d:%02d", math.floor(seg / 60), seg % 60)
end

local f = ui.form()

local title = f:add(ui.label { x = 2, y = 1, w = -2, text = "" })
local author = f:add(ui.label { x = 2, y = 2, w = -2, text = "", fg = theme.mutedFg })
local timeBar = f:add(ui.progress { x = 2, y = 3, w = -14, value = 0, max = 1 })
-- `right = 0` and not `x = -11`: x is NOT an anchor key, and a negative x silently draws off
-- screen.
local clock = f:add(ui.label { right = 0, y = 3, w = 11, text = "", fg = theme.mutedFg })
local message = f:add(ui.label { x = 2, y = 4, w = -2, text = "", fg = theme.mutedFg })

local buttons = ui.row(f, { bottom = 0, items = {
    { text = "&Play", onClick = function() cmd("play") end },
    { text = "Pa&use", onClick = function() cmd("pause") end },
    { text = "&Next", alt = true, onClick = function() cmd("next") end },
    { text = "&Stop", alt = true, onClick = function() cmd("stop") end },
} })

local box, list

local function doAdd()
    local t = (box.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if t == "" then return end
    cmd("add", t)
    box.text = ""
    box.cursor = 1
    f.dirty = true
end

box = f:add(ui.textbox {
    x = 1, w = -13, above = buttons, placeholder = "song link or name",
    onEnter = doAdd,
})
f:add(ui.button { text = "&Add", right = 0, above = buttons, onClick = doAdd })

list = f:add(ui.list {
    x = 1, y = 5, w = "fill", fillTo = box, items = {},
    empty = "The queue is empty. Paste a link or type a song name below.",
    onActivate = function(_, _, idx) cmd("play_index", idx) end,
})

-- Del on the list removes from the queue.
--
-- The original onKey comes from the List CLASS (arrows, Enter, PageUp...). Replacing it on the
-- instance without calling the old one would silently kill all navigation.
local listOnKey = list.onKey
list.onKey = function(self, code)
    if code == keys.delete then
        if self.selected then cmd("remove", self.selected) end
        return
    end
    return listOnKey(self, code)
end

local function refresh()
    local s = status()
    if not s then
        title.text = "The music service is stopped"
        message.text = "Restart the computer."
        f.dirty = true
        return
    end

    local track = s.track
    title.text = track and track.title or (s.query and ("Preparing: " .. s.query) or "Nothing playing")
    author.text = track and track.author or ""

    local dur = (track and track.duration or 0)
    local elapsed = s.seconds or 0
    if dur > 0 then elapsed = math.min(elapsed, dur) end
    timeBar.max = dur > 0 and dur or 1
    timeBar.value = dur > 0 and elapsed or 0
    clock.text = track and (time(elapsed) .. "/" .. time(dur)) or ""

    -- One message only, most urgent first: otherwise people stare at a still screen without knowing
    -- whether the problem is the relay, the speaker or the song.
    if s.error then
        message.text = s.error
    elseif not s.relay then
        message.text = "The relay is not set in Settings."
    elseif not s.hasSound then
        -- Says what to do, not just what is missing: this is the message beginners see most.
        message.text = #(s.queue or {}) > 0
            and "No speaker. Attach one and it plays."
            or "Attach a speaker to the computer."
    elseif s.preparing then
        message.text = "Preparing on the relay: " .. tostring(s.preparing) .. "..."
    elseif s.playing then
        message.text = ""
    elseif #(s.queue or {}) > 0 then
        message.text = "Stopped. Play continues."
    else
        message.text = "Paste a link or name."
    end

    local items = {}
    for i, m in ipairs(s.queue or {}) do
        local mark = (i == s.current) and (s.playing and ">" or "=") or " "
        items[#items + 1] = { text = string.format("%s %d. %s", mark, i, m.title or "?") }
    end
    list.items = items
    if list.selected and list.selected > #items then list.selected = #items > 0 and #items or nil end
    f.dirty = true
end

local HEARTBEAT = 0.5
local t = os.startTimer(HEARTBEAT)

f.onEvent = function(_, ev, a)
    if ev == "mosaic:music_state" then
        refresh()
        return true
    elseif ev == "timer" and a == t then
        t = os.startTimer(HEARTBEAT)
        -- Redraws only while the window is in front: the service keeps playing behind it.
        if mosaic.focused() == mosaic.current() then refresh() end
        return true
    end
end

refresh()
f:run()
