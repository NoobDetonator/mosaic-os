-- 3D mesh: a list of triangles with chainable transforms, and generators that need no model file.
--
--   local mesh = mosaic.lib("mesh")
--   local m = mesh.cube():scale(2):translate(0, 1, 0)
--   local m2 = mesh.voxels(result.layers, { w = 15, h = 1, d = 15 })
--
-- Each triangle is an array of nine numbers plus the colour, not a table of named fields. Ugly to
-- read and on purpose: in Lua without a JIT a numeric index is measurably faster than a string key,
-- and the rasteriser touches all of them on every frame.
--
--   tri = { x1, y1, z1, x2, y2, z2, x3, y3, z3, c = colour }
local mesh = {}

local Model = {}
Model.__index = Model

-- `closed` says the mesh is a closed shell, so dropping back faces does not change the drawing.
-- Planes and grids are open: with culling they vanish seen from below.
function mesh.new(tris, closed)
    return setmetatable({ tris = tris or {}, closed = closed or false }, Model)
end

function mesh.isModel(m) return getmetatable(m) == Model end

function Model:add(x1, y1, z1, x2, y2, z2, x3, y3, z3, c)
    self.tris[#self.tris + 1] = { x1, y1, z1, x2, y2, z2, x3, y3, z3, c = c }
    return self
end

-- A quad becomes two triangles, keeping the corner order.
function Model:quad(a, b, c, d, color)
    self:add(a[1], a[2], a[3], b[1], b[2], b[3], c[1], c[2], c[3], color)
    self:add(a[1], a[2], a[3], c[1], c[2], c[3], d[1], d[2], d[3], color)
    return self
end

function Model:count() return #self.tris end

function Model:clone()
    local out = {}
    for i, t in ipairs(self.tris) do
        out[i] = { t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8], t[9], c = t.c }
    end
    return mesh.new(out, self.closed)
end

function Model:translate(dx, dy, dz)
    dx, dy, dz = dx or 0, dy or 0, dz or 0
    for _, t in ipairs(self.tris) do
        t[1], t[2], t[3] = t[1] + dx, t[2] + dy, t[3] + dz
        t[4], t[5], t[6] = t[4] + dx, t[5] + dy, t[6] + dz
        t[7], t[8], t[9] = t[7] + dx, t[8] + dy, t[9] + dz
    end
    return self
end

function Model:scale(sx, sy, sz)
    sy = sy or sx
    sz = sz or sx
    for _, t in ipairs(self.tris) do
        t[1], t[2], t[3] = t[1] * sx, t[2] * sy, t[3] * sz
        t[4], t[5], t[6] = t[4] * sx, t[5] * sy, t[6] * sz
        t[7], t[8], t[9] = t[7] * sx, t[8] * sy, t[9] * sz
    end
    return self
end

function Model:rotate(rx, ry, rz)
    rx, ry, rz = rx or 0, ry or 0, rz or 0
    local cx, sx = math.cos(rx), math.sin(rx)
    local cy, sy = math.cos(ry), math.sin(ry)
    local cz, sz = math.cos(rz), math.sin(rz)
    for _, t in ipairs(self.tris) do
        for i = 0, 6, 3 do
            local x, y, z = t[i + 1], t[i + 2], t[i + 3]
            -- Y (horizontal turn), then X (tilt), then Z (roll).
            x, z = x * cy + z * sy, -x * sy + z * cy
            y, z = y * cx - z * sx, y * sx + z * cx
            x, y = x * cz - y * sz, x * sz + y * cz
            t[i + 1], t[i + 2], t[i + 3] = x, y, z
        end
    end
    return self
end

function Model:bounds()
    if #self.tris == 0 then return 0, 0, 0, 0, 0, 0 end
    local inf = math.huge
    local x0, y0, z0, x1, y1, z1 = inf, inf, inf, -inf, -inf, -inf
    for _, t in ipairs(self.tris) do
        for i = 0, 6, 3 do
            local x, y, z = t[i + 1], t[i + 2], t[i + 3]
            if x < x0 then x0 = x end
            if y < y0 then y0 = y end
            if z < z0 then z0 = z end
            if x > x1 then x1 = x end
            if y > y1 then y1 = y end
            if z > z1 then z1 = z end
        end
    end
    return x0, y0, z0, x1, y1, z1
end

function Model:center()
    local x0, y0, z0, x1, y1, z1 = self:bounds()
    return self:translate(-(x0 + x1) / 2, -(y0 + y1) / 2, -(z0 + z1) / 2)
end

