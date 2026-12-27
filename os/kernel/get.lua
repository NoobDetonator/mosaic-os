-- `wget`, `pastebin` e `instalar` no Terminal do Mosaic (o boot.lua cria os apelidos).
--
-- wget e pastebin continuam sendo os da ROM. A diferenca vem depois: programa que apareceu na
-- pasta e' oferecido para o menu Programas, em vez de ficar solto na raiz. Nada muda de lugar
-- sem a pessoa responder.
local ROM = { wget = "/rom/programs/http/wget.lua", pastebin = "/rom/programs/http/pastebin.lua" }
local cmd = arg and arg[0] or "instalar"
local args = { ... }

local registry = mosaic.require("apps.registry")
if not ROM[cmd] then
    local app = registry.byId("install")
    mosaic.launchWith({ title = app.name, w = app.w, h = app.h }, app.path, table.unpack(args))
    return
end

local fsx, programs, shortcut = mosaic.lib("fsx"), mosaic.lib("programs"), mosaic.lib("shortcut")
local dir = shell.dir()

local function snapshot()
    local files, folders = {}, {}
    for _, p in ipairs(programs.loose(dir)) do files[p.name] = p end
    for _, name in ipairs(fs.list(dir)) do folders[name] = fs.isDir(fs.combine(dir, name)) or nil end
    return files, folders
end
local function ask(text)
    write(text .. " (S/n) ")
    return not read():lower():match("^%s*n")
end
local function say(color, text)
    term.setTextColor(color)
    print(text)
    term.setTextColor(colors.white)
end
-- Instala um arquivo que ja esta na mao. Devolve true se foi para o menu.
local function put(main, link)
    local plan, err = programs.prepare(main, link)
    if plan and plan.old and not plan.same
        and not ask(plan.name .. " ja esta em Programas. Trocar por este?") then return false end
    local done
    if plan then done, err = programs.install(plan) end
    if not done then printError(err) return false end
    say(colors.lime, done.name .. " esta em Programas. Aqui no Terminal: " .. done.id)
    mosaic.emit("apps_changed")
    return true
end

local function run()
    local files0, folders0 = snapshot()
    local startup0 = fsx.read("/startup.lua")
    shell.execute(ROM[cmd], table.unpack(args))

    local link = programs.parseLink(cmd .. " " .. table.concat(args, " "))
    local url = link and link.url

    -- Instalador de fora que toma o boot: sem isto o Mosaic nao voltaria no proximo reinicio.
    local startup = fsx.read("/startup.lua")
    if startup0 and startup ~= startup0 and not (startup or ""):find("/os/boot.lua", 1, true) then
        print("")
        say(colors.yellow, "Este instalador trocou o /startup.lua: o Mosaic nao vai mais abrir ao ligar.")
        if ask("Devolver o do Mosaic e guardar o outro em Programas?") then
            if not startup or put({ name = (args[2] and fs.getName(args[2]):gsub("%W.*$", "") or "outro") .. "-inicio.lua",
                data = startup }) then fsx.write("/startup.lua", startup0) end
        end
    end

    -- Dentro de /apps ja esta no lugar; dentro de /os nao e' programa de ninguem.
    local top = "/" .. dir .. "/"
    if top:match("^/apps/") then mosaic.emit("apps_changed") return end
    if top:match("^/os/") or top:match("^/rom/") then return end

    local new, folders = {}, false
    local files1, folders1 = snapshot()
    for name, p in pairs(files1) do if not files0[name] then new[#new + 1] = p end end
    for name in pairs(folders1) do folders = folders or not folders0[name] end
    if #new == 0 and not folders then return end

    print("")
    if #new == 1 and not folders then
        if ask("Colocar " .. new[1].name .. " em Programas?")
            and put({ name = new[1].name, data = fsx.readBinary(new[1].path) }, not link.run and url or nil) then
            fs.delete(new[1].path)
        end
        return
    end

    -- Varios arquivos dependem uns dos outros pelo caminho: ficam onde estao e ganham um atalho.
    print("Vieram varios arquivos. Qual deles abre o programa? (Enter = nenhum)")
    local pick = read(nil, nil, function(s) return fs.complete(s, dir) end)
    if not pick:match("%S") then return end
    local path = shell.resolveProgram(pick) or shell.resolve(pick)
    if not fs.exists(path) or fs.isDir(path) then printError("Nao achei " .. pick) return end
    local name = fs.getName(path):gsub("%.lua$", "")
    shortcut.create(registry.PROGRAMS_DIR, { name = name, path = "/" .. path })
    say(colors.lime, name .. " ganhou um atalho em Programas.")
    mosaic.emit("apps_changed")
end
run()

-- Aberto pelo Instalar, a janela fecharia antes de dar para ler o que o instalador disse.
if mosaic.holdOnError() then
    print("")
    say(colors.yellow, "Pressione qualquer tecla para fechar.")
    os.pullEvent("key")
end
