-- Mosaic OS: entry point. Lives in the root of the computer. Create the file /os/safemode to skip
-- the boot.
if fs.exists("/os/safemode") then
    print("Mosaic OS: safe mode (delete /os/safemode to go back to normal).")
    return
end

-- The computer went off in the middle of an update: undo it and start with the version from before.
local ok, err = pcall(function()
    if fs.exists("/.mosaic-update") then dofile("/os/lib/update.lua").recover() end
end)
if not ok then
    printError("Mosaic OS: could not undo the interrupted update: " .. tostring(err))
    print("If this repeats, run the installer again.")
elseif not fs.exists("/os/boot.lua") then
    printError("Mosaic OS: /os/boot.lua not found. Run the installer again.")
    return
else
    -- shell.run does not raise: it prints the error and returns false. Leaving to the shell on
    -- purpose returns true.
    ok = shell.run("/os/boot.lua")
end
if ok then return end

-- There may be nobody near to turn it back on, so it tries again by itself.
print("")
print("Mosaic OS stopped. Restarting in 15 seconds.")
print("Press any key to stay in the ROM shell.")
local timer = os.startTimer(15)
while true do
    local ev, id = os.pullEventRaw()
    if ev == "timer" and id == timer then os.reboot() end
    if ev == "key" or ev == "terminate" then break end
end
sleep(0)      -- the letter of that key would land in the prompt
print("Type 'edit /os/boot.lua' to investigate, or create /os/safemode to skip the boot.")
