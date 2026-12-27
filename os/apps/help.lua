-- Ajuda: le os documentos de /os/docs.
--
-- Markdown simples: titulo (#), lista (- ou 1.), tabela e codigo entre cercas de tres crases.
-- Codigo sai como esta no arquivo: quebrado no meio, ele nao serve para copiar.
local ui = mosaic.ui
local theme = mosaic.theme
local fsx = mosaic.lib("fsx")
local draw = mosaic.require("kernel.draw")

local DIR = "/os/docs"
local f = ui.form()
local doc                       -- o arquivo aberto; nil = indice
local lines, scroll = {}, 0

local function titleOf(name)
    local first = (fsx.lines(fs.combine(DIR, name)) or {})[1] or name
    return (first:gsub("^#+%s*", ""))
end

local docs = {}
for _, name in ipairs(fs.isDir(DIR) and fs.list(DIR) or {}) do
    if name:match("%.md$") then docs[#docs + 1] = { file = name, text = " " .. titleOf(name) } end
end

local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Indice", onClick = function() f.index() end },
} })
local status = f:add(ui.status { above = bar })
local list = f:add(ui.list { x = 1, y = 1, w = "fill", fillTo = status, items = docs, activateOnClick = true,
    empty = "Nenhum guia em /os/docs. O Atualizar OS baixa de novo.",
    onActivate = function(_, item) f.open(item.file) end })

-- As linhas de um paragrafo se juntam antes de quebrar: o arquivo e' escrito em 70 colunas, e a
-- janela tem outra largura. Linha de tabela vira item: "| a | b |" -> "- a: b".
local function layoutDoc()
    lines = {}
    local w, code = list.w - 3, false
    local para, mark, heading
    local function flush()
        if not para then return end
        para = para:gsub("`", ""):gsub("%*%*", "")
        for i, l in ipairs(ui.wrap(para, w - #mark)) do
            lines[#lines + 1] = { text = (i == 1 and mark or (" "):rep(#mark)) .. l, heading = heading }
        end
        para, heading = nil, nil
    end
    local function start(text, m) flush() para, mark = text, m or "" end
    for _, raw in ipairs(fsx.lines(fs.combine(DIR, doc)) or {}) do
        local cells = raw:match("^|%s*(.-)%s*|%s*$")
        local bullet, item = raw:match("^%s*([-*])%s+(.*)")
        if not bullet then bullet, item = raw:match("^%s*(%d+%.)%s+(.*)") end
        if raw:match("^```") then
            flush()
            code = not code
        elseif code then
            lines[#lines + 1] = { text = raw, code = true }
        elseif raw:match("^#+%s") then
            start((raw:gsub("^#+%s*", "")))
            heading = true
            flush()
        elseif cells and cells:match("^[%s%-|:]+$") then
            para = nil                       -- a linha de cima era so' o cabecalho da tabela
        elseif cells then
            start((cells:gsub("%s*|%s*", ": ", 1):gsub("%s*|%s*", ", ")), "- ")
        elseif bullet then
            start(item, bullet .. " ")
        elseif not raw:match("%S") then
            flush()
            lines[#lines + 1] = { text = "" }
        elseif para then
            para = para .. " " .. raw
        else
            start(raw)
        end
    end
    flush()
end

local function scrollTo(n)
    scroll = math.max(0, math.min(n, #lines - list.h))
    local seen = math.min(100, math.floor((scroll + list.h) / math.max(1, #lines) * 100))
    status.text = " Setas e roda rolam  |  " .. seen .. "%"
    f.dirty = true
end

function f.open(name)
    doc = name
    list.visible = false
    bar.buttons[1].disabled = false
    mosaic.setTitle(nil, titleOf(name))
    layoutDoc()
    scrollTo(0)
end

function f.index()
    doc = nil
    list.visible = true
    bar.buttons[1].disabled = true
    f:setFocus(list)
    mosaic.setTitle(nil, "Ajuda")
    status.text = " " .. #docs .. " guias. Clique para ler."
    f.dirty = true
end

f.onResize = function() if doc then layoutDoc() scrollTo(scroll) end end

f.onDraw = function(_, t)
    if not doc then return end
    for i = 1, list.h do
        local l = lines[i + scroll] or { text = "" }
        t.setCursorPos(1, i)
        t.setBackgroundColor(l.code and theme.face or theme.inputBg)
        t.setTextColor(l.heading and theme.mutedFg or theme.inputFg)
        t.write(ui.pad(" " .. l.text, list.w))
    end
    draw.scrollbar(t, list.w, 1, list.h, #lines, list.h, scroll)
end

f.onEvent = function(_, ev, a)
    if not doc then return end
    local to
    if ev == "mouse_scroll" then to = scroll + a
    elseif ev == "key" then
        if a == keys.backspace then f.index() return true end
        local step = { [keys.down] = 1, [keys.up] = -1, [keys.pageDown] = list.h - 1,
            [keys.pageUp] = 1 - list.h, [keys.home] = -#lines, [keys["end"]] = #lines }
        to = step[a] and scroll + step[a]
    end
    if to then scrollTo(to) return true end
end

f.index()
f:run()
