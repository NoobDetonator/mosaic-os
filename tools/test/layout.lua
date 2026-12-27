-- Checks the layout of every app: opens each one through the registry, at several window sizes, and
-- reports widgets outside the window, cut text and controls on top of each other.
--
-- Run it through `node tools/layout.js` (it repeats this for each screen size). With the "shots"
-- argument it also dumps each app's screen into /shots.txt.
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path
local photos = (...) == "shots" and fs.open("/shots.txt", "w") or nil

local theme = require("kernel.theme")
local wm = require("kernel.wm")
local proc = require("kernel.proc")
local ui = require("kernel.ui")
proc.api.ui = ui
proc.parentShell = shell
wm.init(term.current())
proc.init()
for _, d in ipairs({ "/os/var", "/apps", "/home", "/home/desktop", "/home/programs" }) do
    if not fs.exists(d) then fs.makeDir(d) end
end
local registry = require("apps.registry")
registry.seed()

local forms = {}
local realForm = ui.form
function ui.form(o)
    local f = realForm(o)
    forms[#forms + 1] = f
    return f
end

local found, seen = {}, 0
local function findOne(app, size, msg) found[#found + 1] = app .. " @" .. size .. ": " .. msg end

local function nameOf(w)
    local t = tostring(w.text or w.placeholder or w.label or "?"):gsub("\n", " ")
    return "'" .. t:sub(1, 24) .. "'"
end

local function verify(app, size, f, W, H)
    local targets = {}
    for _, w in ipairs(f.widgets) do
        if w.visible ~= false and not w.buttons and type(w.w or 1) == "number" then
            seen = seen + 1
            local width = w.w or #tostring(w.text or "")
            if w.x < 1 or w.x + width - 1 > W then
                findOne(app, size, nameOf(w) .. " leaves the window (x=" .. w.x .. " w=" .. width .. " at " .. W .. ")")
            end
            -- Below 35 columns ui.pad's ".." is expected; above that, text must fit.
            if W >= 35 and w.h == 1 and w.w and not w.focusable and type(w.text) == "string"
                and #(w.text:gsub("%s+$", "")) > w.w then
                findOne(app, size, nameOf(w) .. " cut off (" .. #w.text .. " letters at " .. w.w .. ")")
            end
            if w.pinned and w.y > H then findOne(app, size, nameOf(w) .. " pinned outside the window") end
            if w.focusable then targets[#targets + 1] = w end
        end
    end
    for i = 1, #targets do
        for j = i + 1, #targets do
            local a, b = targets[i], targets[j]
            if ((a.pinned or false) == (b.pinned or false) or f:contentHeight() <= H)
                and a.x < b.x + (b.w or 1) and b.x < a.x + (a.w or 1)
                and a.y < b.y + (b.h or 1) and b.y < a.y + (a.h or 1) then
                findOne(app, size, nameOf(a) .. " on top of " .. nameOf(b))
            end
        end
    end
end

local function steps(n)
    for _ = 1, n do os.queueEvent("layout_tick") proc.step() end
end

for _, app in ipairs(registry.all()) do
    if app.path and app.path:match("^/os/apps/") then
        for _, mode in ipairs({ "normal", "maximized", "small" }) do
            forms = {}
            local id = registry.open(app)
            local p = proc.get(id)
            steps(3)
            if p and not p.dead then
                if mode == "maximized" and not p.maximized then
                    wm.toggleMax(p)
                elseif mode == "small" and not wm.tiny then
                    p.maximized = false
                    p.w, p.h = 26, 10
                    wm.apply(p)
                end
                proc.resume(p, "term_resize")
                steps(2)
            end
            local size = p and (p.w .. "x" .. p.h) or "?"
            if not p or p.dead then
                findOne(app.id, mode, "died on open")
            else
                for _, f in ipairs(forms) do
                    if not f.term then
                        -- Apps with tabs: check them one by one, or only the first would be
                        -- measured.
                        local tabNames = {}
                        for _, w in ipairs(f.widgets) do
                            if w.tab and not tabNames[w.tab] then
                                tabNames[w.tab] = true
                                tabNames[#tabNames + 1] = w.tab
                            end
                        end
                        if #tabNames == 0 then verify(app.id, size, f, p.w, p.h) end
                        -- The layout measures the current terminal, and out here that is the whole
                        -- screen.
                        local screen = term.redirect(p.term)
                        for _, a in ipairs(tabNames) do
                            f:showTab(a)
                            verify(app.id .. "/" .. a, size, f, p.w, p.h)
                        end
                        term.redirect(screen)
                    end
                end
                if photos then
                    photos.write("=== " .. app.id .. " " .. mode .. " " .. size .. "\n" .. wm.screenshotText() .. "\n")
                end
                proc.kill(p)
            end
            -- proc_exit stays in the queue; drain it before the next app.
            steps(1)
        end
    end
end

if photos then photos.close() end
local out = fs.open("/layout.txt", "w")
for _, a in ipairs(found) do out.write(a .. "\n") end
out.write(string.format("Layout %dx%d: %d widgets, %d problems\n", wm.W, wm.H, seen, #found))
out.close()
os.shutdown()
