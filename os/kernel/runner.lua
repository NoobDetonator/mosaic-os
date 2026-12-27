-- Run by the ROM shell inside each window: runs the program with exact arguments and, on error,
-- holds the window open so the user can read the message. A program that must keep running does not
-- wait for anyone: its window closes and the kernel opens it again.
local args = { ... }
local path = table.remove(args, 1)
if not path then return end
local ok = shell.execute(path, table.unpack(args))
if not ok and mosaic then
    mosaic.proc.current.failed = true
    if mosaic.holdOnError() then
        print("")
        term.setTextColor(colors.yellow)
        print("Press any key to close.")
        os.pullEvent("key")
    end
end
