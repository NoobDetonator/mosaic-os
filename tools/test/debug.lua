-- Test bench: opens an app in the emulator and dumps the screen to /dbg.txt. Run it through `node
-- tools/debug.js <app> [x,y ...]` (never straight from emu.js: output is lost when the process
-- calls process.exit on a pipe).
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path
local args = { ... }
local target = (args[1] and #args[1] > 0) and args[1] or "/os/apps/settings.lua"

local out = fs.open("/dbg.txt", "w")
local function say(s) out.write(tostring(s) .. "\n") end

-- "fleet" argument: installs a fake cluster, to check the panel without the game.
local fleet = false
for i = 2, #args do if args[i] == "fleet" then fleet = true end end

local ok, err = pcall(function()
    settings.define("mosaic.clock", { type = "string", default = "real" })
    local theme = require("kernel.theme")
    local wm = require("kernel.wm")
    local proc = require("kernel.proc")
    proc.api.ui = require("kernel.ui")
    proc.parentShell = shell
    wm.init(term.current())
    proc.init()
    -- After proc.init(): the fake fleet lives in `proc.api`, the `mosaic` the app sees, and init()
    -- builds that table.
    if fleet then dofile("/test/fake-cluster.lua").install(proc.api) end
    local p = proc.launch(target, {}, {
        title = "DBG", x = 1, y = 1, w = wm.W, h = wm.H - 2, holdOnError = true })
    os.queueEvent("timer", -1)
    for _ = 1, 3 do proc.step() end
    say("=== " .. target .. " (dead=" .. tostring(p.dead) .. ") ===")
    say(wm.screenshotText())

    -- Screen clicks: "12,18" is one click, "12,18d" is a DOUBLE click.
    --
    -- The double one queues its four events before running the kernel on purpose. The emulator
    -- clock only moves when a timer fires, so two clicks split by proc.step() end up a second apart
    -- and would never fit iconview's 0.5 s window. Queued together, the clock stands still, like a
    -- fast click in real life.
    for i = 2, #args do
        local x, y, suf = args[i]:match("^(%d+),(%d+)([dr]?)$")
        if x then
            local btn = suf == "r" and 2 or 1     -- "r" = right click (context menu)
            for _ = 1, (suf == "d" and 2 or 1) do
                os.queueEvent("mouse_click", btn, tonumber(x), tonumber(y))
                os.queueEvent("mouse_up", btn, tonumber(x), tonumber(y))
            end
            for _ = 1, 6 do proc.step() end
            say("=== after clicking " .. args[i] .. " ===")
            say(wm.screenshotText())
        end
    end

    for _ = 1, 20 do os.queueEvent("mouse_scroll", 1, 10, 10) proc.step() end
    say("=== after scrolling to the end ===")
    say(wm.screenshotText())

    -- What is running at the end: reveals a window that opened (or died) without showing in the
    -- shot.
    local alive = {}
    for _, q in ipairs(proc.list()) do
        alive[#alive + 1] = string.format("#%d %s%s%s", q.id, tostring(q.title),
            q.dead and " DEAD" or "", q.hidden and " (hidden)" or "")
    end
    say("=== processes: " .. table.concat(alive, " | ") .. " ===")
end)
if not ok then say("PCALL ERROR: " .. tostring(err)) end
out.close()
os.shutdown(0)
