-- Editor: asks for the file and hands it to the ROM `edit`, in the same window. ponytail: the ROM
-- edit is already a full editor; only the file picker was missing.
local ui = mosaic.ui
local args = { ... }
local path = args[1]

if not path then
    term.setBackgroundColor(mosaic.theme.appBg)
    term.clear()
    path = ui.prompt("File to edit:", "/home/new.lua", "Editor")
    if not path then return end
end
if path == "" then return end
path = path:gsub("^/", "")
local dir = fs.getDir(path)
if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end

mosaic.setTitle(nil, "Edit " .. fs.getName(path))
shell.run("/rom/programs/edit.lua", path)
