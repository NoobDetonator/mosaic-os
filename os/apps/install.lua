-- Instalar: por link, arrastando arquivos, ou recolhendo o que ficou solto no computador.
--
-- E' o unico lugar que poe e tira programa: os da pessoa (lib/programs, em /apps) e os pacotes
-- do Mosaic (lib/update, dentro do /os). O "Atualizar OS" so' cuida do sistema.
local ui, theme = mosaic.ui, mosaic.theme
local registry = mosaic.require("apps.registry")
local programs, update = mosaic.lib("programs"), mosaic.lib("update")
local fsx, strutil, shortcut = mosaic.lib("fsx"), mosaic.lib("strutil"), mosaic.lib("shortcut")

local args = { ... }
local f = ui.form()
local box, list, status, bar

local function warn(text) ui.msgbox(tostring(text), "Instalar") f.dirty = true end
local function changed() mosaic.emit("apps_changed") end

-- ---------------------------------------------------------------- a lista
-- O que cada linha deixa fazer. `open` e `add` nunca valem juntos: Enter faz o que valer.
local CAN = {
    program = { open = true, update = true, remove = true },
    pack = { open = true, remove = true },
    offer = { add = true },
    loose = { add = true },
}

local function onSelect()
    local it = list:getSelected()
    local can = it and CAN[it.kind] or {}
    for _, b in ipairs(bar.buttons) do if b.need then b.disabled = not can[b.need] end end
    status.text = it and " " .. (it.note or "") or ""
    f.dirty = true
end

