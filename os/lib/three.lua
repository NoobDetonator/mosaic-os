-- 3D camera and rasteriser, drawing on a lib/pixel sub-pixel canvas.
--
--   local three = mosaic.lib("three")
--   local frame = three.frame(canvas)
--   frame:setCamera(0, 2, -6, 0.2, 0, 0)
--   frame:draw({ { model = m } })
--
-- Written after studying Pine3D's architecture (frame, camera, object, model, buffer), but it is
-- not Pine3D: this project takes no external dependencies. What differs:
--
--   * sub-pixel output (2x3 per cell), so 102x57 points on a 51x19 screen;
--   * a z-buffer per point instead of sorting polygons, which gets crossing meshes right;
--   * colours go through the Mosaic palette, which remaps 7 of the 16.
--
-- Conventions: left-handed. With an unturned camera +x goes right, +y up and **+z into the
-- screen**. `setCamera(0, 0, -5)` looks at the origin.
local three = {}

three.NEAR = 0.05        -- nothing closer than this is drawn

local Frame = {}
Frame.__index = Frame

function three.frame(canvas)
    local f = setmetatable({
        canvas = canvas,
        cam = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 },
        fov = 70,
        cull = false,        -- see the comment in Frame:draw
        zbuf = {},
    }, Frame)
    f:setFoV(70)
    return f
end

function Frame:setCanvas(canvas)
    self.canvas = canvas
    return self
end

function Frame:setCamera(x, y, z, rx, ry, rz)
    local c = self.cam
    c.x, c.y, c.z = x or c.x, y or c.y, z or c.z
    c.rx, c.ry, c.rz = rx or c.rx, ry or c.ry, rz or c.rz
    return self
end

function Frame:setFoV(degrees)
    self.fov = math.max(10, math.min(170, degrees or 70))
    return self
end

-- Points the camera at a target, from a distance, with both angles. This is how a preview spins:
-- the target stays and the camera goes around it.
function Frame:orbit(target, dist, spin, height)
    local cx = math.cos(height) * dist
    self.cam.x = target[1] - math.sin(spin) * cx
    self.cam.y = target[2] + math.sin(height) * dist
    self.cam.z = target[3] - math.cos(spin) * cx
    self.cam.ry = spin
    self.cam.rx = -height
    return self
end

-- Sines, cosines and scale of the frame. Computing this costs four trig calls and a table, so
-- whoever draws in a loop asks once with `frame:begin()` and reuses it.
function Frame:begin()
    local c = self.cam
    local canvas = self.canvas
    return {
        sinY = math.sin(c.ry), cosY = math.cos(c.ry),
        sinX = math.sin(c.rx), cosX = math.cos(c.rx),
        sinZ = math.sin(c.rz), cosZ = math.cos(c.rz), hasZ = c.rz ~= 0,
        camX = c.x, camY = c.y, camZ = c.z,
        -- The buffer starts at 1, so the middle of w points is (w + 1) / 2, not w / 2.
        cx = (canvas.w + 1) / 2, cy = (canvas.h + 1) / 2,
        -- A CC sub-pixel is square (3x3 texels), so there is no aspect correction.
        scale = (canvas.w / 2) / math.tan(math.rad(self.fov) / 2),
    }
end
Frame.angles = Frame.begin      -- old name

-- World to camera space, WITHOUT the perspective division. The near-plane clip must happen here,
-- before dividing by z.
function Frame:view(x, y, z, pre)
    local dx, dy, dz = x - pre.camX, y - pre.camY, z - pre.camZ
    local ax = dx * pre.cosY - dz * pre.sinY
    local az = dx * pre.sinY + dz * pre.cosY
    local ay = dy * pre.cosX - az * pre.sinX
    local bz = dy * pre.sinX + az * pre.cosX
    if pre.hasZ then
        ax, ay = ax * pre.cosZ - ay * pre.sinZ, ax * pre.sinZ + ay * pre.cosZ
    end
    return ax, ay, bz
end

-- World to screen. Returns px, py, depth, or nil when it is behind the camera. `pre` is optional:
-- pass the one from `frame:begin()` to avoid four trig calls per point.
function Frame:project(x, y, z, pre)
    pre = pre or self:begin()
    local ax, ay, bz = self:view(x, y, z, pre)
    if bz <= three.NEAR then return nil end
    return pre.cx + ax / bz * pre.scale, pre.cy - ay / bz * pre.scale, bz
end
Frame.map3dTo2d = Frame.project

function Frame:clear(color)
    self.canvas:clear(color or colors.black)
    local zb = self.zbuf
    for i = 1, self.canvas.w * self.canvas.h do zb[i] = 0 end
    return self
