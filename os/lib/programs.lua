-- Programas de quem usa o computador: ler, instalar, atualizar e remover.
--
-- Moram em /apps, FORA do /os: atualizar ou reinstalar o sistema nao encosta neles. Um programa
-- e' um arquivo (/apps/x.lua) ou, quando traz mais coisa junto, uma pasta (/apps/x/x.lua + resto).
--
-- Quem ele e' vem escrito no comeco do proprio arquivo, em comentarios. Tudo e' opcional:
--
--   -- @name    Fazenda                        nome no menu e na janela
--   -- @version 1.2
--   -- @author  Fulano
--   -- @about   Liga e desliga as plantacoes
--   -- @window  40x14                          tamanho da janela
--   -- @icon    fazenda.nfp                    arquivo 12x12 do programa, ou o nome de um do sistema
--   -- @files   fazenda.nfp, lib/rega.lua      o que mais baixar, a partir da pasta do link
--   -- @link    https://.../fazenda.lua        de onde atualizar
--
-- Falha esperada (link errado, disco cheio) volta como `nil, motivo`; nada aqui levanta erro.
local fsx = require("lib.fsx")
local httpx = require("lib.httpx")
local icons = require("lib.icons")

local programs = {}
programs.DIR = "/apps"
programs.LINKS = "/apps/links.json"      -- { [id] = link }: de onde cada um foi instalado

-- Arquivos da raiz que sao do computador, nao programas soltos.
local SYSTEM = { ["startup"] = true, ["startup.lua"] = true, ["startup.old.lua"] = true, ["install.lua"] = true }

