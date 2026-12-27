-- Clock: game time, real time, day and uptime. Also works as an alarm.
local ui = mosaic.ui
local theme = mosaic.theme
local strutil = mosaic.lib("strutil")

local w = term.getSize()
local f = ui.form()
local alarmAt, alarmId, bar

f.onDraw = function(_, t)
    local game = textutils.formatTime(os.time(), true)
    local real = os.date("%H:%M:%S")
    local day = os.day()
    t.setTextColor(theme.appFg)
    local function center(y, s, color)
        if y >= bar.y then return end      -- low window: the line would run behind the buttons
        t.setTextColor(color or theme.appFg)
        t.setCursorPos(math.max(1, math.floor((w - #s) / 2) + 1), y)
        t.write(s)
    end
    center(2, "Game time", theme.mutedFg)
    center(3, game, theme.accent)
    center(5, "Real time", theme.mutedFg)
    center(6, real)
    center(8, "Day " .. day .. "  |  on for " .. strutil.duration(os.clock()), theme.mutedFg)
    if alarmAt then
        center(9, "Alarm at " .. textutils.formatTime(alarmAt, true), theme.errorBg)
    end
end

local function tick()
    local s = ui.prompt("Game time (0-24, e.g. 6 = sunrise):", "6", "Alarm")
    local n = tonumber(s)
    if n and n >= 0 and n < 24 then
        if alarmId then os.cancelAlarm(alarmId) end
        alarmAt = n
        alarmId = os.setAlarm(n)
        mosaic.notify("Alarm set for " .. textutils.formatTime(n, true))
    elseif s then
        ui.msgbox("Type a number between 0 and 24.", "Oops")
    end
    f.dirty = true
end
bar = ui.row(f, { bottom = 0, items = {
    { text = "&Alarm", onClick = tick },
    { text = "&Clear", alt = true, onClick = function()
        if alarmId then os.cancelAlarm(alarmId) alarmId, alarmAt = nil, nil end
        f.dirty = true
    end },
} })

local timer = os.startTimer(1)
f.onEvent = function(_, ev, id)
    if ev == "timer" and id == timer then
        timer = os.startTimer(1)
        f.dirty = true
        return true
    elseif ev == "alarm" and id == alarmId then
        alarmId, alarmAt = nil, nil
        mosaic.notify("Alarm! " .. textutils.formatTime(os.time(), true), 10)
        local speaker = peripheral.find("speaker")
        if speaker then pcall(speaker.playNote, "bell", 3, 12) end
        f.dirty = true
        return true
    elseif ev == "term_resize" then
        w = term.getSize()
        f.dirty = true
        return true
    end
end

f:run()