end

-- Z-buffered triangle, by scanline.
--
-- The interpolated depth is 1/z, which varies linearly on screen; interpolating z itself would skew
-- the comparison on tilted faces. As 1/z is affine in x and y, both gradients are constant over the
-- triangle and the inner loop only adds.
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local function raster(buf, zb, W, H, x1, y1, w1, x2, y2, w2, x3, y3, w3, color, cull)
    local area = (x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1)
    if area == 0 then return 0 end
    if cull and area > 0 then return 0 end

    -- Plano de 1/z: w(x, y) = w1 + A*(x - x1) + B*(y - y1)
    local inv = 1 / area
    local A = ((w2 - w1) * (y3 - y1) - (w3 - w1) * (y2 - y1)) * inv
    local B = ((w3 - w1) * (x2 - x1) - (w2 - w1) * (x3 - x1)) * inv

    -- Sorts the vertices by y: a on top, c at the bottom.
    local ax, ay, bx, by, cx, cy = x1, y1, x2, y2, x3, y3
    if ay > by then ax, ay, bx, by = bx, by, ax, ay end
    if by > cy then bx, by, cx, cy = cx, cy, bx, by end
    if ay > by then ax, ay, bx, by = bx, by, ax, ay end

    local ytop = max(1, ceil(ay))
    local ybot = min(H, floor(cy))
    if ytop > ybot then return 0 end

    -- Edge slopes: the long one (a-c) and the two short ones (a-b and b-c).
    local dAC = (cy ~= ay) and (cx - ax) / (cy - ay) or 0
    local dAB = (by ~= ay) and (bx - ax) / (by - ay) or 0
    local dBC = (cy ~= by) and (cx - bx) / (cy - by) or 0

    local painted = 0
    for py = ytop, ybot do
        local xl = ax + dAC * (py - ay)
        local xr
        if py < by then xr = ax + dAB * (py - ay) else xr = bx + dBC * (py - by) end
        if xl > xr then xl, xr = xr, xl end
        local pxi = max(1, ceil(xl))
        local pxf = min(W, floor(xr))
        if pxi <= pxf then
            local row = buf[py]
            local base = (py - 1) * W
            local w = w1 + A * (pxi - x1) + B * (py - y1)
            for px = pxi, pxf do
                local i = base + px
                if w > zb[i] then
                    zb[i] = w
                    row[px] = color
                end
                w = w + A
            end
            painted = 1
        end
    end
    return painted
end

-- ---------------------------------------------------------------- near-plane clip
-- Without this a vertex behind the camera made `project` return nil and the WHOLE TRIANGLE was
-- dropped, so near geometry vanished in pieces when the camera moved.
--
-- Sutherland-Hodgman against a single plane (z = NEAR), in camera space. Output: 0, 3 or 4 vertices
-- in a flat array.
local sx, sy, sz = {}, {}, {}        -- reused scratch: nothing here yields

local function clipNear(out, ax, ay, az, bx, by, bz, cx, cy, cz)
    local near = three.NEAR
    sx[1], sy[1], sz[1] = ax, ay, az
    sx[2], sy[2], sz[2] = bx, by, bz
    sx[3], sy[3], sz[3] = cx, cy, cz
    local n, j = 0, 3
    for i = 1, 3 do
        local zp, zc = sz[j], sz[i]
        local insideP, insideC = zp >= near, zc >= near
        if insideP ~= insideC then
            local t = (near - zp) / (zc - zp)
            out[n + 1] = sx[j] + (sx[i] - sx[j]) * t
            out[n + 2] = sy[j] + (sy[i] - sy[j]) * t
            out[n + 3] = near
            n = n + 3
        end
        if insideC then
            out[n + 1] = sx[i]
            out[n + 2] = sy[i]
            out[n + 3] = sz[i]
            n = n + 3
        end
        j = i
    end
    return n / 3
end
three.clipNear = clipNear            -- exposed for the self-check

-- objects: { { model = , x = , y = , z = , rx = , ry = , rz = , scale = } , ... }. The object
-- transforms are applied per vertex on the fly, without copying the model.
--
-- About `cull`: the mesh decides, through its `closed` mark, or `opts.cull` when the caller wants
-- to. Measured: 13% off the frame.
--
-- Wireframe mode: the three edges of the triangle, with no fill and NO z-buffer, so lines go over
-- everything. Hiding edges would mean drawing the faces first just to fill the buffer. Back-face
-- culling still applies, and on a closed model it solves half of the problem.
local function wireTri(canvas, x1, y1, x2, y2, x3, y3, color, cull)
    if cull and (x2 - x1) * (y3 - y1) - (y2 - y1) * (x3 - x1) > 0 then return end
    canvas:line(x1, y1, x2, y2, color)
    canvas:line(x2, y2, x3, y3, color)
    canvas:line(x3, y3, x1, y1, color)
