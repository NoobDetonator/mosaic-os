-- @name    Afazeres
-- @version 1.0
-- @author  Mosaic OS
-- @about   Lista do que falta fazer
-- @window  40x14
-- @icon    afazeres.nfp
-- @files   afazeres.nfp
-- @link    https://raw.githubusercontent.com/NoobDetonator/mosaic-os/master/examples/afazeres/afazeres.lua

-- Programa de exemplo do guia "Criar programas" (os/docs/04-seus-programas.md).
-- Copie a pasta, troque o cabecalho e o miolo, e publique no seu repositorio.
local ui = mosaic.ui
local fsx = mosaic.lib("fsx")

-- Dado de quem usa mora em /home: sobrevive a atualizar e ate a remover o programa.
local FILE = "/home/afazeres.json"
local items = fsx.readJSON(FILE, {})

local f = ui.form()
local list, status, bar

local function refresh()
    local open = 0
    for _, it in ipairs(items) do if not it.done then open = open + 1 end end
    list:setItems(items, list.selected ~= nil)
    status.text = string.format(" %d de %d por fazer", open, #items)
    -- Botao que nao tem em que agir fica apagado, em vez de clicar e nao acontecer nada.
    for i = 2, 3 do bar.buttons[i].disabled = #items == 0 end
    f.dirty = true
end

local function save()
    local ok, err = fsx.writeJSON(FILE, items)
    if not ok then ui.msgbox("Nao gravou: " .. tostring(err), "Afazeres") end
    refresh()
end

local function add()
    local text = ui.prompt("O que falta fazer?", "", "Novo")
    if text and text:match("%S") then
        items[#items + 1] = { text = text, done = false }
        save()
    end
end

local function toggle()
    local it = list:getSelected()
    if it then it.done = not it.done save() end
end

local function remove()
    local it = list:getSelected()
    if it and ui.confirm("Apagar \"" .. it.text .. "\"?", "Afazeres") then
        table.remove(items, list.selected)
        save()
    end
end

-- De baixo para cima: botoes, rodape, e a lista com o que sobrar.
bar = ui.row(f, { bottom = 0, items = {
    { text = "&Novo", onClick = add },
    { text = "&Feito", onClick = toggle },
    { text = "&Apagar", onClick = remove },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 1, w = "fill", fillTo = status,
    empty = "Nada por fazer. Novo anota a primeira coisa.",
    render = function(it) return (it.done and " [x] " or " [ ] ") .. it.text end,
    onActivate = toggle })

f.onEvent = function(_, ev, key)
    if ev == "key" and key == keys.delete then remove() return true end
end

refresh()
f:run()
