-- File clipboard (cut / copy / paste).
--
-- mosaic.require keeps a single copy of each module, so two Files windows see the same clipboard:
-- that is what makes "cut here, paste there" work between windows.
local fsx = require("lib.fsx")

local clip = {}
clip.mode = nil     -- "copy" | "cut" | nil
clip.paths = {}

-- Path in fs.combine form: no leading slash, no double slash.
local function norm(p) return fs.combine(tostring(p or ""), "") end

function clip.set(mode, paths)
    if type(paths) == "string" then paths = { paths } end
    clip.mode = (#(paths or {}) > 0) and mode or nil
    clip.paths = {}
    for _, p in ipairs(paths or {}) do clip.paths[#clip.paths + 1] = norm(p) end
end

function clip.copy(paths) clip.set("copy", paths) end
function clip.cut(paths) clip.set("cut", paths) end
function clip.clear() clip.mode = nil clip.paths = {} end
function clip.has() return clip.mode ~= nil and #clip.paths > 0 end

function clip.describe()
    if not clip.has() then return "" end
    local verb = clip.mode == "cut" and "cut" or "copied"
    if #clip.paths == 1 then return fs.getName(clip.paths[1]) .. " " .. verb end
    return #clip.paths .. " items " .. verb
end

-- Pastes into `destDir`. Returns true, or false and a message ready for msgbox. `progress(i, total,
-- name)` is optional.
--
-- A failure halfway stops: what was already moved stays moved. That is the honest behaviour without
-- a transaction, and the message says which file it stopped at.
function clip.paste(destDir, progress)
    if not clip.has() then return false, "The clipboard is empty." end
    local dest = norm(destDir)
    if not fs.isDir(dest) and dest ~= "" then return false, "The destination is not a folder." end
    -- fs.isReadOnly is NOT a usable guard: measured on CraftOS-PC, it returns true for any
    -- subfolder and false only at the root. So check the case guaranteed in every CC
    -- implementation, /rom, and let the rest fail in fs itself, whose message comes through the
    -- pcall below.
    if dest == "rom" or dest:sub(1, 4) == "rom/" then
        return false, "That folder is read-only."
    end

    local moving = clip.mode == "cut"
    local total = #clip.paths
    for i, src in ipairs(clip.paths) do
        if not fs.exists(src) then
            clip.clear()
            return false, "The original is gone: /" .. src
        end
        -- Pasting a folder inside itself would send fs into infinite recursion.
        if fs.isDir(src) and (dest == src or dest:sub(1, #src + 1) == src .. "/") then
            return false, "A folder cannot be pasted inside itself."
        end
        local target = fs.combine(dest, fs.getName(src))
        local skip = false
        if target == src then
            -- Cut and paste in the same place does nothing; copy becomes "name (2)".
            if moving then skip = true else target = norm(fsx.uniqueName("/" .. target)) end
        elseif fs.exists(target) then
            target = norm(fsx.uniqueName("/" .. target))
        end
        if not skip then
            if progress then progress(i, total, fs.getName(src)) end
            local ok, err = pcall(moving and fs.move or fs.copy, src, target)
            if not ok then
                if moving then clip.clear() end
                return false, tostring(err)
            end
        end
    end
    if moving then clip.clear() end
    return true
end

function clip.demo()
    -- Outside /os ON PURPOSE: on both test benches /os is a MOUNTED folder, and CraftOS-PC answers
    -- isReadOnly = true inside a mount even with --mount-rw. The test would fail because of the
    -- environment and not the code.
    local root = "/clipdemo"
    if fs.exists(root) then fs.delete(root) end
    fs.makeDir(root .. "/a")
    fs.makeDir(root .. "/b")
    fsx.write(root .. "/a/note.txt", "hi")

    clip.clear()
    assert(not clip.has(), "the clipboard should start empty")
    local ok, err = clip.paste(root .. "/b")
    assert(not ok and err, "pasting with an empty clipboard should fail without crashing")

    clip.cut(root .. "/a/note.txt")
    assert(clip.has() and clip.mode == "cut", "the cut was not stored")
    assert(clip.paste(root .. "/b"), "pasting should have worked")
    assert(not fs.exists(root .. "/a/note.txt"), "cut should move, not copy")
    assert(fs.exists(root .. "/b/note.txt"), "the file did not reach the destination")
    assert(not clip.has(), "after pasting, the cut must leave the clipboard")

    clip.copy(root .. "/b/note.txt")
    assert(clip.paste(root .. "/b"), "copying into the same folder should work")
    assert(fs.exists(root .. "/b/note (2).txt"), "a name clash should become 'note (2)'")
    assert(clip.has(), "a copy stays valid after pasting")

    fs.makeDir(root .. "/b/inside")
    clip.cut(root .. "/b")
    local ok2, err2 = clip.paste(root .. "/b/inside")
    assert(not ok2 and err2, "pasting a folder inside itself must be refused")
    assert(fs.exists(root .. "/b"), "the refusal must not have touched anything")

    -- /rom is read-only in every CC implementation: the only destination that can be refused in
    -- advance with confidence.
    clip.copy(root .. "/b/note.txt")
    local ok3, err3 = clip.paste("/rom")
    assert(not ok3 and err3, "pasting into /rom must be refused")
    assert(not fs.exists("/rom/note.txt"), "the refusal must not have written to the ROM")

    clip.clear()
    fs.delete(root)
    return true
end

return clip