end

function Frame:draw(objects, opts)
    opts = opts or {}
    local pre = self:begin()
    local canvas, zb = self.canvas, self.zbuf
    local buf, W, H = canvas.buf, canvas.w, canvas.h
    canvas.blitCache = nil        -- the rasteriser writes straight to the buffer
    -- Back-face culling: `opts.cull` rules, otherwise the mesh decides through `closed`. With a
    -- z-buffer it only saves time, as long as the mesh really is closed.
    local cullOpt = opts.cull
    local wire = opts.wire
    local near = three.NEAR
    local pcx, pcy, pesc = pre.cx, pre.cy, pre.scale

    local poly = {}                  -- up to 4 vertices after the clip
    local px, py, pw = {}, {}, {}    -- the same vertices, already projected
    local sent, dropped = 0, 0

    for _, obj in ipairs(objects) do
        local m = obj.model or obj[1]
        if m then
            local cull = cullOpt
            if cull == nil then cull = self.cull or m.closed end
            local ox, oy, oz = obj.x or 0, obj.y or 0, obj.z or 0
            local esc = obj.scale or 1
            local rx, ry, rz = obj.rx or 0, obj.ry or 0, obj.rz or 0
            local hasLabel = rx ~= 0 or ry ~= 0 or rz ~= 0
            local cxr, sxr, cyr, syr, czr, szr = 1, 0, 1, 0, 1, 0
            if hasLabel then
                cxr, sxr = math.cos(rx), math.sin(rx)
                cyr, syr = math.cos(ry), math.sin(ry)
                czr, szr = math.cos(rz), math.sin(rz)
            end

            local function point(x, y, z)
                x, y, z = x * esc, y * esc, z * esc
                if hasLabel then
                    x, z = x * cyr + z * syr, -x * syr + z * cyr
                    y, z = y * cxr - z * sxr, y * sxr + z * cxr
                    x, y = x * czr - y * szr, x * szr + y * czr
                end
                return self:view(x + ox, y + oy, z + oz, pre)
            end

            for _, t in ipairs(m.tris) do
                local ax, ay, az = point(t[1], t[2], t[3])
                local bx, by, bz = point(t[4], t[5], t[6])
                local cx, cy, cz = point(t[7], t[8], t[9])
                local color = t.c or colors.white

                if az >= near and bz >= near and cz >= near then
                    -- The common path, which is why it touches no table: passing the vertices
                    -- through an intermediate array cost 21 table operations per triangle and
                    -- DOUBLED the time of a 10 thousand triangle scene. Measured.
                    local ia, ib, ic = 1 / az, 1 / bz, 1 / cz
                    if wire then
                        wireTri(canvas,
                            pcx + ax * ia * pesc, pcy - ay * ia * pesc,
                            pcx + bx * ib * pesc, pcy - by * ib * pesc,
                            pcx + cx * ic * pesc, pcy - cy * ic * pesc, color, cull)
                    else
                        raster(buf, zb, W, H,
                            pcx + ax * ia * pesc, pcy - ay * ia * pesc, ia,
                            pcx + bx * ib * pesc, pcy - by * ib * pesc, ib,
                            pcx + cx * ic * pesc, pcy - cy * ic * pesc, ic, color, cull)
                    end
                    sent = sent + 1
                else
                    -- The rare path: something is behind the camera. Only here the array comes in.
                    local nv = clipNear(poly, ax, ay, az, bx, by, bz, cx, cy, cz)
                    if nv >= 3 then
                        for k = 1, nv do
                            local iz = 1 / poly[k * 3]
                            px[k] = pcx + poly[k * 3 - 2] * iz * pesc
                            py[k] = pcy - poly[k * 3 - 1] * iz * pesc
                            pw[k] = iz
                        end
                        if wire then
                            -- Outline of the clipped polygon, not the edges of the two triangles:
                            -- that way the inner diagonal does not show.
                            if not (cull and (px[2] - px[1]) * (py[3] - py[1])
                                - (py[2] - py[1]) * (px[3] - px[1]) > 0) then
                                for k = 1, nv do
                                    local j = k % nv + 1
                                    canvas:line(px[k], py[k], px[j], py[j], color)
                                end
                            end
                        else
                            raster(buf, zb, W, H, px[1], py[1], pw[1], px[2], py[2], pw[2],
                                px[3], py[3], pw[3], color, cull)
                            if nv == 4 then
                                raster(buf, zb, W, H, px[1], py[1], pw[1], px[3], py[3], pw[3],
                                    px[4], py[4], pw[4], color, cull)
                            end
                        end
                        sent = sent + 1
                        dropped = dropped + 1
                    end
                end
            end
        end
    end
    return sent, dropped
