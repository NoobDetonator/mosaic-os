-- Mosaic OS boot. Runs inside the ROM shell (through /startup.lua).
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path

local version = require("version")

-- Persistent settings (the ROM settings API, saved in /.settings)
settings.define("mosaic.clock", { description = "Taskbar clock: real or game", type = "string", default = "real" })
settings.define("mosaic.relay.url", { description = "Relay websocket URL (ws://host:port/ws/computer)", type = "string" })
settings.define("mosaic.relay.token", { description = "Relay access token", type = "string" })
settings.define("mosaic.relay.events", { description = "Game events forwarded to the relay", type = "table",
    default = { "redstone", "peripheral", "peripheral_detach", "chat", "playerJoin", "playerLeave", "playerClick", "disk", "disk_eject" } })
settings.define("mosaic.net.enabled", { description = "Enable the rednet network between Mosaic computers", type = "boolean", default = true })
settings.define("mosaic.net.password", { description = "Password for remote commands over rednet", type = "string" })
settings.define("mosaic.net.name", { description = "Name of this computer on the network", type = "string" })
settings.define("mosaic.cluster.role", { description = "Cluster role: master or node", type = "string" })
settings.define("mosaic.cluster.group", { description = "Cluster group of this computer", type = "string" })
settings.define("mosaic.cluster.master", { description = "Master id; empty sends by broadcast", type = "number" })
settings.define("mosaic.sound.enabled", { description = "System sounds (needs a speaker attached)", type = "boolean", default = true })
settings.define("mosaic.sound.volume", { description = "Overall volume, 0 to 3", type = "number", default = 1 })
settings.define("mosaic.autostart", { description = "Programs opened at startup", type = "table", default = {} })
settings.define("mosaic.wallpaper", { description = "Background .nfp image", type = "string" })
settings.load()
-- The system has a single theme. An option saved by an old version would show up in Settings.
settings.unset("mosaic.theme")
settings.unset("mosaic.palette")
local migrate = require("lib.migrate")
migrate.settings()

local theme = require("kernel.theme")

local root = term.current()
-- The palette must come BEFORE wm.init: the canvas photographs its parent's palette when it is
-- created and pushes it back on every frame, undoing any later change.
local palette = require("kernel.palette")
palette.apply(root)

local wm = require("kernel.wm")
wm.init(root)

-- Quick splash
root.setBackgroundColor(theme.desktopBg)
root.setTextColor(theme.desktopFg)
root.clear()
local W, H = root.getSize()
local banner = version.name .. " " .. version.version
root.setCursorPos(math.floor((W - #banner) / 2) + 1, math.floor(H / 2))
root.write(banner)
root.setCursorBlink(false)

local proc = require("kernel.proc")
proc.api.ui = require("kernel.ui")
proc.parentShell = shell
-- In the Mosaic Terminal, wget and pastebin offer to put what they downloaded in the Programs menu.
for _, cmd in ipairs({ "wget", "pastebin", "install" }) do shell.setAlias(cmd, "/os/kernel/get.lua") end
proc.init()

migrate.files()   -- before the folders below are created
for _, d in ipairs({ "/os/var", "/os/var/log", "/apps", "/home",
                     "/home/desktop", "/home/programs", "/home/downloads",
                     "/home/images", "/home/documents" }) do
    if not fs.exists(d) then fs.makeDir(d) end
end

-- Seeds the shortcuts of freshly created folders. Idempotent and with a memory: a shortcut you
-- deleted does not come back on the next update (registry.SEED_FILE keeps what was seeded).
require("apps.registry").seed()

-- Desktop: a window with no title, always at the back, that does not close.
proc.launch("/os/apps/desktop.lua", {}, {
    title = "Desktop", chrome = false, bottom = true, noclose = true,
    x = 1, y = 1, w = wm.W, h = wm.H - 1, keep = true, bg = theme.desktopBg, fg = theme.desktopFg,
})

-- Services
if settings.get("mosaic.relay.url") then
    proc.daemon("relay", "/os/net/relay.lua")
end
if settings.get("mosaic.net.enabled") then
    proc.daemon("netd", "/os/net/netd.lua")
end
-- Music always runs: it holds the queue, and without it the song would stop when the window closes.
-- With no relay and no speaker it just waits for events, and the app says what is missing.
proc.daemon("musicd", "/os/net/musicd.lua")

require("apps.registry").startAll()

-- It is on. With no speaker attached this is silence, not an error.
pcall(function() require("lib.audio").sfx("boot") end)

local ok, err = pcall(proc.run)

-- Left the kernel (mosaic.exitToShell, or a kernel error): gives back the stock colours and returns
-- to the ROM shell.
term.redirect(root)
palette.restore(root)
root.setBackgroundColor(colors.black)
root.setTextColor(colors.white)
root.clear()
root.setCursorPos(1, 1)
if not ok then
    proc.log("KERNEL " .. tostring(err))
    error(err, 0)      -- startup.lua restarts the computer
end
print(version.name .. ": back to the ROM shell. Type 'reboot' to restart the OS.")
