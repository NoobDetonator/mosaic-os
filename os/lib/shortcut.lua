-- Shortcuts (.lnk). A shortcut is a serialised Lua table, nothing more:
--
--   { name = "Files",    app = "files" }                                 -- id in apps/registry
--   { name = "Programs", path = "/home/programs", icon = "folder" }      -- folder
--   { name = "Run",      path = "/apps/test.lua", args = { "-v" } }      -- program with arguments
--
-- This library only reads, writes and names: apps/registry turns `app` into a path, or the two
-- would require each other in a circle.
local fsx = require("lib.fsx")
local programs = require("lib.programs")

local shortcut = {}
shortcut.EXT = ".lnk"

-- Icon by extension. Anything not here falls back to "file"; if the icon's .nfp does not exist,
-- lib/icons falls back to the generic one.
local EXT_ICON = {
    lua = "lua", nfp = "image", nft = "image", bimg = "image",
    txt = "file", md = "file", json = "file", cfg = "file", log = "file",
}

function shortcut.isLink(path)
    return type(path) == "string" and path:lower():sub(-#shortcut.EXT) == shortcut.EXT
end

function shortcut.read(path)
    if not shortcut.isLink(path) then return nil end
    local t = fsx.readTable(path, nil)
    if type(t) ~= "table" then return nil end
    if not t.app and not t.path then return nil end
    return t
end

function shortcut.write(path, spec)
    return fsx.writeTable(path, spec)
end

-- Removes what cannot be in a file name. No accents on purpose: the CC font goes byte by byte, and
-- UTF-8 names come out as garbage.
function shortcut.sanitize(name)
    -- A class in long brackets: escaping a backslash inside quotes is asking for a bug.
    name = tostring(name or "Shortcut"):gsub([=[[/\:*?"<>|]]=], ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then name = "Shortcut" end
    return name
end

-- Creates the .lnk in `dir` without overwriting anything. Returns the path or nil, error.
function shortcut.create(dir, spec)
    if not fs.isDir(dir) then return nil, "Folder does not exist: /" .. tostring(dir) end
    local path = fsx.uniqueName("/" .. fs.combine(dir, shortcut.sanitize(spec.name) .. shortcut.EXT))
    local ok, err = shortcut.write(path, spec)
    if not ok then return nil, err end
    return path
end

-- Name shown on screen: the shortcut's own, or the file name without .lnk.
function shortcut.displayName(path, spec)
    if spec and spec.name then return spec.name end
    local name = fs.getName(path)
    if shortcut.isLink(name) then return name:sub(1, #name - #shortcut.EXT) end
    return name
end

-- Icon name for an entry. `spec` is only filled in when the entry is a shortcut.
function shortcut.iconFor(path, isDir, spec)
    if spec then
        if spec.icon then return spec.icon end
        if spec.app then
            local id = tostring(spec.app):gsub("^user:", "")
            local p = id ~= spec.app and programs.find(id)
            return p and p.image or id
        end
        if spec.path then return shortcut.iconFor(spec.path, fs.isDir(spec.path)) end
        return "app"
    end
    if isDir then return "folder" end
    local ext = tostring(path):lower():match("%.([^.]+)$")
    return EXT_ICON[ext or ""] or "file"
end

function shortcut.demo()
    assert(shortcut.isLink("/home/desktop/Files.lnk"), "should recognise .lnk")
    assert(not shortcut.isLink("/home/note.txt"), "a txt is not a shortcut")
    assert(shortcut.iconFor("/home", true) == "folder", "a folder should use the folder icon")
    assert(shortcut.iconFor("/apps/x.lua") == "lua", "a lua file should use the lua icon")
    assert(shortcut.iconFor("/home/photo.nfp") == "image", "an nfp should use the image icon")
    assert(shortcut.iconFor("/home/readme") == "file", "no extension falls back to the generic icon")
    assert(shortcut.iconFor(nil, false, { app = "files" }) == "files", "an app shortcut uses the id as its icon")
    assert(shortcut.iconFor(nil, false, { app = "user:test" }) == "test", "the user: prefix is not part of the icon")
    assert(shortcut.sanitize("a/b:c") == "abc", "a file name should lose the forbidden characters")
    assert(shortcut.sanitize("   ") == "Shortcut", "an empty name needs a default")

    -- Round trip on disk, in /os/var, which always exists.
    local made = assert(shortcut.create("/os/var", { name = "Demo", app = "files" }))
    local back = assert(shortcut.read(made), "the saved shortcut did not come back")
    assert(back.app == "files", "the shortcut target got lost on the round trip")
    assert(shortcut.displayName(made, back) == "Demo", "wrong name shown")
    fs.delete(made)
    return true
end

return shortcut