end

function three.demo()
    local pixel = require("lib.pixel")
    local mesh = require("lib.mesh")

    local canvas = pixel.new(20, 8, colors.black)     -- 40 x 24 points
    local f = three.frame(canvas)
    local midX, midY = (canvas.w + 1) / 2, (canvas.h + 1) / 2

    -- A point right ahead of the camera lands mid-screen.
    f:setCamera(0, 0, -5, 0, 0, 0)
    local px, py = f:map3dTo2d(0, 0, 0)
    assert(px and math.abs(px - midX) < 0.01, "the point ahead should land in the middle in x")
    assert(math.abs(py - midY) < 0.01, "the point ahead should land in the middle in y")

    -- What is behind does not project.
    assert(f:map3dTo2d(0, 0, -10) == nil, "a point behind the camera must not project")

    -- Further away means closer to the centre.
    local near = select(1, f:map3dTo2d(1, 0, 0))
    f:setCamera(0, 0, -50)
    local far = select(1, f:map3dTo2d(1, 0, 0))
    assert(math.abs(far - midX) < math.abs(near - midX),
        "wrong perspective: a distant object should shrink")

    -- Roll: with the camera turned 90 degrees on its own axis, what was on the right goes up.
    f:setCamera(0, 0, -5, 0, 0, 0)
    local dx = select(1, f:map3dTo2d(1, 0, 0)) - midX
    f:setCamera(0, 0, -5, 0, 0, math.pi / 2)
    local rx2, ry2 = f:map3dTo2d(1, 0, 0)
    assert(math.abs(rx2 - midX) < 0.01, "with a 90 degree roll the point should leave the x axis")
    assert(math.abs((midY - ry2) - dx) < 0.01, "the roll did not move the point up")
    f:setCamera(0, 0, -5, 0, 0, 0)

    -- ---------------------------------------------------------------- clipping
    local out = {}
    -- Everything in front: comes out the same, three vertices.
    assert(three.clipNear(out, 0, 0, 1, 1, 0, 1, 0, 1, 1) == 3, "triangle fully in front")
    -- Everything behind: nothing comes out.
    assert(three.clipNear(out, 0, 0, -1, 1, 0, -1, 0, 1, -1) == 0, "triangle fully behind")
    -- One vertex in front: becomes one triangle.
    local n1 = three.clipNear(out, 0, 0, 1, 1, 0, -1, 0, 1, -1)
    assert(n1 == 3, "one vertex in front should give one triangle, got " .. n1)
    -- Two in front: become four vertices, that is, two triangles.
    local n2 = three.clipNear(out, 0, 0, 1, 1, 0, 1, 0, 1, -1)
    assert(n2 == 4, "two vertices in front should give four points, got " .. n2)
    -- The clipped vertex lies exactly on the plane.
    for k = 1, n2 do
        assert(out[k * 3] >= three.NEAR - 1e-9, "a vertex stayed behind the plane after clipping")
    end

    -- In practice: a triangle with one vertex behind the camera. The two front vertices are on
    -- opposite sides of the axis, so what is left lands INSIDE the screen.
    local cross = mesh.new()
    cross:add(-2, -1, 3, 2, -1, 3, 0, 1, -1, colors.white)
    f:setCamera(0, 0, 0, 0, 0, 0)
    f:clear(colors.black)
    local sent, dropped = f:draw({ { model = cross } })
    assert(sent == 1 and dropped == 1, "the triangle should have been clipped and drawn")
    local paintedClip = 0
    for y = 1, canvas.h do
        for x = 1, canvas.w do
            if canvas:get(x, y) ~= colors.black then paintedClip = paintedClip + 1 end
        end
    end
    assert(paintedClip > 100, "a triangle crossing the camera should paint, painted " .. paintedClip)

    -- Everything behind paints nothing, and does not count as clipped.
    f:clear(colors.black)
    local behind = mesh.new()
    behind:add(-2, -1, -3, 2, -1, -3, 0, 1, -3, colors.white)
    local env2, cort2 = f:draw({ { model = behind } })
    assert(env2 == 0 and cort2 == 0, "a triangle fully behind should not reach the rasteriser")

    -- ---------------------------------------------------------------- rest
    f:setCamera(0, 0, -4, 0, 0, 0)
    f:clear(colors.black)
    local cube = mesh.cube():center()
    local n = f:draw({ { model = cube } })
    assert(n == 12, "should have drawn the 12 triangles, drew " .. n)
    local painted = 0
    for y = 1, canvas.h do
        for x = 1, canvas.w do
            if canvas:get(x, y) ~= colors.black then painted = painted + 1 end
        end
    end
    assert(painted > 20, "the cube barely painted the screen: " .. painted .. " points")

    -- z-buffer: what is in front wins, even when drawn first.
    f:clear(colors.black)
    local near2 = mesh.cube():center():mapColor(colors.red)
    local far2 = mesh.cube():center():scale(3):mapColor(colors.lime)
    f:draw({ { model = near2, z = 0 }, { model = far2, z = 6 } })
    local middle = canvas:get(math.floor(midX), math.floor(midY))
    assert(middle == colors.red, "the front cube must win over the back one, got " .. tostring(middle))

    -- And the reverse: drawing the back one later must not erase the front one.
    f:clear(colors.black)
    f:draw({ { model = far2, z = 6 }, { model = near2, z = 0 } })
    middle = canvas:get(math.floor(midX), math.floor(midY))
    assert(middle == colors.red, "draw order must not change the result with a z-buffer")

    -- Clearing resets the depth, or the next frame would inherit the previous one.
    f:clear(colors.black)
    assert(f.zbuf[1] == 0, "clear must reset the z-buffer")

    -- Orbit: the camera stays at the requested distance AND looks at the target. Checking only the
    -- distance is not enough: with the turn's sign swapped it is right in distance and pointed the
    -- wrong way.
    for _, spin in ipairs({ 0, 0.7, 2.5, -1.2 }) do
        for _, alt in ipairs({ 0, 0.5, -0.8 }) do
            f:orbit({ 0, 0, 0 }, 10, spin, alt)
            local d = math.sqrt(f.cam.x ^ 2 + f.cam.y ^ 2 + f.cam.z ^ 2)
            assert(math.abs(d - 10) < 1e-6, "the orbit should keep the distance, got " .. d)
            local ax, ay, az = f:map3dTo2d(0, 0, 0)
            assert(ax, "the orbit target must be visible (turn " .. spin .. ")")
            assert(math.abs(ax - midX) < 0.01 and math.abs(ay - midY) < 0.01,
                "the orbit target must land mid-screen, landed at " .. ax .. "," .. ay)
            assert(math.abs(az - 10) < 1e-6, "the depth of the target must be the distance")
        end
    end

    -- Target away from the origin.
    f:orbit({ 3, 1, -2 }, 8, 1.1, 0.4)
    local bx, by = f:map3dTo2d(3, 1, -2)
    assert(bx and math.abs(bx - midX) < 0.01 and math.abs(by - midY) < 0.01,
        "orbiting an offset target did not center it")

    -- A reused `begin` gives the same result as computing on the spot.
    local pre = f:begin()
    local qx, qy = f:project(3, 1, -2, pre)
    assert(math.abs(qx - midX) < 0.01 and math.abs(qy - midY) < 0.01,
        "projecting with a stored `pre` must match projecting without it")

    -- ---------------------------------------------------------------- wireframe
    -- The wireframe draws the edge and leaves the inside empty; the filled one paints both.
    local oneCube = mesh.cube():center():mapColor(colors.red)
    f:orbit({ 0, 0, 0 }, 2.5, 0.6, 0.4)
    f:clear(colors.black)
    f:draw({ { model = oneCube } }, { wire = true })
    local mx, my = math.floor(midX), math.floor(midY)
    assert(canvas:get(mx, my) == colors.black, "the inside of the wireframe must stay empty")
    local onEdge = 0
    for y = 1, canvas.h do
        for x = 1, canvas.w do if canvas:get(x, y) ~= colors.black then onEdge = onEdge + 1 end end
    end
    assert(onEdge > 20, "the wireframe barely drew any edge: " .. onEdge .. " points")

    f:clear(colors.black)
    f:draw({ { model = oneCube } })
    assert(canvas:get(mx, my) == colors.red, "the filled one must paint the inside")
    local full = 0
    for y = 1, canvas.h do
        for x = 1, canvas.w do if canvas:get(x, y) ~= colors.black then full = full + 1 end end
    end
    assert(full > onEdge, "the filled one must paint more than the wireframe")

    -- Camera inside the cube: the polygon clipped at the near plane must become a wireframe without
    -- hanging.
    f:setCamera(0, 0, 0, 0, 0, 0)
    f:clear(colors.black)
    f:draw({ { model = mesh.cube():center():scale(4) } }, { wire = true, cull = false })

    return true
end

return three