-- Puts the base at zero, so the model "stands" on the floor.
function Model:alignBottom()
    local _, y0 = self:bounds()
    return self:translate(0, -y0, 0)
end

-- Makes the largest dimension 1, so the camera does not need to know the model size.
function Model:normalizeScale()
    local x0, y0, z0, x1, y1, z1 = self:bounds()
    local largest = math.max(x1 - x0, y1 - y0, z1 - z0)
    if largest <= 0 then return self end
    return self:scale(1 / largest)
end

-- A single colour, or a from-to map.
function Model:mapColor(c)
    for _, t in ipairs(self.tris) do
        if type(c) == "table" then t.c = c[t.c] or t.c else t.c = c end
    end
    return self
end

-- ---------------------------------------------------------------- generators

-- Tones per face: top, side and bottom. 16 colours are not enough for real shading, so depth comes
-- from three fixed tones, and that already reads as volume.
mesh.TOP, mesh.SIDE, mesh.BOTTOM = colors.white, colors.lightGray, colors.gray

-- Cube of edge 1 with a corner at the origin.
function mesh.cube(opts)
    opts = opts or {}
    local top = opts.top or mesh.TOP
    local side = opts.side or mesh.SIDE
    local base = opts.bottom or mesh.BOTTOM
    local m = mesh.new()
    local p = function(x, y, z) return { x, y, z } end
    m:quad(p(0, 1, 0), p(1, 1, 0), p(1, 1, 1), p(0, 1, 1), top)
    m:quad(p(0, 0, 1), p(1, 0, 1), p(1, 0, 0), p(0, 0, 0), base)
    m:quad(p(0, 0, 0), p(1, 0, 0), p(1, 1, 0), p(0, 1, 0), side)
    m:quad(p(1, 0, 1), p(0, 0, 1), p(0, 1, 1), p(1, 1, 1), side)
    m:quad(p(0, 0, 1), p(0, 0, 0), p(0, 1, 0), p(0, 1, 1), side)
    m:quad(p(1, 0, 0), p(1, 0, 1), p(1, 1, 1), p(1, 1, 0), side)
    m.closed = true
    return m
end

function mesh.plane(opts)
    opts = opts or {}
    local s = opts.size or 1
    local c = opts.color or mesh.TOP
    local y = opts.y or 0
    return mesh.new():quad({ 0, y, 0 }, { s, y, 0 }, { s, y, s }, { 0, y, s }, c)
end

-- Height grid: fn(i, j) returns the height. For function surfaces.
function mesh.grid(nx, nz, fn, opts)
    opts = opts or {}
    local m = mesh.new()
    local color = opts.color or mesh.TOP
    for j = 0, nz - 1 do
        for i = 0, nx - 1 do
            local a = { i, fn(i, j) or 0, j }
            local b = { i + 1, fn(i + 1, j) or 0, j }
            local c = { i + 1, fn(i + 1, j + 1) or 0, j + 1 }
            local d = { i, fn(i, j + 1) or 0, j + 1 }
            m:quad(a, b, c, d, color)
        end
    end
    return m
end

