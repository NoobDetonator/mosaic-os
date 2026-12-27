-- Theme: named colours used by the WM and the widgets. A single one, for the whole system.
--
-- The names are roles, not colours: `face` is the chrome gray, `highlight` the edge that catches
-- light, `shadow` the one in the shade. The tone of each comes from kernel/palette, which remaps
-- the CC slots to Win95: lightGray=#C0C0C0, white=#FFFFFF, gray=#808080, blue=#000080,
-- cyan=#008080.
return {
    -- 3D relief: the base of all the chrome
    face = colors.lightGray,      faceFg = colors.black,
    highlight = colors.white,     -- lit edge (top/left of a raised relief)
    shadow = colors.gray,         -- dark edge (bottom/right) and the line between windows
    darkShadow = colors.black,

    desktopBg = colors.cyan,      desktopFg = colors.white,
    titleBg = colors.blue,        titleFg = colors.white,        -- focused window
    titleBgInactive = colors.gray, titleFgInactive = colors.white,
    clientBg = colors.black,      clientFg = colors.white,       -- terminal and ROM programs
    taskbarBg = colors.lightGray, taskbarFg = colors.black,
    taskbarActiveBg = colors.lightGray, taskbarActiveFg = colors.black,
    startBg = colors.lightGray,   startFg = colors.black,
    appBg = colors.lightGray,     appFg = colors.black,          -- apps made with ui
    statusBg = colors.gray,       statusFg = colors.white,       -- information footer
    accent = colors.blue,         accentFg = colors.white,
    inputBg = colors.white,       inputFg = colors.black,
    buttonBg = colors.lightGray,  buttonFg = colors.black,       -- Win95 button: gray face
    buttonAltBg = colors.lightGray, buttonAltFg = colors.black,
    selBg = colors.blue,          selFg = colors.white,
    dialogBg = colors.lightGray,  dialogFg = colors.black,
    dialogTitleBg = colors.blue,  dialogTitleFg = colors.white,
    -- Notice and error are a coloured BACKGROUND, never coloured letters: orange, lime or red
    -- written on the gray face have a contrast near 1:1 and vanish.
    toastBg = colors.yellow,      toastFg = colors.black,
    errorBg = colors.red,         errorFg = colors.white,
    -- Secondary text: gray #808080 on the #C0C0C0 face gives ~2:1 contrast. We chose legibility
    -- over fidelity and use navy.
    mutedFg = colors.blue,
}