local function refresh()
    local items = {}
    local function section(title, rows)
        if #rows == 0 then return end
        items[#items + 1] = { header = true, text = " " .. title }
        for _, r in ipairs(rows) do items[#items + 1] = r end
    end
    local mine, loose, packs = {}, {}, {}
    for _, p in ipairs(programs.list()) do
        mine[#mine + 1] = { kind = "program", text = p.name, right = p.meta.version or "", program = p,
            note = p.meta.about or p.path }
    end
    for _, l in ipairs(programs.loose("/")) do
        loose[#loose + 1] = { kind = "loose", text = l.name, right = "solto", loose = l,
            note = "Fora do lugar: Adicionar leva para Programas" }
    end
    for _, p in ipairs(update.packs()) do
        local on = fs.exists("/" .. p.files[1])
        packs[#packs + 1] = { kind = on and "pack" or "offer", text = p.name, pack = p,
            right = on and "instalado" or "", note = on and "Pacote do Mosaic" or "Adicionar baixa este pacote" }
    end
    section("Seus programas", mine)
    section("Soltos no computador", loose)
    section("Pacotes do Mosaic", packs)
    local had = list.selected
    list:setItems(items, true)
    list:select(had or 2)
    onSelect()      -- a linha pode ser a mesma e o programa outro
end

-- ---------------------------------------------------------------- instalar
local function install(main, link, extras)
    local plan, err = programs.prepare(main, link, extras)
    if not plan then return warn(err) end
    if plan.same then return warn(plan.name .. " ja esta aqui, nesta mesma versao.") end
    local m, old = plan.meta, plan.old
    local text = old and ("Trocar " .. old.name .. " " .. (old.meta.version or "") .. " por ") or "Instalar "
    text = text .. plan.name .. " " .. (m.version or "") .. (m.author and " de " .. m.author or "") .. "?\n"
        .. (m.about and m.about .. "\n" or "")
        .. strutil.bytes(plan.bytes) .. (link and ", de " .. link:match("^https?://([^/]+)") or "")
    if not ui.confirm(text, "Instalar", { w = 40 }) then f.dirty = true return end
    local p, why = programs.install(plan)
    if not p then return warn(why) end
    mosaic.notify(p.name .. " esta em Programas")
    changed()
    return true
end

local function fromLink(text)
    local link, err = programs.parseLink(text)
    if not link then return warn(err) end
    local busy = ui.busy("Instalar", "Baixando...")
    local main, why = programs.download(link)
    busy.close()
    if not main then return warn(why) end
    local named, file = programs.meta(main.data).name, main.name:lower()
    -- Instalador de fora espalha os arquivos por conta propria: roda no Terminal, e o get.lua
    -- oferece o que aparecer.
    if not named and (link.run or file:match("^install") or file:match("^setup")) then
        if ui.confirm("Este link e' um instalador proprio. Rodar agora numa janela?", "Instalar") then
            mosaic.proc.runCommand("wget run " .. link.url, { title = "Instalador", holdOnError = true })
        end
        f.dirty = true
        return
    end
    if not named and not link.name then
        local name = ui.prompt("Nome do programa:", (main.name:gsub("%.lua$", "")), "Instalar")
        if not name or name == "" then f.dirty = true return end
        main.name = name .. ".lua"
    end
    if install(main, link.url) then box:setText("") end
end

local function fromDrop(files)
    local mains, sure = programs.mains(files)
    if #mains == 0 then return warn("Nenhum desses arquivos e' um programa (.lua).") end
    if not sure then
        local items = { "Cada arquivo e' um programa" }
        for _, m in ipairs(mains) do items[#items + 1] = "Um so', que abre por " .. m.name end
        local i = ui.menu(items, 2, 3, 30)
        f.dirty = true
        if not i then return end
        if i > 1 then mains = { mains[i - 1] } end
    end
    for _, m in ipairs(mains) do
        local extras = files
        if #mains > 1 then
            -- Varios programas juntos: cada um leva so' o que ele mesmo pede.
            local wants = {}
            for _, rel in ipairs(programs.meta(m.data).files) do wants[fs.getName(rel):lower()] = true end
            extras = {}
            for _, x in ipairs(files) do if wants[x.name:lower()] then extras[#extras + 1] = x end end
        end
        install(m, nil, extras)
    end
end

-- ---------------------------------------------------------------- botoes
local function open()
    local it = list:getSelected()
    if it.program then registry.open(registry.byId("user:" .. it.program.id))
    elseif registry.byId(it.pack.id) then registry.open(registry.byId(it.pack.id))
    else registry.openFolder("/" .. fs.getDir(it.pack.files[1])) end
end

local function addPack(pack)
    if not ui.confirm("Baixar " .. pack.name .. "? O sistema e' conferido junto, e se atualiza se precisar.",
        "Instalar", { w = 40 }) then return end
    local busy = ui.busy("Baixando " .. pack.name, "")
    local function step(i, n, path) busy.set(i / n, path) end
    local base = (fsx.readJSON("/os/var/installed.json", {}) or {}).base or mosaic.version.repo
    local ok, plan = pcall(update.prepare, base, { [pack.id] = true }, step)
    local done, err = false, plan
    if ok then done, err = update.apply(plan, step) end
    busy.close()
    if not done then return warn(err) end
    changed()
    local own, system = {}, false
    for _, p in ipairs(pack.files) do own["/" .. p] = true end
    for _, e in ipairs(plan.files) do system = system or not own[e.target] end
    if system and ui.confirm("O sistema tambem se atualizou. Reiniciar agora?", "Instalar") then mosaic.reboot() end
end

local function addLoose(l)
    local i = ui.menu({ "Mover para Programas", "So' criar um atalho" }, 2, 3, 24)
    if i == 1 then
        if install({ name = l.name, data = fsx.readBinary(l.path) }) then fs.delete(l.path) end
    elseif i == 2 then
        shortcut.create(registry.PROGRAMS_DIR, { name = l.name:gsub("%.lua$", ""), path = l.path })
        mosaic.notify("Atalho criado em Programas")
        changed()
    end
end

local function add()
    local it = list:getSelected()
    if it.pack then addPack(it.pack) else addLoose(it.loose) end
    refresh()
end

local function updateProgram()
    local p = list:getSelected().program
    local url = programs.linkOf(p)
    if not url then return warn(p.name .. " nao diz de onde veio. Cole o link novo la em cima.") end
    local busy = ui.busy("Atualizar", "Baixando...")
    local main, err = programs.download({ url = url, name = p.id .. ".lua" })
    busy.close()
    if not main then return warn(err) end
    install(main, url)
end

local function remove()
    local it = list:getSelected()
    if not ui.confirm("Tirar " .. it.text .. " deste computador?"
        .. (it.program and it.program.dir and " A pasta dele vai junto." or ""), "Remover") then return end
    local ok, done, err = true, nil, nil
    if it.program then done, err = programs.remove(it.program.id)
    else ok, err = pcall(update.removePack, it.pack.id) done = ok end
    if not done then warn(err) end
    changed()
    refresh()
end

-- ---------------------------------------------------------------- a janela
f:add(ui.label { x = 2, y = 1, w = -2, text = "Link do programa, ou o comando wget:" })
local go = f:add(ui.button { right = 1, y = 2, text = "&Instalar", onClick = function() fromLink(box.text) end })
box = f:add(ui.textbox { x = 2, y = 2, w = -go.w - 3, onEnter = function(_, t) fromLink(t) end })
f:add(ui.label { x = 2, y = 3, w = -2, text = "Ou arraste os arquivos para esta janela.", fg = theme.mutedFg })

bar = ui.row(f, { bottom = 0, items = {
    { text = "&Abrir", need = "open", onClick = open },
    { text = "A&dicionar", need = "add", onClick = add },
    { text = "A&tualizar", need = "update", onClick = updateProgram },
    { text = "&Remover", need = "remove", onClick = remove },
} })
status = f:add(ui.status { above = bar })
list = f:add(ui.list { x = 1, y = 4, w = "fill", fillTo = status,
    render = function(it)
        if it.header then return it.text end
        local right = it.right .. " "
        return ui.pad("  " .. it.text, list.w - #right - 1) .. right
    end,
    onSelect = onSelect,
    onActivate = function(_, it)
        if CAN[it.kind].open then open() elseif CAN[it.kind].add then add() end
    end })
f:setFocus(box)

f.onEvent = function(_, ev, a)
    if ev == "file_transfer" then
        fromDrop(programs.readDrop(a))
        return true
    elseif ev == "mosaic:apps_changed" then
        refresh()
    end
end

refresh()
f:draw()
-- Veio do Terminal (instalar <link>) ou de arquivos soltos na area de trabalho.
if #args > 0 then
    box:setText(table.concat(args, " "))
    fromLink(box.text)
elseif programs.dropped then
    local files = programs.dropped
    programs.dropped = nil
    fromDrop(files)
end
f:run()