-- ---------------------------------------------------------------- cabecalho
function programs.meta(source)
    local meta = { files = {} }
    for line in (source .. "\n"):gmatch("(.-)\r?\n") do
        if line:match("%S") and not line:match("^%s*%-%-") then break end
        local key, value = line:match("^%s*%-%-+%s*@(%a+)%s+(.-)%s*$")
        if key == "files" then
            for f in value:gmatch("[^,%s]+") do meta.files[#meta.files + 1] = f end
        elseif key == "window" then
            local w, h = value:match("^(%d+)%s*x%s*(%d+)$")
            meta.w, meta.h = tonumber(w), tonumber(h)
        elseif key then
            meta[key] = value
        end
    end
    return meta
end

local function slug(s)
    return (tostring(s):lower():gsub("[^%w_%-]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

local function baseName(name) return (fs.getName(name):gsub("%.[lL][uU][aA]$", "")) end

-- ---------------------------------------------------------------- o que esta instalado
-- O registry pergunta a lista a cada icone que abre: o cabecalho so' e' relido se o arquivo mudou.
local seen = {}
local function metaOf(path)
    local a = fs.attributes(path)
    local stamp = tostring(a.size) .. ":" .. tostring(a.modified or a.modification)
    if not seen[path] or seen[path].stamp ~= stamp then
        seen[path] = { stamp = stamp, meta = programs.meta(fsx.read(path) or "") }
    end
    return seen[path].meta
end

function programs.find(id)
    local path, dir = programs.DIR .. "/" .. id .. ".lua", nil
    if not fs.exists(path) or fs.isDir(path) then
        dir = programs.DIR .. "/" .. id
        path = dir .. "/" .. id .. ".lua"
        if not fs.exists(path) then return nil end
    end
    local meta = metaOf(path)
    local image = meta.icon or id
    if image:match("%.nfp$") then image = (dir or programs.DIR) .. "/" .. image end
    return { id = id, name = meta.name or id, path = path, dir = dir, meta = meta, image = image }
end

function programs.list()
    local out, had = {}, {}
    if not fs.isDir(programs.DIR) then return out end
    for _, f in ipairs(fs.list(programs.DIR)) do
        local id = f:match("^(.+)%.lua$") or f
        local p = not had[id] and programs.find(id)
        if p then had[id] = true out[#out + 1] = p end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

-- De onde este programa se atualiza: o link que a pessoa usou ganha do que o autor escreveu.
function programs.linkOf(p)
    return (fsx.readJSON(programs.LINKS, {}) or {})[p.id] or p.meta.link
end

-- ---------------------------------------------------------------- link colado
-- Aceita o link puro ou o comando inteiro que o autor publicou ("wget run https://...").
-- Devolve { url, name, run }: `run` quer dizer que o comando executa em vez de guardar.
function programs.parseLink(text)
    local words = {}
    for word in tostring(text or ""):gmatch("%S+") do
        words[#words + 1] = (word:gsub("^[\"']", ""):gsub("[\"']$", ""))
    end
    local cmd, at, run = words[1], 1, false
    if cmd == "wget" or cmd == "pastebin" or cmd == "instalar" then
        at = 2
        if words[2] == "run" then at, run = 3, true
        elseif cmd == "pastebin" and words[2] == "get" then at = 3 end
    end
    local url = words[at]
    if not url then return nil, "Cole o link do programa primeiro." end
    if cmd == "pastebin" and not url:find("/", 1, true) then url = "https://pastebin.com/raw/" .. url end
    if not url:find("://", 1, true) and url:match("^[%w%-]+%.[%w%-%.]+/") then url = "https://" .. url end
    if not url:match("^https?://[^/]+/.") then return nil, "Isso nao parece um link: " .. url end
    -- Pagina de site vira o endereco do arquivo: e' o link que a pessoa copia do navegador.
    url = url:gsub("^https?://pastebin%.com/(%w+)$", "https://pastebin.com/raw/%1")
        :gsub("^https?://github%.com/([^/]+/[^/]+)/blob/", "https://raw.githubusercontent.com/%1/")
        :gsub("^(https?://gist%.github%.com/[^/]+/%w+)$", "%1/raw")
    return { url = url, name = not run and words[at + 1] or nil, run = run }
end

local function fetch(url)
    local body, code = httpx.get(url, nil, true)
    if not body then return nil, "Nao baixou (" .. tostring(code) .. "): " .. url end
    return body
end

-- Baixa o arquivo principal. Devolve { name, data }.
function programs.download(link)
    local data, err = fetch(link.url)
    if not data then return nil, err end
    return { name = link.name or link.url:gsub("[?#].*$", ""):match("([^/]+)/*$"), data = data }
end

-- ---------------------------------------------------------------- arquivos soltos e arrastados
-- Dos arquivos que chegaram juntos, quais abrem um programa. Mais de um sem @name e' ambiguo:
-- podem ser varios programas ou um so' com bibliotecas, e quem sabe e' a pessoa (`sure` = false).
function programs.mains(files)
    local named, lua = {}, {}
    for _, f in ipairs(files) do
        if f.name:lower():match("%.lua$") or not f.name:find(".", 1, true) then
            lua[#lua + 1] = f
            if programs.meta(f.data).name then named[#named + 1] = f end
        end
    end
    if #named > 0 then return named, true end
    return lua, #lua <= 1
end

-- Le os arquivos de um evento file_transfer (CC:T 1.101+).
function programs.readDrop(transfer)
    local out = {}
    for _, f in ipairs(transfer.getFiles()) do
        out[#out + 1] = { name = f.getName(), data = f.readAll() or "" }
        f.close()
    end
    return out
end

-- Programas largados numa pasta (a raiz, quase sempre) por wget, pastebin ou edit.
function programs.loose(dir)
    local out = {}
    for _, name in ipairs(fs.list(dir or "/")) do
        local path = "/" .. fs.combine(dir or "/", name)
        if not SYSTEM[name:lower()] and (name:lower():match("%.lua$") or not name:find(".", 1, true))
            and not fs.isDir(path) then
            local data = fsx.readBinary(path) or ""
            if data:match("%S") and load(data, "=" .. name, "t", {}) then
                out[#out + 1] = { name = name, path = path }
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------- instalar
-- Confere tudo ANTES de gravar: o arquivo e' Lua, os extras existem, cabe no disco.
--   main   = { name, data }          link = de onde veio, ou nil
--   extras = lista de { name, data } que chegaram junto (arrastar); todos entram no programa
-- Devolve um plano para o programs.install, ou nil e o motivo.
function programs.prepare(main, link, extras)
    if main.data:match("^%s*<[!%a]") then
        return nil, "Esse link abre uma pagina, nao o arquivo. No GitHub, use o botao Raw."
    end
    local fn, err = load(main.data, "=" .. main.name, "t", {})
    if not fn then return nil, "Nao e um programa Lua: " .. tostring(err) end
    local meta = programs.meta(main.data)
    local id = slug(meta.name or baseName(main.name))
    if id == "" then id = "programa" end
    local plan = { id = id, name = meta.name or id, meta = meta, link = link, files = {},
        old = programs.find(id), bytes = 0 }

    local names, came = {}, {}
    for _, rel in ipairs(meta.files) do names[#names + 1] = rel names[fs.getName(rel):lower()] = true end
    for _, f in ipairs(extras or {}) do
        local n = fs.getName(f.name)
        came[n:lower()] = f.data
        if f.name ~= main.name and not names[n:lower()] then names[#names + 1] = n end
    end

    if #names == 0 then
        plan.files[1] = { path = programs.DIR .. "/" .. id .. ".lua", data = main.data }
    else
        plan.dir = programs.DIR .. "/" .. id
        plan.files[1] = { path = plan.dir .. "/" .. id .. ".lua", data = main.data }
        local base = (link or meta.link or ""):gsub("[?#].*$", ""):match("^(https?://.+/)[^/]*$")
        for _, rel in ipairs(names) do
            -- O nome vem de fora: so' caminho simples, dentro da pasta do programa.
            if not rel:match("^[%w%._%-/]+$") or fs.combine(rel, "") ~= rel or rel:find("..", 1, true) then
                return nil, "Nome de arquivo invalido: " .. rel .. ". Use so letras, numeros, ponto e traco."
            end
            local data = came[fs.getName(rel):lower()]
            if not data and not base then return nil, "Falta o arquivo " .. rel .. ". Arraste todos juntos." end
            if not data then
                data, err = fetch(base .. rel)
                if not data then return nil, err end
            end
            plan.files[#plan.files + 1] = { path = plan.dir .. "/" .. rel, data = data }
        end
    end

    plan.same = plan.old ~= nil
    for _, f in ipairs(plan.files) do
        plan.bytes = plan.bytes + math.max(500, #f.data)
        plan.same = plan.same and fs.exists(f.path) and fsx.readBinary(f.path) == f.data
    end
    return plan
end

local function writeBinary(path, data)
    fs.makeDir(fs.getDir(path))
    local h, err = fs.open(path, "wb")
    if not h then error(err or path, 0) end
    local ok, why = pcall(h.write, data)
    pcall(h.close)
    if not ok then error(why, 0) end
end

local function setLink(id, link)
    local links = fsx.readJSON(programs.LINKS, {}) or {}
    links[id] = link
    fsx.writeJSON(programs.LINKS, links)
end

-- Grava o plano. Os arquivos novos vao primeiro para uma pasta ao lado: disco cheio aparece ali,
-- com a versao antiga ainda inteira. O que o programa gravou na pasta dele fica onde esta.
function programs.install(plan)
    if fs.getFreeSpace("/") < plan.bytes + 1500 then
        return nil, string.format("Disco cheio: precisa de %d KB livres.", math.ceil((plan.bytes + 1500) / 1024))
    end
    local new = programs.DIR .. "/.new"
    local ok, err = pcall(function()
        fs.delete(new)
        for i, f in ipairs(plan.files) do writeBinary(new .. "/" .. i, f.data) end
        local keep = {}
        for i, f in ipairs(plan.files) do
            keep[f.path] = true
            fs.makeDir(fs.getDir(f.path))
            if fs.exists(f.path) then fs.delete(f.path) end
            fs.move(new .. "/" .. i, f.path)
        end
        local old = plan.old
        if old then
            -- Arquivo que a versao antiga trazia e a nova nao traz mais.
            if not keep[old.path] then fs.delete(old.path) end
            for _, rel in ipairs(old.dir and old.meta.files or {}) do
                local path = old.dir .. "/" .. rel
                if not keep[path] and fs.exists(path) then fs.delete(path) end
            end
        end
        setLink(plan.id, plan.link)
    end)
    pcall(fs.delete, new)
    icons.clearCache()
    if not ok then return nil, tostring(err) end
    return programs.find(plan.id)
end

-- Tira o programa e a pasta dele. O atalho sai sozinho, no registry.seed().
function programs.remove(id)
    local p = programs.find(id)
    if not p then return nil, "Esse programa nao esta aqui." end
    local ok, err = pcall(fs.delete, p.dir or p.path)
    if not ok then return nil, tostring(err) end
    setLink(id, nil)
    icons.clearCache()
    return true
end

-- Ponto de partida do "Novo programa": uma janela que ja abre, para trocar o miolo.
programs.TEMPLATE = [==[
-- @name %s
-- @version 1.0
-- @about O que ele faz, em uma linha
-- @window 36x10

local ui = mosaic.ui
local f = ui.form()

-- De baixo para cima: cada ancora so enxerga o que ja foi adicionado.
local bar = ui.row(f, { bottom = 0, items = {
    { text = "&Contar", onClick = function() f.count() end },
    { text = "&Fechar", alt = true, onClick = function() f:stop() end },
} })
local status = f:add(ui.status { above = bar, text = " Pronto." })
f:add(ui.label { x = 2, y = 2, text = "Seu programa comeca aqui." })

local n = 0
function f.count()
    n = n + 1
    status.text = " Cliques: " .. n
    f.dirty = true
end

f:run()
]==]

-- Cria o programa a partir do modelo. Devolve o caminho; se ja existe, so' o caminho.
function programs.create(name)
    local id = slug(name)
    if id == "" then return nil, "Escolha um nome com letras." end
    local p = programs.find(id)
    if p then return p.path end
    local path = programs.DIR .. "/" .. id .. ".lua"
    local ok, err = fsx.write(path, (programs.TEMPLATE:gsub("%%s", function() return name end)))
    if not ok then return nil, err end
    return path
end

function programs.demo()
    local m = programs.meta("-- @name Fazenda Nova\n--@version 1.2\n-- @window 40x14\n-- @files a.nfp, lib/b.lua\n\nlocal x\n-- @name Outro\n")
    assert(m.name == "Fazenda Nova" and m.version == "1.2" and m.w == 40 and m.h == 14, "cabecalho lido errado")
    assert(#m.files == 2 and m.files[2] == "lib/b.lua", "@files lido errado")
    assert(programs.meta("print(1)\n-- @name X").name == nil, "cabecalho so' vale antes do codigo")
    assert(slug("Fazenda Nova!") == "fazenda-nova", "id errado: " .. slug("Fazenda Nova!"))

    local function url(s) local l = programs.parseLink(s) return l and l.url end
    assert(url("wget https://x.com/a.lua b") == "https://x.com/a.lua", "comando wget")
    assert(programs.parseLink("wget https://x.com/a.lua b").name == "b", "nome dado no wget")
    assert(programs.parseLink("wget run https://x.com/i.lua").run, "wget run executa")
    assert(url("pastebin get AbC123 foo") == "https://pastebin.com/raw/AbC123", "codigo do pastebin")
    assert(url("https://pastebin.com/AbC123") == "https://pastebin.com/raw/AbC123", "pagina do pastebin")
    assert(url("https://github.com/u/r/blob/main/d/a.lua")
        == "https://raw.githubusercontent.com/u/r/main/d/a.lua", "pagina do GitHub")
    assert(not url("") and not url("oi tudo bem"), "texto qualquer nao e' link")
    return true
end

return programs
