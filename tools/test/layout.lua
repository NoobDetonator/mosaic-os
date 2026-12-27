-- Confere o layout de todos os apps: abre cada um pelo registry, em varios tamanhos de janela,
-- e acusa widget fora da janela, texto cortado e controles um em cima do outro.
--
-- Rode por `node tools/layout.js` (ele repete isto em cada tamanho de tela).
-- Com o argumento "fotos", despeja tambem a tela de cada app em /fotos.txt.
package.path = "/os/?.lua;/os/?/init.lua;" .. package.path
local fotos = (...) == "fotos" and fs.open("/fotos.txt", "w") or nil

local theme = require("kernel.theme")
local wm = require("kernel.wm")
local proc = require("kernel.proc")
local ui = require("kernel.ui")
proc.api.ui = ui
proc.parentShell = shell
wm.init(term.current())
proc.init()
for _, d in ipairs({ "/os/var", "/apps", "/home", "/home/desktop", "/home/programas" }) do
    if not fs.exists(d) then fs.makeDir(d) end
end
local registry = require("apps.registry")
registry.seed()

local forms = {}
local formReal = ui.form
function ui.form(o)
    local f = formReal(o)
    forms[#forms + 1] = f
    return f
end

local achados, vistos = {}, 0
local function acha(app, tam, msg) achados[#achados + 1] = app .. " @" .. tam .. ": " .. msg end

local function nomeDe(w)
    local t = tostring(w.text or w.placeholder or w.label or "?"):gsub("\n", " ")
    return "'" .. t:sub(1, 24) .. "'"
end

local function confere(app, tam, f, W, H)
    local alvos = {}
    for _, w in ipairs(f.widgets) do
        if w.visible ~= false and not w.buttons and type(w.w or 1) == "number" then
            vistos = vistos + 1
            local largura = w.w or #tostring(w.text or "")
            if w.x < 1 or w.x + largura - 1 > W then
                acha(app, tam, nomeDe(w) .. " sai da janela (x=" .. w.x .. " w=" .. largura .. " em " .. W .. ")")
            end
            -- Abaixo de 35 colunas o ".." do ui.pad e' o combinado; acima, texto tem de caber.
            if W >= 35 and w.h == 1 and w.w and not w.focusable and type(w.text) == "string"
                and #(w.text:gsub("%s+$", "")) > w.w then
                acha(app, tam, nomeDe(w) .. " cortado (" .. #w.text .. " letras em " .. w.w .. ")")
            end
            if w.pinned and w.y > H then acha(app, tam, nomeDe(w) .. " preso fora da janela") end
            if w.focusable then alvos[#alvos + 1] = w end
        end
    end
    for i = 1, #alvos do
        for j = i + 1, #alvos do
            local a, b = alvos[i], alvos[j]
            if ((a.pinned or false) == (b.pinned or false) or f:contentHeight() <= H)
                and a.x < b.x + (b.w or 1) and b.x < a.x + (a.w or 1)
                and a.y < b.y + (b.h or 1) and b.y < a.y + (a.h or 1) then
                acha(app, tam, nomeDe(a) .. " em cima de " .. nomeDe(b))
            end
        end
    end
end

local function passos(n)
    for _ = 1, n do os.queueEvent("layout_tick") proc.step() end
end

for _, app in ipairs(registry.all()) do
    if app.path and app.path:match("^/os/apps/") then
        for _, modo in ipairs({ "normal", "cheia", "pequena" }) do
            forms = {}
            local id = registry.open(app)
            local p = proc.get(id)
            passos(3)
            if p and not p.dead then
                if modo == "cheia" and not p.maximized then
                    wm.toggleMax(p)
                elseif modo == "pequena" and not wm.tiny then
                    p.maximized = false
                    p.w, p.h = 26, 10
                    wm.apply(p)
                end
                proc.resume(p, "term_resize")
                passos(2)
            end
            local tam = p and (p.w .. "x" .. p.h) or "?"
            if not p or p.dead then
                acha(app.id, modo, "morreu ao abrir")
            else
                for _, f in ipairs(forms) do
                    if not f.term then
                        -- App com abas: confere uma por uma, senao so' a primeira era medida.
                        local abas = {}
                        for _, w in ipairs(f.widgets) do
                            if w.tab and not abas[w.tab] then
                                abas[w.tab] = true
                                abas[#abas + 1] = w.tab
                            end
                        end
                        if #abas == 0 then confere(app.id, tam, f, p.w, p.h) end
                        -- O layout mede o terminal atual, e aqui fora ele e' a tela inteira.
                        local tela = term.redirect(p.term)
                        for _, a in ipairs(abas) do
                            f:showTab(a)
                            confere(app.id .. "/" .. a, tam, f, p.w, p.h)
                        end
                        term.redirect(tela)
                    end
                end
                if fotos then
                    fotos.write("=== " .. app.id .. " " .. modo .. " " .. tam .. "\n" .. wm.screenshotText() .. "\n")
                end
                proc.kill(p)
            end
            -- O proc_exit fica na fila; escoa antes do proximo para nao cair no app seguinte.
            passos(1)
        end
    end
end

if fotos then fotos.close() end
local out = fs.open("/layout.txt", "w")
for _, a in ipairs(achados) do out.write(a .. "\n") end
out.write(string.format("Layout %dx%d: %d widgets, %d problemas\n", wm.W, wm.H, vistos, #achados))
out.close()
os.shutdown()
