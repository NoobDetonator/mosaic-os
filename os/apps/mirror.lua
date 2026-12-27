-- Mirrors the screen on a connected monitor. Usage: mirror <monitor name>
local args = { ... }
local name = args[1] or "monitor"
local mon = peripheral.wrap(name)
if not mon or peripheral.getType(name) ~= "monitor" then
    print("Monitor '" .. tostring(name) .. "' not found.")
    print("Press any key.")
    os.pullEvent("key")
    return
end

mosaic.setTitle(nil, "Monitor " .. name)
mon.setTextScale(0.5)
-- A monitor has its own palette: without this the mirror comes out in the wrong colours.
local palette = mosaic.require("kernel.palette")
palette.apply(mon)
mon.setBackgroundColor(colors.black)
mon.clear()

print("Mirroring the system screen on " .. name .. ".")
print("Close this window to stop.")
print("")
print("Tip: use 'monitor " .. name .. " <program>' in the terminal")
print("to run a program straight on the monitor.")

-- ponytail: copies the composed WM screen every second. Enough for panels; for games on the monitor
-- use CC's own `monitor <name> <program>`.
local mw, mh = mon.getSize()
while true do
    local shot = mosaic.screenshot()
    for y = 1, math.min(mh, shot.h) do
        local l = shot.lines[y]
        mon.setCursorPos(1, y)
        mon.blit(l[1]:sub(1, mw), l[2]:sub(1, mw), l[3]:sub(1, mw))
    end
    sleep(1)
end
