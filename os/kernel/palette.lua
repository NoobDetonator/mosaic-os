-- Palette: remaps some of CC's 16 colours to Windows 95 tones.
--
-- CC lets you choose WHICH 16 colours show, never HOW MANY. We change 7 slots and leave the other 9
-- as CC ships them, so old .nfp files and ROM programs still look right.
--
-- NOTE: CC's `window` API photographs the parent's palette when a window is created and pushes it
-- back on every `redraw()`. So the palette must be applied to the root terminal BEFORE
-- `wm.init(root)` creates the canvas. Applied later, the compositor itself silently undoes it on
-- the next frame.
local palette = {}

-- Official colours of the Win95 "Windows Standard" scheme.
palette.win95 = {
    [colors.white]     = 0xFFFFFF,  -- 3D highlight (top-left corner of the relief)
    [colors.lightGray] = 0xC0C0C0,  -- face: background of windows, buttons, menus, taskbar
    [colors.gray]      = 0x808080,  -- 3D shadow / title of an inactive window
    [colors.black]     = 0x000000,  -- outer shadow and text
    [colors.blue]      = 0x000080,  -- active title bar and selection
    [colors.lightBlue] = 0x1084D0,  -- end of the title bar gradient
    [colors.cyan]      = 0x008080,  -- desktop (the classic teal)
}
-- Untouched: orange, magenta, yellow, lime, pink, purple, brown, green, red.

function palette.apply(t, map)
    if not t or not t.setPaletteColour then return false end
    for color, rgb in pairs(map or palette.win95) do
        pcall(t.setPaletteColour, color, rgb)
    end
    return true
end

-- Gives the terminal its stock colours back. `nativePaletteColour` is from 1.81 and does not exist
-- in the JS emulator, hence the guard.
function palette.restore(t)
    if not t or not t.setPaletteColour or not t.nativePaletteColour then return false end
    for i = 0, 15 do
        local c = 2 ^ i
        local ok, r, g, b = pcall(t.nativePaletteColour, c)
        if ok and r then pcall(t.setPaletteColour, c, r, g, b) end
    end
    return true
end

return palette
