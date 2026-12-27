-- Mosaic OS: entry point. Lives in the root of the computer. Create the file /os/safemode to skip
-- the boot.
if fs.exists("/.mosaic-update") then
    printError("Mosaic OS: update interrupted. Run the installer again to recover.")
    return
end
if fs.exists("/os/safemode") then
    print("Mosaic OS: safe mode (delete /os/safemode to go back to normal).")
    return
end

if not fs.exists("/os/boot.lua") then
    printError("Mosaic OS: /os/boot.lua not found. Run the installer again.")
    return
end

local ok, err = pcall(shell.run, "/os/boot.lua")
if not ok then
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    printError("Mosaic OS failed to start:")
    printError(tostring(err))
    print("")
    print("You are in the ROM shell. Type 'edit /os/boot.lua' to investigate,")
    print("or create /os/safemode to skip the boot next time.")
end
