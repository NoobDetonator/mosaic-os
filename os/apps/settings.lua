-- Configuracoes do sistema.
--
-- Assuntos a esquerda, campos do assunto escolhido a direita. Antes era um formulario unico de
-- 40 linhas, e achar qualquer coisa era rolar. Cada campo tem o nome na linha de cima: assim
-- dois campos nunca ficam grudados e tudo cabe ate' numa janela de 26 colunas.
local ui = mosaic.ui
local theme = mosaic.theme

local f = ui.form()
local X = 12                    -- primeira coluna dos campos
local RESTO = -X                -- largura ate' a borda, deixando a coluna da barra de rolagem

local function save()
    settings.save()
    mosaic.notify("Configuracoes salvas")
end

-- Campo de texto grava a cada letra, entao grava calado: com aviso eram tres na tela.
local function guarda(chave, v)
    settings.set(chave, v)
    settings.save()
end

local lista = f:add(ui.list { x = 1, y = 1, w = X - 2, h = "fill", pinned = true })
local aba, y

local function assunto(id, nome)
    aba, y = id, 2
    lista.items[#lista.items + 1] = { text = " " .. nome, id = id }
end

local function poe(w, linhas)
    w.x, w.y, w.tab = X, y, aba
    y = y + (linhas or 1)
    return f:add(w)
end

local function rotulo(texto) poe(ui.label { text = texto }) end

local function dica(texto)
    y = y + 1
    return poe(ui.text { w = RESTO, h = 3, text = texto, fg = theme.mutedFg,
        focusable = false, scrollable = false }, 3)
end

-- ---------------------------------------------------------------- geral
assunto("geral", "Geral")
rotulo("Nome do PC:")
poe(ui.textbox {
    w = RESTO, text = os.getComputerLabel() or "", placeholder = "sem nome",
    onEnter = function(self)
        os.setComputerLabel(self.text ~= "" and self.text or nil)
        mosaic.notify("Nome alterado")
    end,
}, 2)
rotulo("Relogio:")
poe(ui.dropdown {
    w = 12, items = { "real", "game" },
    selected = settings.get("mosaic.clock") == "game" and 2 or 1,
    onChange = function(_, item) settings.set("mosaic.clock", item) save() mosaic.redraw() end,
}, 2)
poe(ui.checkbox {
    text = "&Wallpaper", checked = settings.get("mosaic.wallpaper") ~= nil,
    onChange = function(_, v)
        settings.set("mosaic.wallpaper", v and "/home/wallpaper.nfp" or nil)
        save()
        mosaic.emit("apps_changed")
    end,
})
dica("Enter grava o nome. O wallpaper e' o arquivo /home/wallpaper.nfp.")

-- ---------------------------------------------------------------- som
assunto("som", "Som")
local audio = mosaic.lib("audio")
poe(ui.checkbox {
    text = "&Tocar sons", checked = settings.get("mosaic.som.enabled") ~= false,
    onChange = function(self)
        settings.set("mosaic.som.enabled", self.checked)
        save()
        if self.checked then audio.sfx("abrir") end
    end,
}, 2)
rotulo("Volume:")
poe(ui.dropdown {
    w = 12, items = { "0", "1", "2", "3" },
    selected = math.floor(tonumber(settings.get("mosaic.som.volume")) or 1) + 1,
    onChange = function(_, item)
        settings.set("mosaic.som.volume", tonumber(item))
        save()
        audio.sfx("abrir")
    end,
})
-- Medido na hora de abrir: sem isto a pessoa mexe no volume e acha que quebrou alguma coisa.
if not audio.has() then dica("Nenhum alto-falante ligado neste computador.") end

-- ---------------------------------------------------------------- relay
assunto("relay", "Relay")
rotulo("Endereco:")
local relayBox = poe(ui.textbox {
    w = RESTO, text = settings.get("mosaic.relay.url") or "", placeholder = "ws://IP:8765/ws/computer",
})
rotulo("Token:")
local tokenBox = poe(ui.textbox {
    w = RESTO, text = settings.get("mosaic.relay.token") or "", placeholder = "token", mask = "*",
}, 2)
local linhaBotoes = y
poe(ui.button { text = "&Salvar", onClick = function()
    settings.set("mosaic.relay.url", relayBox.text ~= "" and relayBox.text or nil)
    settings.set("mosaic.relay.token", tokenBox.text ~= "" and tokenBox.text or nil)
    save()
    if ui.confirm("Reiniciar o computador para conectar agora?", "Relay") then mosaic.reboot() end
end })
local testar = poe(ui.button { text = "&Testar", alt = true, onClick = function()
    local url = relayBox.text
    if url == "" then ui.msgbox("Preencha o endereco do relay primeiro.", "Relay") return end
    if not http then ui.msgbox("A API http esta desativada neste servidor.", "Relay") return end
    -- DUAS perguntas, e a resposta diz qual das duas falhou. Antes so' havia o ping, que e'
    -- publico: token errado passava no teste e so' aparecia depois, como controle remoto e
    -- musica que nao funcionam sem motivo visivel.
    local httpx = mosaic.lib("httpx")
    local base = url:gsub("^ws", "http"):gsub("/ws/computer$", "")
    local linhas = {}
    local body, err = httpx.get(base .. "/api/ping")
    if not body then
        ui.msgbox("Relay nao respondeu: " .. tostring(err), "Relay")
        return
    end
    linhas[#linhas + 1] = "Conexao: ok"
    local tok = tokenBox.text
    if tok == "" then
        linhas[#linhas + 1] = "Token: nao preenchido"
    else
        local corpo, code = httpx.get(base .. "/api/deps", { Authorization = "Bearer " .. tok })
        if not corpo then linhas[#linhas + 1] = "Token: sem resposta (" .. tostring(code) .. ")"
        elseif code == 200 then
            linhas[#linhas + 1] = "Token: ok"
            -- De brinde, porque e' a duvida seguinte de quem testa: da' para tocar musica?
            local d = textutils.unserialiseJSON(corpo)
            if type(d) == "table" then
                linhas[#linhas + 1] = d.ok and "Musica: pronta"
                    or ("Musica: falta " .. table.concat(d.falta or { "?" }, " e "))
            end
        else
            linhas[#linhas + 1] = "Token: RECUSADO (" .. tostring(code) .. ")"
        end
    end
    ui.msgbox(table.concat(linhas, "\n"), "Relay")
end })
-- Ao lado do Salvar quando cabe; embaixo dele quando a janela e' estreita.
testar.onLayout = function(self, W)
    local cabe = W >= X + 17
    self.x, self.y = cabe and X + 9 or X, cabe and linhaBotoes or linhaBotoes + 1
end
dica("Liga o controle remoto, a musica e o navegador.")

-- ---------------------------------------------------------------- rede local
--
-- Sem senha um computador SO' RESPONDE CONSULTA: ele recusa qualquer comando, e a mensagem de
-- recusa nao diz onde arrumar isso. Por isso a dica daqui muda com o campo.
assunto("rede", "Rede")
poe(ui.checkbox {
    text = "&Ligada", checked = settings.get("mosaic.net.enabled") ~= false,
    onChange = function(_, v)
        settings.set("mosaic.net.enabled", v)
        save()
        if ui.confirm("A rede so' muda depois de reiniciar. Reiniciar agora?", "Rede") then
            mosaic.reboot()
        end
    end,
}, 2)
rotulo("Nome na rede:")
poe(ui.textbox {
    w = RESTO, text = settings.get("mosaic.net.name") or "", placeholder = "igual ao do PC",
    -- Nome vazio nao vira nome vazio: o netx cai no rotulo do computador, e o netd
    -- reanuncia sozinho no evento seguinte, sem precisar reiniciar.
    onChange = function(_, v) guarda("mosaic.net.name", v ~= "" and v or nil) end,
})
rotulo("Senha:")
local dicaRede
local function atualizaDicaRede(v)
    dicaRede.text = (v or "") == "" and "Sem senha, este PC so' responde consulta."
        or "Quem tiver a mesma senha pode mandar comandos."
    f.dirty = true
end
poe(ui.textbox {
    w = RESTO, mask = "*", text = settings.get("mosaic.net.password") or "",
    onChange = function(_, v)
        guarda("mosaic.net.password", v ~= "" and v or nil)
        atualizaDicaRede(v)
    end,
})
dicaRede = dica("")
atualizaDicaRede(settings.get("mosaic.net.password"))

-- ---------------------------------------------------------------- cluster
--
-- Dois computadores marcados como mestre nao se enxergam (quem bate ponto e' o no), e nada
-- avisava. A dica diz isso na tela, que e' onde a pessoa esta quando escolhe o papel.
assunto("cluster", "Cluster")
local dicaCluster
local function atualizaDicaCluster()
    dicaCluster.text = settings.get("mosaic.cluster.role") == "mestre"
        and "Mestre recolhe a frota. So' pode haver UM por rede."
        or "No bate ponto para o mestre sozinho."
    f.dirty = true
end
rotulo("Papel:")
poe(ui.dropdown {
    w = 12, items = { "no", "mestre" },
    selected = (settings.get("mosaic.cluster.role") == "mestre") and 2 or 1,
    onChange = function(_, item)
        settings.set("mosaic.cluster.role", item == "mestre" and "mestre" or nil)
        save()
        atualizaDicaCluster()
    end,
})
rotulo("Grupo:")
poe(ui.textbox {
    w = RESTO, text = settings.get("mosaic.cluster.group") or "", placeholder = "sem grupo",
    onChange = function(_, v) guarda("mosaic.cluster.group", v ~= "" and v or nil) end,
})
rotulo("Mestre (id):")
poe(ui.textbox {
    w = 12, text = tostring(settings.get("mosaic.cluster.master") or ""), placeholder = "qualquer",
    -- Vazio = transmissao, e qualquer mestre da rede recolhe. E' o padrao de proposito:
    -- assim um no funciona sem configurar nada.
    onChange = function(_, v) guarda("mosaic.cluster.master", tonumber(v)) end,
})
dicaCluster = dica("")
atualizaDicaCluster()

-- ---------------------------------------------------------------- avancado
assunto("tudo", "Avancado")
poe(ui.button { text = "&Ver todas", onClick = function()
    local W, H = term.getSize()
    local items = {}
    for _, n in ipairs(settings.getNames()) do
        if n:match("^mosaic%.") then
            items[#items + 1] = { key = n, text = n .. " = " .. ((n:find("token") or n:find("password"))
                and "********" or textutils.serialise(settings.get(n)):gsub("\n", " ")) }
        end
    end
    local idx = ui.menu(items, 2, 3, W - 4, { maxH = H - 6 })
    if idx then
        local key = items[idx].key
        local novo = ui.prompt(key .. ":", tostring(settings.get(key) or ""), "Editar opcao")
        if novo then
            if novo == "true" then settings.set(key, true)
            elseif novo == "false" then settings.set(key, false)
            elseif tonumber(novo) then settings.set(key, tonumber(novo))
            elseif novo == "" then settings.unset(key)
            else settings.set(key, novo) end
            save()
        end
    end
    f.dirty = true
end })
dica("Lista todas as opcoes do sistema e deixa editar na mao.")

lista.selected = 1
lista.onSelect = function(_, item) f:showTab(item.id) end
f:showTab("geral")
f:run()
