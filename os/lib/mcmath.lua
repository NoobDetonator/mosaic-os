-- Minecraft math: shapes in blocks, and the conversion to stacks and containers.
--
--   local mc = mosaic.lib("mcmath")
--   local r = mc.build("circle", { w = 15 })
--   r.total            -- how many blocks
--   r.layers[1][z][x]  -- true where there is a block
--
-- The circle rule is the classic builder's one: the block centre against the radius, `((x + 0.5) -
-- r)^2 + ((z + 0.5) - r)^2 <= r^2`. It gets even and odd diameters right and gives the drawing
-- everyone knows (diameter 7 = 37 blocks).
local mcmath = {}

-- Size cap. A 64x64x64 sphere is already a quarter of a million cells; beyond that the generation
-- would pass the 7 seconds CC allows without a yield.
mcmath.MAX_DIM = 64

mcmath.shapes = {
    { id = "rectangle", name = "Rectangle", dims = { "w", "d" } },
    { id = "box",     name = "Box",     dims = { "w", "h", "d" } },
    { id = "circle",   name = "Circle",   dims = { "w" } },
    { id = "ellipse",    name = "Ellipse",    dims = { "w", "d" } },
    { id = "cylinder",  name = "Cylinder",  dims = { "w", "h", "d" } },
    { id = "sphere",    name = "Sphere",    dims = { "w" } },
    { id = "ellipsoid", name = "Ellipsoid", dims = { "w", "h", "d" } },
    { id = "dome",    name = "Dome",    dims = { "w", "h" } },
    { id = "cone",      name = "Cone",      dims = { "w", "h" } },
    { id = "diamond",   name = "Diamond",   dims = { "w", "d" } },
    { id = "triangle", name = "Triangle", dims = { "w", "d" } },
}

function mcmath.shapeById(id)
    for _, s in ipairs(mcmath.shapes) do if s.id == id then return s end end
    return nil
end

local function clampDim(v, default)
    v = tonumber(v) or default
    v = math.floor(v)
    if v < 1 then v = 1 end
    if v > mcmath.MAX_DIM then v = mcmath.MAX_DIM end
    return v
end

-- ---------------------------------------------------------------- shapes
-- Each one returns a function inside(x, y, z) with indices starting at zero.

local function insideFor(kind, w, h, d)
    local rx, ry, rz = w / 2, h / 2, d / 2

    if kind == "rectangle" or kind == "box" then
        return function() return true end

    elseif kind == "circle" or kind == "ellipse" or kind == "cylinder" then
        -- No y term: the same section repeated on every layer.
        return function(x, _, z)
            local dx, dz = (x + 0.5 - rx) / rx, (z + 0.5 - rz) / rz
            return dx * dx + dz * dz <= 1
        end

    elseif kind == "sphere" or kind == "ellipsoid" then
        return function(x, y, z)
            local dx = (x + 0.5 - rx) / rx
            local dy = (y + 0.5 - ry) / ry
            local dz = (z + 0.5 - rz) / rz
            return dx * dx + dy * dy + dz * dz <= 1
        end

    elseif kind == "dome" then
        -- Half a sphere: the centre in y is at the base, so layer 0 is the widest.
        return function(x, y, z)
            local dx = (x + 0.5 - rx) / rx
            local dy = (y + 0.5) / h
            local dz = (z + 0.5 - rz) / rz
            return dx * dx + dy * dy + dz * dz <= 1
        end

    elseif kind == "cone" then
        return function(x, y, z)
            local scale = 1 - (y + 0.5) / h      -- the radius shrinks going up
            if scale <= 0 then return false end
            local dx = (x + 0.5 - rx) / (rx * scale)
            local dz = (z + 0.5 - rz) / (rz * scale)
            return dx * dx + dz * dz <= 1
        end

    elseif kind == "diamond" then
        return function(x, _, z)
            local dx, dz = math.abs(x + 0.5 - rx) / rx, math.abs(z + 0.5 - rz) / rz
            return dx + dz <= 1
        end

    elseif kind == "triangle" then
        -- Isosceles seen from above: a tip at the front, the base at the back.
        return function(x, _, z)
            local frac = (z + 0.5) / d
            local half = frac * rx
            return math.abs(x + 0.5 - rx) <= half
        end
    end
    return nil
end

-- ---------------------------------------------------------------- crust

-- Removes the inside, leaving `thickness` wall layers. An axis of size 1 does not count as a
-- neighbour: in a one-layer shape "above" and "below" are always empty and the whole shape would
-- become crust.
local function hollowOut(grid, w, h, d, thickness)
    local current = grid
    local crust = {}
    for y = 1, h do
        crust[y] = {}
        for z = 1, d do crust[y][z] = {} end
    end

    for _ = 1, thickness do
        local border = {}
        for y = 1, h do
            for z = 1, d do
                for x = 1, w do
                    if current[y][z][x] then
                        local outside = false
                        if w > 1 and (x == 1 or x == w or not current[y][z][x - 1] or not current[y][z][x + 1]) then outside = true end
                        if not outside and d > 1 and (z == 1 or z == d or not current[y][z - 1][x] or not current[y][z + 1][x]) then outside = true end
                        if not outside and h > 1 and (y == 1 or y == h or not current[y - 1][z][x] or not current[y + 1][z][x]) then outside = true end
                        if outside then
                            border[#border + 1] = { y, z, x }
                            crust[y][z][x] = true
                        end
                    end
                end
            end
        end
        if #border == 0 then break end
        for _, c in ipairs(border) do current[c[1]][c[2]][c[3]] = false end
    end
    return crust
end

-- ---------------------------------------------------------------- generation

-- params: { w, h, d, hollow, thickness }. Returns { kind, w, h, d, layers, total, perLayer } or
-- nil, reason.
function mcmath.build(kind, params)
    params = params or {}
    local shape = mcmath.shapeById(kind)
    if not shape then return nil, "unknown shape '" .. tostring(kind) .. "'" end

    local w = clampDim(params.w, 7)
    local d = clampDim(params.d, w)
    local h = clampDim(params.h, 1)
    -- Single-section shapes have one layer; round 3D ones use their own diameter.
    if kind == "circle" or kind == "ellipse" or kind == "rectangle"
        or kind == "diamond" or kind == "triangle" then h = 1 end
    if kind == "circle" or kind == "sphere" then d = w end
    if kind == "sphere" then h = w end

    local inside = insideFor(kind, w, h, d)
    if not inside then return nil, "shape without a rule: " .. kind end

    local grid = {}
    for y = 1, h do
        local layer = {}
        for z = 1, d do
            local row = {}
            for x = 1, w do row[x] = inside(x - 1, y - 1, z - 1) end
            layer[z] = row
        end
        grid[y] = layer
    end

    if params.hollow then
        local thick = math.max(1, math.floor(tonumber(params.thickness) or 1))
        grid = hollowOut(grid, w, h, d, thick)
    end

    local total, perLayer = 0, {}
    for y = 1, h do
        local n = 0
        for z = 1, d do
            for x = 1, w do if grid[y][z][x] then n = n + 1 end end
        end
        perLayer[y] = n
        total = total + n
    end

    return { kind = kind, w = w, h = h, d = d, layers = grid, total = total, perLayer = perLayer,
        hollow = params.hollow and true or false }
end

-- ---------------------------------------------------------------- stacks and containers

mcmath.STACK = 64

-- The plural is written out: not every name takes a plain "s".
mcmath.containers = {
    { id = "chest",   name = "Chest",       plural = "chests",        slots = 27 },
    { id = "double",  name = "Double chest", plural = "double chests", slots = 54 },
    { id = "barrel",  name = "Barrel",    plural = "barrels",      slots = 27 },
    { id = "shulker", name = "Shulker",   plural = "shulkers",    slots = 27 },
    { id = "hopper",  name = "Hopper",     plural = "hoppers",       slots = 5 },
}

function mcmath.containerById(id)
    for _, c in ipairs(mcmath.containers) do if c.id == id then return c end end
    return nil
end

-- Returns whole stacks and the loose rest.
function mcmath.stacks(n, size)
    size = math.max(1, math.floor(tonumber(size) or mcmath.STACK))
    n = math.max(0, math.floor(tonumber(n) or 0))
    return math.floor(n / size), n % size
end

-- How many full containers, plus what is left in stacks and loose items.
function mcmath.containersFor(n, size, slots)
    size = math.max(1, math.floor(tonumber(size) or mcmath.STACK))
    slots = math.max(1, math.floor(tonumber(slots) or 27))
    n = math.max(0, math.floor(tonumber(n) or 0))
    local perContainer = size * slots
    local full = math.floor(n / perContainer)
    local rest = n % perContainer
    local st, items = mcmath.stacks(rest, size)
    return { containers = full, stacks = st, items = items, perContainer = perContainer }
end

-- How many items fit in `n` containers.
function mcmath.capacity(n, size, slots)
    size = math.max(1, math.floor(tonumber(size) or mcmath.STACK))
    slots = math.max(1, math.floor(tonumber(slots) or 27))
    return math.max(0, math.floor(tonumber(n) or 0)) * size * slots
end

-- Short text: "2 chests + 3 stacks + 12".
function mcmath.describe(n, size, slots, name, plural)
    local r = mcmath.containersFor(n, size, slots)
    local parts = {}
    if r.containers > 0 then
        parts[#parts + 1] = r.containers .. " " ..
            (r.containers > 1 and (plural or ((name or "chest") .. "s")) or (name or "chest"))
    end
    if r.stacks > 0 then parts[#parts + 1] = r.stacks .. " stack" .. (r.stacks > 1 and "s" or "") end
    if r.items > 0 or #parts == 0 then parts[#parts + 1] = tostring(r.items) end
    return table.concat(parts, " + ")
end

-- ---------------------------------------------------------------- self-check

function mcmath.demo()
    local function count(kind, p)
        local r = assert(mcmath.build(kind, p))
        return r
    end

    -- rectangle: the math you can do in your head
    local ret = count("rectangle", { w = 5, d = 5 })
    assert(ret.total == 25, "a full 5x5 rectangle should give 25, got " .. ret.total)
    local hollow = count("rectangle", { w = 5, d = 5, hollow = true })
    assert(hollow.total == 16, "a 5x5 frame should give 16, got " .. hollow.total)
    local hollow2 = count("rectangle", { w = 7, d = 7, hollow = true, thickness = 2 })
    assert(hollow2.total == 49 - 9, "a wall of 2 in a 7x7 should leave 40, got " .. hollow2.total)

    -- circle: 37 for diameter 7 is the known number of the classic rule
    assert(count("circle", { w = 1 }).total == 1, "a circle of 1 should be 1 block")
    assert(count("circle", { w = 2 }).total == 4, "a circle of 2 should be 4 blocks")
    local c7 = count("circle", { w = 7 })
    assert(c7.total == 37, "a circle of diameter 7 should give 37, got " .. c7.total)
    assert(c7.w == 7 and c7.d == 7 and c7.h == 1, "the circle has the wrong dimensions")

    -- symmetry in all four directions
    for z = 1, 7 do
        for x = 1, 7 do
            local v = c7.layers[1][z][x]
            assert(v == c7.layers[1][z][8 - x], "circle is asymmetric on the x axis")
            assert(v == c7.layers[1][8 - z][x], "circle is asymmetric on the z axis")
            assert(v == c7.layers[1][x][z], "a circle should be the same mirrored on the diagonal")
        end
    end

    -- the crust always fits inside the full shape, and is smaller
    local c15 = count("circle", { w = 15 })
    local c15o = count("circle", { w = 15, hollow = true })
    assert(c15o.total < c15.total, "a hollow circle should have fewer blocks than a full one")
    assert(c15o.total > 0, "a hollow circle must not be empty")
    for z = 1, 15 do
        for x = 1, 15 do
            if c15o.layers[1][z][x] then
                assert(c15.layers[1][z][x], "the crust falls outside the full shape")
            end
        end
    end

    -- sphere and dome
    assert(count("sphere", { w = 1 }).total == 1, "a sphere of 1 should be 1 block")
    local sphere = count("sphere", { w = 9 })
    assert(sphere.w == 9 and sphere.h == 9 and sphere.d == 9, "the box of a sphere should be a cube")
    assert(sphere.perLayer[5] > sphere.perLayer[1], "the middle layer of the sphere must be the largest")
    local dome = count("dome", { w = 11, h = 6 })
    assert(dome.perLayer[1] > dome.perLayer[6], "the dome must get narrower towards the top")
    local cone = count("cone", { w = 11, h = 6 })
    assert(cone.perLayer[1] > cone.perLayer[6], "the cone must get narrower towards the top")

    -- the total matches the sum of the layers
    local sum = 0
    for _, n in ipairs(sphere.perLayer) do sum = sum + n end
    assert(sum == sphere.total, "the total does not match the sum of the layers")

    -- size cap and unknown shape
    local large = count("rectangle", { w = 999, d = 1 })
    assert(large.w == mcmath.MAX_DIM, "the dimension should have been capped")
    local nothing, reason = mcmath.build("inverted_pyramid", {})
    assert(nothing == nil and reason, "an unknown shape should be refused")

    -- stacks and containers
    local st, rest = mcmath.stacks(100, 64)
    assert(st == 1 and rest == 36, "100 items should give 1 stack and 36, got " .. st .. " and " .. rest)
    assert(select(1, mcmath.stacks(64, 64)) == 1, "64 items are exactly 1 stack")
    local r = mcmath.containersFor(1728, 64, 27)
    assert(r.containers == 1 and r.stacks == 0 and r.items == 0, "1728 items are 1 full chest")
    local r2 = mcmath.containersFor(1729, 64, 27)
    assert(r2.containers == 1 and r2.stacks == 0 and r2.items == 1, "1729 is 1 chest and 1 item")
    assert(mcmath.capacity(2, 64, 27) == 3456, "two chests hold 3456 items")
    assert(mcmath.capacity(1, 16, 27) == 432, "chest of an item that stacks to 16")
    assert(mcmath.describe(0, 64, 27, "chest") == "0", "zero should show as 0")
    assert(mcmath.describe(1729, 64, 27, "chest", "chests"):find("1 chest"), "wrong description: " ..
        mcmath.describe(1729, 64, 27, "chest", "chests"))
    assert(mcmath.describe(3458, 64, 27, "chest", "chests"):find("2 chests"), "wrong plural")
    assert(mcmath.describe(6913, 64, 54, "double chest", "double chests"):find("2 double chests"),
        "the written plural counts, not an s at the end")
    for _, c in ipairs(mcmath.containers) do
        assert(c.plural and c.slots > 0, "container without a plural or slots: " .. c.id)
    end

    return true
end

return mcmath
