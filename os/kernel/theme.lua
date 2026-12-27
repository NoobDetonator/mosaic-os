-- Tema: cores nomeadas usadas pelo WM e pelos widgets. E' um so', para o sistema inteiro.
--
-- Os nomes aqui sao papeis, nao cores: `face` e o cinza do chrome, `highlight` e a quina que
-- pega luz, `shadow` a que fica na sombra. Quem escolhe o tom de cada um e o kernel/palette,
-- que remapeia os slots do CC para os tons do Win95: lightGray=#C0C0C0, white=#FFFFFF,
-- gray=#808080, blue=#000080, cyan=#008080.
return {
    -- relevo 3D: a base de todo o chrome
    face = colors.lightGray,      faceFg = colors.black,
    highlight = colors.white,     -- quina iluminada (cima/esquerda no relevo alto)
    shadow = colors.gray,         -- quina escura (baixo/direita) e fio entre janelas
    darkShadow = colors.black,

    desktopBg = colors.cyan,      desktopFg = colors.white,
    titleBg = colors.blue,        titleFg = colors.white,        -- janela focada
    titleBgInactive = colors.gray, titleFgInactive = colors.white,
    clientBg = colors.black,      clientFg = colors.white,       -- terminal e programas da ROM
    taskbarBg = colors.lightGray, taskbarFg = colors.black,
    taskbarActiveBg = colors.lightGray, taskbarActiveFg = colors.black,
    startBg = colors.lightGray,   startFg = colors.black,
    appBg = colors.lightGray,     appFg = colors.black,          -- apps feitos com ui
    statusBg = colors.gray,       statusFg = colors.white,       -- rodape de informacao
    accent = colors.blue,         accentFg = colors.white,
    inputBg = colors.white,       inputFg = colors.black,
    buttonBg = colors.lightGray,  buttonFg = colors.black,       -- botao Win95: face cinza
    buttonAltBg = colors.lightGray, buttonAltFg = colors.black,
    selBg = colors.blue,          selFg = colors.white,
    dialogBg = colors.lightGray,  dialogFg = colors.black,
    dialogTitleBg = colors.blue,  dialogTitleFg = colors.white,
    -- Aviso e erro sao FUNDO colorido, nunca letra colorida: laranja, lima ou vermelho escritos
    -- sobre a face cinza tem contraste perto de 1:1 e somem.
    toastBg = colors.yellow,      toastFg = colors.black,
    errorBg = colors.red,         errorFg = colors.white,
    -- Texto secundario: o cinza #808080 sobre a face #C0C0C0 da contraste ~2:1 e some.
    -- Escolhemos legibilidade em vez de fidelidade e usamos o azul-marinho.
    mutedFg = colors.blue,
}