-- Mesh from the result of mcmath.build. Only outward faces go in: in a solid shape the inner faces
-- are the vast majority and none of them shows.
--
-- opts.maxFaces caps the size; the second return says how many faces were left out.
function mesh.voxels(layers, w, h, d, opts)
    opts = opts or {}
    local limit = opts.maxFaces or 4000
    local top = opts.top or mesh.TOP
    local side = opts.side or mesh.SIDE
    local base = opts.bottom or mesh.BOTTOM
    local m = mesh.new(nil, true)     -- a voxel shell is always closed
    local dropped = 0

    local function full(x, y, z)
        if x < 1 or x > w or y < 1 or y > h or z < 1 or z > d then return false end
        local l = layers[y]
        return l and l[z] and l[z][x] and true or false
    end

    local faces = 0
    for y = 1, h do
        for z = 1, d do
            for x = 1, w do
                if full(x, y, z) then
                    local x0, y0, z0 = x - 1, y - 1, z - 1
                    local x1, y1, z1 = x, y, z
                    local list = {}
                    if not full(x, y + 1, z) then
                        list[#list + 1] = { { x0, y1, z0 }, { x1, y1, z0 }, { x1, y1, z1 }, { x0, y1, z1 }, top }
                    end
                    if not full(x, y - 1, z) then
                        list[#list + 1] = { { x0, y0, z1 }, { x1, y0, z1 }, { x1, y0, z0 }, { x0, y0, z0 }, base }
                    end
                    if not full(x, y, z - 1) then
                        list[#list + 1] = { { x0, y0, z0 }, { x1, y0, z0 }, { x1, y1, z0 }, { x0, y1, z0 }, side }
                    end
                    if not full(x, y, z + 1) then
                        list[#list + 1] = { { x1, y0, z1 }, { x0, y0, z1 }, { x0, y1, z1 }, { x1, y1, z1 }, side }
                    end
                    if not full(x - 1, y, z) then
                        list[#list + 1] = { { x0, y0, z1 }, { x0, y0, z0 }, { x0, y1, z0 }, { x0, y1, z1 }, side }
                    end
                    if not full(x + 1, y, z) then
                        list[#list + 1] = { { x1, y0, z0 }, { x1, y0, z1 }, { x1, y1, z1 }, { x1, y1, z0 }, side }
                    end
                    for _, q in ipairs(list) do
                        if faces < limit then
                            m:quad(q[1], q[2], q[3], q[4], q[5])
                            faces = faces + 1
                        else
                            dropped = dropped + 1
                        end
                    end
                end
            end
        end
    end
    return m, dropped
end

function mesh.demo()
    local c = mesh.cube()
    assert(c:count() == 12, "a cube is 12 triangles, got " .. c:count())
    assert(c.closed, "a cube is a closed shell")
    assert(not mesh.plane().closed, "a plane is open: with culling it would vanish seen from below")
    assert(not mesh.grid(2, 2, function() return 0 end).closed, "a grid is open")
    assert(mesh.cube():clone().closed, "clone must keep the closed mark")
    local x0, y0, z0, x1, y1, z1 = c:bounds()
    assert(x0 == 0 and y0 == 0 and z0 == 0 and x1 == 1 and y1 == 1 and z1 == 1,
        "the default cube should go from 0 to 1 on all three axes")

    local t = mesh.cube():translate(5, 0, 0)
    local tx0, _, _, tx1 = t:bounds()
    assert(tx0 == 5 and tx1 == 6, "translate did not move the box")

    local s = mesh.cube():scale(2)
    local _, _, _, sx1 = s:bounds()
    assert(sx1 == 2, "scale did not change the size")

    local ct = mesh.cube():center()
    local cx0, _, _, cx1 = ct:bounds()
    assert(math.abs(cx0 + 0.5) < 1e-9 and math.abs(cx1 - 0.5) < 1e-9, "center did not center")

    local n = mesh.cube():scale(10):normalizeScale()
    local _, _, _, nx1, ny1 = n:bounds()
    assert(math.abs(math.max(nx1, ny1) - 1) < 1e-9, "normalizeScale should leave the largest at 1")

    local ab = mesh.cube():translate(0, 7, 0):alignBottom()
    local _, ay0 = ab:bounds()
    assert(math.abs(ay0) < 1e-9, "alignBottom should put the base at zero")

    -- half a turn in Y puts the box back in the same place, mirrored
    local r = mesh.cube():center():rotate(0, math.pi, 0)
    local rx0, _, _, rx1 = r:bounds()
    assert(math.abs(rx0 + 0.5) < 1e-6 and math.abs(rx1 - 0.5) < 1e-6, "the 180 degree rotation came out crooked")

    -- clone does not share the triangles
    local orig = mesh.cube()
    local copied = orig:clone():translate(100, 0, 0)
    local ox1 = select(4, orig:bounds())
    assert(ox1 == 1, "changing the copy changed the original")
    assert(select(4, copied:bounds()) == 101, "the copy did not move")

    -- colour
    local col = mesh.cube():mapColor(colors.red)
    for _, tri in ipairs(col.tris) do assert(tri.c == colors.red, "mapColor did not paint everything") end

    -- voxels: a lone block has all six faces
    local one = { [1] = { [1] = { [1] = true } } }
    local mv = mesh.voxels(one, 1, 1, 1)
    assert(mv:count() == 12, "a single block is 6 faces = 12 triangles, got " .. mv:count())

    -- two blocks side by side lose the two touching faces
    local two = { [1] = { [1] = { [1] = true, [2] = true } } }
    local m2 = mesh.voxels(two, 2, 1, 1)
    assert(m2:count() == 20, "two blocks side by side are 10 faces = 20 triangles, got " .. m2:count())

    -- the face cap cuts and reports it
    local m3, dropped = mesh.voxels(one, 1, 1, 1, { maxFaces = 2 })
    assert(m3:count() == 4 and dropped == 4, "the face cap did not cut correctly")

    -- grid
    local g = mesh.grid(3, 3, function() return 0 end)
    assert(g:count() == 18, "a 3x3 grid is 9 squares = 18 triangles, got " .. g:count())

    return true
end

return mesh
