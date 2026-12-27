-- Mosaic performance measurements. Run with `node tools/craftos.js bench [--size 80x30]`.
--
-- For optimising with numbers instead of guesses. Times here come from CraftOS-PC or the emulator,
-- which are faster than the in-game computer: what matters is the RATIO between lines, and the cost
-- per frame against the Minecraft tick (50 ms).
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path

settings.define("mosaic.clock", { type = "string", default = "real" })
local theme = require("kernel.theme")
local wm = require("kernel.wm")
local proc = require("kernel.proc")
local pixel = require("lib.pixel")
local iconlib = require("lib.icons")
local vector = require("lib.vector")
local mesh = require("lib.mesh")
local three = require("lib.three")
local mcmath = require("lib.mcmath")
proc.api.ui = require("kernel.ui")
proc.parentShell = shell
wm.init(term.current())
proc.init()

local results = {}

-- os.clock has tick resolution (0.05 s); epoch("utc") gives real milliseconds.
--
-- Median of several rounds, not the mean of one: with few iterations a garbage collector pause
-- inside the loop dominated the number. The min and max go in the report so the spread is visible.
local function bench(name, times, fn, rounds)
    rounds = rounds or 5
    fn()                       -- once off the record, to pay the loading cost
    local samples = {}
    for r = 1, rounds do
        if collectgarbage then pcall(collectgarbage) end
        local t0 = os.epoch("utc")
        for _ = 1, times do fn() end
        samples[r] = (os.epoch("utc") - t0) / times
    end
    table.sort(samples)
    results[#results + 1] = { name = name, times = times,
        each = samples[math.ceil(#samples / 2)], min = samples[1], max = samples[#samples] }
end

-- A loose line in the report, for a number that is not a time.
local function note(text)
    results[#results + 1] = { name = text, note = true }
end

local lastMarker = 0
proc.spawn { title = "sentinel", hidden = true, fn = function()
    while true do local _, id = os.pullEvent("test_marker") lastMarker = id end
end }
local marker = 0
local function pump()
    marker = marker + 1
    os.queueEvent("test_marker", marker)
    for _ = 1, 400 do
        if lastMarker >= marker then return end
        proc.step()
    end
end

-- ---------------------------------------------------------------- scenario
local bootStart = os.epoch("utc")
local desk = proc.launch("/os/apps/desktop.lua", {}, {
    title = "Desktop", chrome = false, bottom = true, noclose = true,
    x = 1, y = 1, w = wm.W, h = wm.H - 1, bg = theme.desktopBg, fg = theme.desktopFg,
})
pump()
results[#results + 1] = { name = "open the desktop", times = 1,
    total = os.epoch("utc") - bootStart, each = os.epoch("utc") - bootStart }

local appStart = os.epoch("utc")
local files = proc.launch("/os/apps/files.lua", {}, { title = "Files" })
pump()
results[#results + 1] = { name = "open the Files app", times = 1,
    total = os.epoch("utc") - appStart, each = os.epoch("utc") - appStart }

local procs = proc.list()

-- ---------------------------------------------------------------- measurements
bench("compositor frame (2 windows)", 200, function()
    wm.render(procs, proc.focus)
end)

-- With nothing changed, the diff should only send the clock row.
bench("unchanged frame (diff only)", 200, function()
    wm.render(procs, proc.focus)
end)

bench("icon already cached", 500, function()
    iconlib.draw(wm.canvas, "files", 2, 2, theme.desktopBg)
end)

bench("icon built from scratch", 20, function()
    iconlib.clearCache()
    iconlib.draw(wm.canvas, "files", 2, 2, theme.desktopBg)
end)

bench("full-screen canvas (fromImage)", 10, function()
    local img = {}
    for y = 1, wm.H * 3 do
        local row = {}
        for x = 1, wm.W * 2 do row[x] = colors.blue end
        img[y] = row
    end
    pixel.fromImage(img, wm.W, wm.H, colors.black)
end)

local logo = vector.load("/os/share/vectors/logo.lua")
if logo then
    bench("rasterised vector (6x4 cells)", 20, function()
        vector.clearCache()
        vector.rasterize(logo, 6, 4, colors.black)
    end)
end

bench("one kernel step (empty event)", 200, function()
    os.queueEvent("bench_ping")
    proc.step()
end)

-- ---------------------------------------------------------------- 3D
-- Each cost measured on its own. The three 3D lines used to include frame:clear, thousands of table
-- writes by itself: for the 12-triangle cube the clear cost more than the drawing.
do
    local canvas = pixel.new(wm.W, wm.H - 4, colors.black)
    local frame = three.frame(canvas)
    frame:orbit({ 0, 0, 0 }, 2.2, 0.7, 0.5)
    frame:clear(colors.black)      -- pay for the z-buffer growth before measuring

    note(string.format("  (canvas %dx%d cells = %d points)", canvas.cols, canvas.rows,
        canvas.w * canvas.h))

    bench("3D: clear (canvas + zbuf)", 100, function() frame:clear(colors.black) end)
    bench("3D: canvas:render (the output)", 100, function() canvas:render(wm.canvas, 1, 1) end)

    local cube = mesh.cube():center()
    bench("3D: cube 12 tri, clear+draw", 200, function()
        frame:clear(colors.black)
        frame:draw({ { model = cube } })
    end)

    -- A sweep with the SAME screen coverage: separates the cost per triangle from the cost per
    -- pixel.
    local function grid(n)
        return mesh.grid(n, n, function() return 0 end):center():normalizeScale()
    end
    for _, n in ipairs({ 7, 22, 71 }) do
        local g = grid(n)
        note("  (grid " .. n .. "x" .. n .. ": " .. g:count() .. " triangles)")
        bench("3D: grid " .. n .. "x" .. n .. ", clear+draw", 20, function()
            frame:clear(colors.black)
            frame:draw({ { model = g } })
        end)
    end

    local circ = mcmath.build("circle", { w = 15 })
    local circleMesh = mesh.voxels(circ.layers, circ.w, circ.h, circ.d)
    circleMesh:center():normalizeScale()
    note("  (circle 15: " .. circleMesh:count() .. " triangles)")
    bench("3D: solid circle 15", 20, function()
        frame:clear(colors.black)
        frame:draw({ { model = circleMesh } })
    end)

    local sphere = mcmath.build("sphere", { w = 15, hollow = true })
    local sphereMesh, dropped = mesh.voxels(sphere.layers, sphere.w, sphere.h, sphere.d, { maxFaces = 100000 })
    sphereMesh:center():normalizeScale()
    note("  (hollow sphere 15: " .. sphereMesh:count() .. " tri, " .. sphere.total ..
        " blocks, dropped " .. dropped .. ")")
    bench("3D: hollow sphere 15", 10, function()
        frame:clear(colors.black)
        frame:draw({ { model = sphereMesh } })
    end)

    -- The voxel mesh declares itself closed, so the line above already measures WITH back-face
    -- culling. This one turns it off, for comparison.
    bench("3D: hollow sphere 15, no culling", 10, function()
        frame:clear(colors.black)
        frame:draw({ { model = sphereMesh } }, { cull = false })
    end)

    bench("3D: build the sphere mesh", 5, function()
        mesh.voxels(sphere.layers, sphere.w, sphere.h, sphere.d, { maxFaces = 100000 })
    end)

    -- A whole frame, both ways: a new canvas and frame every time, and reusing them. The difference
    -- is exactly what the app gains by keeping both.
    bench("3D: frame with a new canvas and frame", 20, function()
        local c = pixel.new(wm.W, wm.H - 4, colors.black)
        local f = three.frame(c)
        f:orbit({ 0, 0, 0 }, 2.2, 0.7, 0.5)
        f:clear(colors.black)
        f:draw({ { model = circleMesh } })
        c:render(wm.canvas, 1, 1)
    end)
    bench("3D: frame reusing both", 20, function()
        frame:orbit({ 0, 0, 0 }, 2.2, 0.7, 0.5)
        frame:clear(colors.black)
        frame:draw({ { model = circleMesh } })
        canvas:render(wm.canvas, 1, 1)
    end)
end

-- ---------------------------------------------------------------- audio
-- The question that decides the player design: can a whole chunk be decoded at once, or must the
-- daemon split it? A 16 KiB chunk is ~2.7 s of sound, but the 7 s CC limit is per RESUME. Above ~50
-- ms I would split it.
do
    local audio = require("lib.audio")
    local dec = audio.decoder()
    if dec then
        -- DFPWM uses 1 bit per sample and accepts any input, so random bytes measure the same as
        -- real music and need no file.
        local parts = {}
        for i = 1, audio.CHUNK do parts[i] = string.char(math.random(0, 255)) end
        local chunk = table.concat(parts)
        note(string.format("  (chunk of %d bytes = %d samples = %.1f s of sound)",
            #chunk, #chunk * 8, (#chunk * 8) / audio.RATE))
        bench("audio: decode one DFPWM chunk", 5, function() dec(chunk) end)
    else
        note("  (no cc.audio.dfpwm in this ROM: decoding not measured)")
    end
end

-- ---------------------------------------------------------------- report
-- Goes to a file, not just the screen: the report outgrew the 19 terminal lines and the 3D
-- measurements scrolled away unnoticed.
local lines = {
    string.format("Mosaic bench - screen %dx%d (%d x %d sub-pixels)", wm.W, wm.H, wm.W * 2, wm.H * 3),
    "",
}
for _, r in ipairs(results) do
    if r.note then
        lines[#lines + 1] = r.name
    else
        local deployed = (r.max and r.min and r.max > r.min) and
            string.format("  (%.2f to %.2f)", r.min, r.max) or ""
        lines[#lines + 1] = string.format("%-34s %7.2f ms%s", r.name:sub(1, 34), r.each, deployed)
    end
end
lines[#lines + 1] = ""
lines[#lines + 1] = "For reference: one Minecraft tick is 50 ms."

local text = table.concat(lines, "\n")
local h = fs.open("/out/bench.txt", "w")
if h then h.write(text) h.close() end

term.redirect(term.native())
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
print("bench done: " .. #results .. " lines in /out/bench.txt")
os.shutdown(0)
