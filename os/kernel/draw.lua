-- Primitivas de desenho do chrome: o relevo 3D do Windows 95.
--
-- A ideia do Win95 e simular luz vindo de cima e da esquerda. Um botao "alto" tem quina clara
-- em cima/esquerda e escura embaixo/direita; ao ser pressionado as quinas trocam e ele parece
-- afundar. Fundo de campo de texto e sempre "afundado".
--
-- Duas espessuras:
--   * celula inteira (`frame`/`bevel`) para chrome grande, onde sobra espaco;
--   * meia celula (`caps`) para widget de uma linha so, usando o caractere teletext \149, que
--     divide a celula em duas metades verticais exatas. O botao ja gastava uma celula de
--     espacamento de cada lado, entao o relevo sai de graca, sem roubar largura do texto.
--
-- Limite que vale para tudo aqui: uma celula com caractere teletext aceita 2 cores e nenhum
-- texto. Por isso o relevo nunca invade a celula onde tem letra.
local theme = require("kernel.theme")

local draw = {}

-- Metade esquerda acesa (bits superior-esq + meio-esq + inferior-esq = 1+4+16 = 21).
draw.HALF = string.char(128 + 21)

function draw.fill(t, x, y, w, h, bg)
    if w < 1 or h < 1 then return end
    t.setBackgroundColor(bg)
    local line = string.rep(" ", w)
    for i = 0, h - 1 do
        t.setCursorPos(x, y + i)
        t.write(line)
    end
end

function draw.hline(t, x, y, w, bg) draw.fill(t, x, y, w, 1, bg) end
function draw.vline(t, x, y, h, bg) draw.fill(t, x, y, 1, h, bg) end

-- Moldura de 1 celula, sem preencher o miolo.
-- Os cantos sao um compromisso: a celula superior-direita quer a cor de cima e a da direita ao
-- mesmo tempo, e so cabe uma. O Win95 original tem o mesmo problema e resolve igual.
function draw.frame(t, x, y, w, h, topLeft, bottomRight)
    if w < 2 or h < 2 then return end
    draw.hline(t, x, y, w - 1, topLeft)                    -- topo
    draw.vline(t, x, y, h - 1, topLeft)                    -- esquerda
    draw.hline(t, x + 1, y + h - 1, w - 1, bottomRight)    -- base
    draw.vline(t, x + w - 1, y, h, bottomRight)            -- direita
end

-- raised = luz em cima/esquerda. Afundado inverte.
function draw.bevel(t, x, y, w, h, raised)
    if raised then
        draw.frame(t, x, y, w, h, theme.highlight, theme.darkShadow)
    else
        draw.frame(t, x, y, w, h, theme.shadow, theme.highlight)
    end
end

-- Relevo de meia celula nas pontas de um widget de uma linha.
-- `face` e a cor de fundo do proprio widget, para a outra metade da celula sumir nele.
function draw.caps(t, x, y, w, face, raised)
    if w < 2 then return end
    -- Meia celula aqui e' proporcionalmente muito mais grossa que o 1 pixel do Win95, entao a
    -- quina escura usa o cinza de sombra e nao o preto: com preto a borda vira uma barra.
    local left = raised and theme.highlight or theme.shadow
    local right = raised and theme.shadow or theme.highlight
    local f = colors.toBlit(face)
    t.setCursorPos(x, y)
    t.blit(draw.HALF, colors.toBlit(left), f)      -- metade esquerda acesa = quina esquerda
    t.setCursorPos(x + w - 1, y)
    t.blit(draw.HALF, f, colors.toBlit(right))     -- fundo na metade esquerda = quina direita
end

-- Moldura fina de agrupamento, no estilo do group box do Win95: uma linha gravada em volta
-- de campos que pertencem ao mesmo assunto, com o titulo cavalgando a borda de cima.
--
-- Usa o terco do MEIO da celula na horizontal e a metade na vertical, porque uma moldura de
-- celula inteira aqui pesaria tanto quanto a propria janela.
draw.RULE = string.char(128 + 4 + 8)   -- terco do meio aceso

function draw.etched(t, x, y, w, h, face, title)
    if w < 2 or h < 2 then return end
    local line = colors.toBlit(theme.shadow)
    local bg = colors.toBlit(face)
    -- bordas de cima e de baixo
    t.setCursorPos(x, y)
    t.blit(string.rep(draw.RULE, w), string.rep(line, w), string.rep(bg, w))
    t.setCursorPos(x, y + h - 1)
    t.blit(string.rep(draw.RULE, w), string.rep(line, w), string.rep(bg, w))
    -- laterais
    for i = 1, h - 2 do
        t.setCursorPos(x, y + i)
        t.blit(draw.HALF, line, bg)
        t.setCursorPos(x + w - 1, y + i)
        t.blit(draw.HALF, bg, line)
    end
    if title and title ~= "" then
        local label = " " .. title .. " "
        label = label:sub(1, math.max(0, w - 2))
        t.setCursorPos(x + 1, y)
        t.setBackgroundColor(face)
        t.setTextColor(theme.faceFg)
        t.write(label)
    end
