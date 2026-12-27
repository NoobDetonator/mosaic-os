-- Mosaic used to be in Portuguese. This carries what an older install left on the computer over to
-- the English names. It runs on every boot and only touches what still has the old name.
-- ponytail: skips a folder when both names exist, merge by hand if that ever happens.
local fsx = require("lib.fsx")
local shortcut = require("lib.shortcut")
local registry = require("apps.registry")

local migrate = {}

migrate.MOVES = {
    { "/home/programas", "/home/programs" },
    { "/home/imagens", "/home/images" },
    { "/home/documentos", "/home/documents" },
    { "/home/notas", "/home/notes" },
    { "/home/desenho.nfp", "/home/drawing.nfp" },
    { "/os/var/cluster/nos.json", "/os/var/cluster/nodes.json" },
}

local SETTINGS = {
    ["mosaic.som.enabled"] = "mosaic.sound.enabled",
    ["mosaic.som.volume"] = "mosaic.sound.volume",
}

-- Names the default shortcuts were seeded with. One the person renamed is not here, and stays.
local NAMES = {
    files = "Arquivos", netcenter = "Rede", periph = "Perifericos", taskman = "Tarefas",
    settings = "Config", help = "Ajuda", notes = "Notas", calc = "Calculadora", clock = "Relogio",
    music = "Musica", remote = "Controle remoto", install = "Instalar", pkg = "Atualizar OS",
}

-- Files that left the system: an update only writes what is in the manifest.
local GONE = {
    "lib/create.lua", "share/packs.json", "docs/01-primeiros-passos.md", "docs/02-aplicativos.md",
    "docs/03-rede-e-relay.md", "docs/04-seus-programas.md", "docs/05-arquivos-e-atalhos.md",
    "docs/06-calculadora.md", "docs/07-estado-e-limites.md", "docs/08-3d.md", "docs/09-reator.md",
    "docs/10-som-e-musica.md", "docs/11-telas-e-monitores.md", "docs/12-navegador.md",
    "docs/14-prospeccao.md",
}

function migrate.settings()
    for old, new in pairs(SETTINGS) do
        local v = settings.get(old)
        if v ~= nil then settings.set(new, v) settings.unset(old) end
    end
    if settings.get("mosaic.cluster.role") == "mestre" then settings.set("mosaic.cluster.role", "master") end
end

function migrate.files()
    for _, p in ipairs(GONE) do fs.delete("/os/" .. p) end

    local moved = {}
    for _, m in ipairs(migrate.MOVES) do
        if fs.exists(m[1]) and not fs.exists(m[2]) and pcall(fs.move, m[1], m[2]) then moved[#moved + 1] = m end
    end
    if #moved == 0 then return end

    -- A path that pointed inside a moved folder follows it.
    local function follow(path)
        for _, m in ipairs(moved) do
            local clean = "/" .. fs.combine(path, "")
            if clean == m[1] or clean:sub(1, #m[1] + 1) == m[1] .. "/" then return m[2] .. clean:sub(#m[1] + 1) end
        end
        return path
    end
    for _, dir in ipairs({ registry.DESKTOP_DIR, registry.PROGRAMS_DIR }) do
        for _, file in ipairs(fs.isDir(dir) and fs.list(dir) or {}) do
            local path = dir .. "/" .. file
            local spec = shortcut.read(path)
            if spec then
                local name, target = spec.name, spec.path
                if target then spec.path = follow(target) end
                if spec.path == registry.PROGRAMS_DIR and name == "Programas" then spec.name = "Programs" end
                local app = spec.app and name == NAMES[spec.app] and registry.byId(spec.app)
                if app then spec.name = app.name end
                -- The shown name and the file name change together; the old one goes last.
                if spec.name ~= name then
                    if shortcut.create(dir, spec) then fs.delete(path) end
                elseif spec.path ~= target then
                    shortcut.write(path, spec)
                end
            end
        end
    end
    local auto = settings.get("mosaic.autostart")
    if type(auto) == "table" then
        for i, path in ipairs(auto) do auto[i] = follow(path) end
        settings.set("mosaic.autostart", auto)
        settings.save()
    end

    -- Without this the seeding would put a second Programs shortcut on the desktop.
    local seeded = fsx.readJSON(registry.SEED_FILE, {}) or {}
    if seeded.__programas then
        seeded.__programs, seeded.__programas = true, nil
        fsx.writeJSON(registry.SEED_FILE, seeded)
    end
end

return migrate
