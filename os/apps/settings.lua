-- System settings.
--
-- Topics on the left, the fields of the chosen topic on the right. Each field has its name on the
-- line above it, so two fields never touch and everything fits even in a 26-column window.
local ui = mosaic.ui
local theme = mosaic.theme

local f = ui.form()
local X = 12                    -- first column of the fields
local REST = -X                -- width up to the edge, leaving the scroll bar column

local function save()
    settings.save()
    mosaic.notify("Settings saved")
end

-- A text field saves on every letter, so it saves quietly.
local function keep(key, v)
    settings.set(key, v)
    settings.save()
end

local list = f:add(ui.list { x = 1, y = 1, w = X - 2, h = "fill", pinned = true })
local tabName, y

local function topic(id, name)
    tabName, y = id, 2
    list.items[#list.items + 1] = { text = " " .. name, id = id }
end

local function put(w, lines)
    w.x, w.y, w.tab = X, y, tabName
    y = y + (lines or 1)
    return f:add(w)
end

local function label(text) put(ui.label { text = text }) end

local function hint(text)
    y = y + 1
    return put(ui.text { w = REST, h = 3, text = text, fg = theme.mutedFg,
        focusable = false, scrollable = false }, 3)
end

-- ---------------------------------------------------------------- general
topic("general", "General")
label("PC name:")
put(ui.textbox {
    w = REST, text = os.getComputerLabel() or "", placeholder = "no name",
    onEnter = function(self)
        os.setComputerLabel(self.text ~= "" and self.text or nil)
        mosaic.notify("Name changed")
    end,
}, 2)
label("Clock:")
put(ui.dropdown {
    w = 12, items = { "real", "game" },
    selected = settings.get("mosaic.clock") == "game" and 2 or 1,
    onChange = function(_, item) settings.set("mosaic.clock", item) save() mosaic.redraw() end,
}, 2)
put(ui.checkbox {
    text = "&Wallpaper", checked = settings.get("mosaic.wallpaper") ~= nil,
    onChange = function(_, v)
        settings.set("mosaic.wallpaper", v and "/home/wallpaper.nfp" or nil)
        save()
        mosaic.emit("apps_changed")
    end,
})
hint("Enter saves the name. The wallpaper is the file /home/wallpaper.nfp.")

-- ---------------------------------------------------------------- startup
topic("startup", "Startup")
put(ui.text { w = REST, h = 3, text = "Opens with the PC, and again if it crashes.", fg = theme.mutedFg,
    focusable = false, scrollable = false }, 3)
local registry = mosaic.require("apps.registry")
local mine, system = {}, {}
for _, app in ipairs(registry.all()) do
    local group = app.id:match("^user:") and mine or system
    if app.path then group[#group + 1] = { app = app } end
end
for _, it in ipairs(system) do mine[#mine + 1] = it end      -- the person's own come first
-- 1 - y: down to the edge of the window, without covering the text above.
put(ui.list { w = REST, h = 1 - y, items = mine, activateOnClick = true,
    render = function(it) return (registry.startsUp(it.app) and "[x] " or "[ ] ") .. it.app.name end,
    onActivate = function(_, it)
        registry.setStartup(it.app, not registry.startsUp(it.app))
        f.dirty = true
    end })

-- ---------------------------------------------------------------- sound
topic("sound", "Sound")
local audio = mosaic.lib("audio")
put(ui.checkbox {
    text = "&Play sounds", checked = settings.get("mosaic.sound.enabled") ~= false,
    onChange = function(self)
        settings.set("mosaic.sound.enabled", self.checked)
        save()
        if self.checked then audio.sfx("open") end
    end,
}, 2)
label("Volume:")
put(ui.dropdown {
    w = 12, items = { "0", "1", "2", "3" },
    selected = math.floor(tonumber(settings.get("mosaic.sound.volume")) or 1) + 1,
    onChange = function(_, item)
        settings.set("mosaic.sound.volume", tonumber(item))
        save()
        audio.sfx("open")
    end,
})
-- Measured on open: without this people move the volume and think they broke something.
if not audio.has() then hint("No speaker connected to this computer.") end

-- ---------------------------------------------------------------- relay
topic("relay", "Relay")
label("Address:")
local relayBox = put(ui.textbox {
    w = REST, text = settings.get("mosaic.relay.url") or "", placeholder = "ws://IP:8765/ws/computer",
})
label("Token:")
local tokenBox = put(ui.textbox {
    w = REST, text = settings.get("mosaic.relay.token") or "", placeholder = "token", mask = "*",
}, 2)
local buttonLine = y
put(ui.button { text = "&Save", onClick = function()
    settings.set("mosaic.relay.url", relayBox.text ~= "" and relayBox.text or nil)
    settings.set("mosaic.relay.token", tokenBox.text ~= "" and tokenBox.text or nil)
    save()
    if ui.confirm("Restart the computer to connect now?", "Relay") then mosaic.reboot() end
end })
local runTest = put(ui.button { text = "&Test", alt = true, onClick = function()
    local url = relayBox.text
    if url == "" then ui.msgbox("Fill in the relay address first.", "Relay") return end
    if not http then ui.msgbox("The http API is disabled on this server.", "Relay") return end
    -- TWO questions, and the answer says which one failed. The ping is public, so a wrong token
    -- passed the test and only showed up later, as remote control and music that did not work.
    local httpx = mosaic.lib("httpx")
    local base = url:gsub("^ws", "http"):gsub("/ws/computer$", "")
    local lines = {}
    local body, err = httpx.get(base .. "/api/ping")
    if not body then
        ui.msgbox("The relay did not answer: " .. tostring(err), "Relay")
        return
    end
    lines[#lines + 1] = "Connection: ok"
    local tok = tokenBox.text
    if tok == "" then
        lines[#lines + 1] = "Token: not filled in"
    else
        local body, code = httpx.get(base .. "/api/deps", { Authorization = "Bearer " .. tok })
        if not body then lines[#lines + 1] = "Token: no answer (" .. tostring(code) .. ")"
        elseif code == 200 then
            lines[#lines + 1] = "Token: ok"
            -- The next question of whoever is testing: can it play music?
            local d = textutils.unserialiseJSON(body)
            if type(d) == "table" then
                lines[#lines + 1] = d.ok and "Music: ready"
                    or ("Music: missing " .. table.concat(d.missing or { "?" }, " and "))
            end
        else
            lines[#lines + 1] = "Token: REFUSED (" .. tostring(code) .. ")"
        end
    end
    ui.msgbox(table.concat(lines, "\n"), "Relay")
end })
-- Next to Save when it fits; below it when the window is narrow.
runTest.onLayout = function(self, W)
    local fits = W >= X + 17
    self.x, self.y = fits and X + 9 or X, fits and buttonLine or buttonLine + 1
end
hint("Turns on remote control and music.")

-- ---------------------------------------------------------------- local network
-- Without a password a computer ONLY ANSWERS QUERIES: it refuses every command, and the refusal
-- does not say where to fix it. That is why this hint follows the field.
topic("network", "Network")
put(ui.checkbox {
    text = "&On", checked = settings.get("mosaic.net.enabled") ~= false,
    onChange = function(_, v)
        settings.set("mosaic.net.enabled", v)
        save()
        if ui.confirm("The network only changes after a restart. Restart now?", "Network") then
            mosaic.reboot()
        end
    end,
}, 2)
label("Network name:")
put(ui.textbox {
    w = REST, text = settings.get("mosaic.net.name") or "", placeholder = "same as the PC",
    -- An empty name does not stay empty: netx falls back to the computer label, and netd announces
    -- itself again on the next event, without a restart.
    onChange = function(_, v) keep("mosaic.net.name", v ~= "" and v or nil) end,
})
label("Password:")
local netHint
local function refreshNetHint(v)
    netHint.text = (v or "") == "" and "Without a password this PC only answers queries."
        or "Anyone with the same password can send commands."
    f.dirty = true
end
put(ui.textbox {
    w = REST, mask = "*", text = settings.get("mosaic.net.password") or "",
    onChange = function(_, v)
        keep("mosaic.net.password", v ~= "" and v or nil)
        refreshNetHint(v)
    end,
})
netHint = hint("")
refreshNetHint(settings.get("mosaic.net.password"))

-- ---------------------------------------------------------------- cluster
-- Two computers set as master do not see each other (only nodes check in). The hint says so on
-- screen, right where the role is chosen.
topic("cluster", "Cluster")
local clusterHint
local function refreshClusterHint()
    clusterHint.text = settings.get("mosaic.cluster.role") == "master"
        and "The master gathers the fleet. Only ONE per network."
        or "A node checks in with the master by itself."
    f.dirty = true
end
label("Role:")
put(ui.dropdown {
    w = 12, items = { "node", "master" },
    selected = (settings.get("mosaic.cluster.role") == "master") and 2 or 1,
    onChange = function(_, item)
        settings.set("mosaic.cluster.role", item == "master" and "master" or nil)
        save()
        refreshClusterHint()
    end,
})
label("Group:")
put(ui.textbox {
    w = REST, text = settings.get("mosaic.cluster.group") or "", placeholder = "no group",
    onChange = function(_, v) keep("mosaic.cluster.group", v ~= "" and v or nil) end,
})
label("Master (id):")
put(ui.textbox {
    w = 12, text = tostring(settings.get("mosaic.cluster.master") or ""), placeholder = "any",
    -- Empty = broadcast, and any master on the network picks it up. The default on purpose: a node
    -- works with nothing configured.
    onChange = function(_, v) keep("mosaic.cluster.master", tonumber(v)) end,
})
clusterHint = hint("")
refreshClusterHint()

-- ---------------------------------------------------------------- advanced
topic("all", "Advanced")
put(ui.button { text = "&See all", onClick = function()
    local W, H = term.getSize()
    local items = {}
    for _, n in ipairs(settings.getNames()) do
        if n:match("^mosaic%.") then
            items[#items + 1] = { key = n, text = n .. " = " .. ((n:find("token") or n:find("password"))
                and "********" or textutils.serialise(settings.get(n)):gsub("\n", " ")) }
        end
    end
    local idx = ui.menu(items, 2, 3, W - 4, { maxH = H - 6 })
    if idx then
        local key = items[idx].key
        local fresh = ui.prompt(key .. ":", tostring(settings.get(key) or ""), "Edit option")
        if fresh then
            if fresh == "true" then settings.set(key, true)
            elseif fresh == "false" then settings.set(key, false)
            elseif tonumber(fresh) then settings.set(key, tonumber(fresh))
            elseif fresh == "" then settings.unset(key)
            else settings.set(key, fresh) end
            save()
        end
    end
    f.dirty = true
end })
hint("Lists every system option and lets you edit it by hand.")

list.selected = 1
list.onSelect = function(_, item) f:showTab(item.id) end
f:showTab("general")
f:run()