end

-- Barra de rolagem de uma coluna: `total` itens, `visible` deles na tela, a partir de `pos`.
function draw.scrollbar(t, x, y, h, total, visible, pos)
    if total <= visible then return end
    local barH = math.max(1, math.floor(h * visible / total))
    local barY = math.floor(pos / (total - visible) * (h - barH) + 0.5)
    for i = 0, h - 1 do
        t.setCursorPos(x, y + i)
        t.setBackgroundColor((i >= barY and i < barY + barH) and theme.face or theme.shadow)
        t.write(" ")
    end
end

-- Fio em volta de uma janela ou menu, e so' onde ele encosta em algo da MESMA cor. Sobre a area
-- de trabalho nao ha fio nenhum; janela cinza em cima de janela cinza ganha o fio, porque sem
-- ele as duas viram uma mancha so'. Usa as celulas de fora, para nao roubar coluna do programa,
-- e so' as vazias: letra da janela de tras fica inteira.
local THIRD_TOP = string.char(128 + 1 + 2)          -- terco de cima aceso
local THIRD_LOW = string.char(128 + 1 + 2 + 4 + 8)  -- so' o terco de baixo e' fundo

function draw.edge(t, x, y, w, h, maxY)
    if not t.getLine then return end                -- monitor nao diz o que tem na tela
    local W, H = t.getSize()
    H = math.min(H, maxY or H)
    local line = colors.toBlit(theme.shadow)
    local r, l = x + w, x - 1
    for py = math.max(1, y), math.min(y + h - 1, H) do
        local text, _, bg = t.getLine(py)
        local c = bg:sub(r, r)
        if r > 1 and r <= W and c == bg:sub(r - 1, r - 1) and text:sub(r, r) == " " then
            t.setCursorPos(r, py)
            t.blit(draw.HALF, line, c)
        end
        c = bg:sub(l, l)
        if l >= 1 and c == bg:sub(x, x) and text:sub(l, l) == " " then
            t.setCursorPos(l, py)
            t.blit(draw.HALF, c, line)
        end
    end
    local x1, x2 = math.max(1, x), math.min(W, x + w - 1)
    local function horizontal(outer, inner, char, inverted)
        if outer < 1 or outer > H or inner < 1 or inner > H then return end
        local text, fg, bg = t.getLine(outer)
        local _, _, own = t.getLine(inner)
        local a, b, c = {}, {}, {}
        for i = x1, x2 do
            local k = bg:sub(i, i)
            local same = k == own:sub(i, i) and text:sub(i, i) == " "
            a[#a + 1] = same and char or text:sub(i, i)
            b[#b + 1] = same and (inverted and k or line) or fg:sub(i, i)
            c[#c + 1] = same and inverted and line or k
        end
        t.setCursorPos(x1, outer)
        t.blit(table.concat(a), table.concat(b), table.concat(c))
    end
    horizontal(y - 1, y, THIRD_LOW, true)
    horizontal(y + h, y + h - 1, THIRD_TOP, false)
end

-- Self-check: roda com `require("kernel.draw").demo()`.
function draw.demo()
    assert(#draw.HALF == 1, "HALF tem que ser um caractere so")
    assert(draw.HALF:byte() == 149, "HALF deveria ser 149, veio " .. draw.HALF:byte())
    local calls = {}
    local fake = {
        setBackgroundColor = function() end,
        setTextColor = function() end,
        setCursorPos = function(x, y) calls[#calls + 1] = { x, y } end,
        write = function() end,
        blit = function() end,
    }
    draw.frame(fake, 1, 1, 4, 3)
    assert(#calls > 0, "frame nao desenhou nada")
    calls = {}
    draw.frame(fake, 1, 1, 1, 1)
    assert(#calls == 0, "frame nao pode desenhar em area menor que 2x2")
    assert(draw.RULE:byte() == 140, "caractere da regua errado: " .. draw.RULE:byte())
    calls = {}
    draw.etched(fake, 1, 1, 10, 4, colors.lightGray, "Titulo")
    assert(#calls > 0, "etched nao desenhou nada")
    calls = {}
    draw.etched(fake, 1, 1, 1, 1, colors.lightGray)
    assert(#calls == 0, "etched nao pode desenhar em area menor que 2x2")
    return true
end

return draw
