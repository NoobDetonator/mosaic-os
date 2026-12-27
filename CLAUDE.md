# Mosaic OS — regras para IAs e desenvolvedores

Sistema operacional com janelas para **CC:Tweaked** rodando em **Minecraft 1.16.5 (All The Mods 6)**.
Isso significa CC:Tweaked ~1.95–1.101 e **Lua 5.1 (Cobalt)**. Advanced Peripherals 0.7.x (nomes camelCase).

## Regras de código (obrigatórias)

- **Lua 5.1 estrito.** Proibido: `goto`, `//`, `& | ~ << >>`, `_ENV`, `utf8.*`, `string.pack/unpack`, `table.move`,
  `coroutine.isyieldable`, escapes `\u{}`, `%g` em format, `math.tointeger/type/ult`. Bitwise: use `bit32`.
- `load(code, "=name", "t", env)` **sempre com env explícito** (pré-1.109 o `load` usa o env do chamador).
- **APIs do CC:T proibidas** (mais novas que 1.101):
  - Campo `timeout` em `http.get/post/request{...}` (1.105) e a **forma tabela do `http.websocket`/
    `websocketAsync`** (1.105) → use argumentos posicionais em tudo. (A forma tabela do `get`/`post`/
    `request` em si é de 1.80pr1.6 e seria permitida; posicional em tudo é mais fácil de conferir.)
  - `textutils.serialiseJSON(t, {opts})` (1.106+) → use `serialiseJSON(t)`; `textutils.serialise(t, {compact=})` (1.97).
  - `fs.open(p, "r+")`/`"w+"` (1.109); `fs.find` com `?` (1.106); `fs.combine` com mais de 2 args; `fs.attributes().isReadOnly`.
  - `colors.fromBlit` (1.106) → `2 ^ tonumber(c, 16)`. `cc.expect.range` (1.96). `parallel.*` com arg `spawn` (1.120).
  - Hashbang em programas (1.103). Evento `file_transfer` (1.101) só opcional.
  - `Websocket.getResponseHeaders` (1.117); 2º retorno de `Websocket.receive` (1.117).
- Advanced Peripherals 0.7 (1.16.5): `peripheral.find("chatBox")`, `"playerDetector"`, `"environmentDetector"`,
  `"energyDetector"`, `"meBridge"`, `"rsBridge"`, `"inventoryManager"`, `"redstoneIntegrator"`, `"blockReader"`,
  `"geoScanner"`, `"NBTStorage"`, `"colonyIntegrator"`, `"arController"`. **Nunca** snake_case (`chat_box`).
- Nada de dependências externas (Basalt, Pine3D). `ui.lua` é o toolkit da casa.
- **Escreva arquivo Lua com a ferramenta Write, nunca com `cat <<EOF`.** O heredoc do bash come a
  barra invertida: já aconteceu três vezes — `"[/\:*?]"` virou o escape inválido `\:`, e um `\n`
  dentro de string virou quebra de linha de verdade. E o **`tools/lint.js` não pega escape inválido
  de string**: o `luaparse` aceita, e o erro só aparece no CraftOS-PC. Vale melhorar o lint um dia.
- Nomes de código em **inglês**; textos de interface e docs em **PT-BR**.
- Cada módulo é `require`-ável (`return M`). Apps em `os/apps/*.lua` exportam `main(...)` **ou** são scripts comuns.
- Processos são coroutines cooperativas: **todo loop precisa fazer yield** (`os.pullEvent`, `sleep`) senão o computador trava (CC aborta em ~7 s).

## Arquitetura (resumo)

```
startup.lua        -> pcall(shell.run, "/os/boot.lua"); fallback p/ shell da ROM
os/boot.lua        -> settings, package.path, wm.init(term.current()), proc.init, spawn desktop + daemons, proc.run()
os/kernel/proc.lua -> scheduler: spawn/launch/resume/kill/terminate/setFocus/raise/list/step/run; multishell-compat
os/kernel/wm.lua   -> canvas offscreen (window.create(root,1,1,W,H,false)), z-order, hitTest, drag/resize, taskbar, screenshot
os/kernel/ui.lua   -> widgets (form/label/button/textbox/list/checkbox/dropdown/progress) + msgbox/confirm/prompt modais
os/kernel/theme.lua-> cores nomeadas; um tema só, de propósito (não há `theme.load` nem opção de tema)
os/lib/*           -> audio (alto-falante, sons, DFPWM), chart, clip, cluster (papel/grupo/tabela de nos),
                      expr, fileops, fsx, geo + geo3d (Geo Scanner), hal (periféricos), httpx,
                      icons (.nfp 12x12), log, mcmath, mesh + three + shade (3D), netx (rednet + assinatura),
                      pixel (teletext 2x3), plot, powah, props, shortcut (.lnk), strutil,
                      programs (programas da pessoa em /apps: cabecalho, link, arrastar, atualizar),
                      turtlex (turtle), update (sha1 + instalacao transacional), vector
os/net/*           -> relay.lua (websocket p/ relay Node), netd.lua (rednet + cluster), musicd.lua (fila de musica)
os/share/packs.json-> programas que se instalam a parte (reactor, geo, turtle, browser, extras)
os/docs/*          -> manual em PT-BR lido pelo app Ajuda (entra no manifest)
os/kernel/get.lua  -> por tras dos aliases wget/pastebin/instalar do Terminal: oferece por em Programas
os/apps/*          -> install (link, arrastar, soltos e pacotes), desktop, folder, launcher, registry, files, editor, netcenter, periph, taskman, settings,
                      help, notes, calc, clock, remote, reactor, pkg, mirror, music, browser, cluster, turtle, geo
examples/          -> programa completo para copiar, citado pelos guias 04 e 04b
relay/             -> relay.js (WS + HTTP API + dashboard), gateway.js (web), musica.js (yt-dlp+ffmpeg),
                      webdoc.js (HTML -> blocos), mcp.js (tools p/ Claude Code)
docs/              -> documentacao de desenvolvedor, em INGLES (architecture, testing, cluster, 3d-performance)
```

**Idioma:** código e comentários em PT-BR, identificadores em inglês. `os/docs/` (o manual do app
Ajuda) em PT-BR, porque é produto. `README.md`, `relay/README.md` e `docs/*.md` em **inglês**, porque
são a cara do repositório. Este arquivo fica em PT-BR: ele cita mensagem de erro e comentário do
código, que continuam em português.

Fatos do kernel que não são óbvios:
- `Window.redraw()`/`restoreCursor()` não fazem nada em janela invisível → as janelas dos apps são copiadas
  para o canvas com `setVisible(true); setVisible(false)`.
- **O canvas NÃO vai para a tela por `setVisible`.** A API `window` fotografa a paleta do pai quando é criada
  e a reempurra a cada `redraw()`; usar `setVisible` no canvas seria 16 `setPaletteColour` por quadro,
  desfazendo a paleta do Win95. `wm.render` compara cada linha com `wm.last` e só faz `root.blit` no que mudou.
  Quem mexer em `wm.resize` tem que limpar `wm.last`, senão sobram linhas velhas na tela.
- A paleta (`kernel/palette.lua`) é aplicada em `root` **antes** de `wm.init`, pelo mesmo motivo.
  **O emulador em JS não reproduz nada disso** — valide com `node tools/craftos.js`.
- Root do WM é `term.current()` capturado no boot (não `term.native()`, pois o startup roda dentro do multishell da ROM).
- `term.redirect` é global: `proc.resume` faz `prev = term.redirect(p.term) ... p.term = term.redirect(prev)`.
- **O X fecha de uma vez** (`proc.terminate`): manda `terminate`, dá ao programa aquele único resume para
  se arrumar, e mata. Sem o `kill`, o shell da ROM engolia o evento, escrevia "Terminated" e a janela
  ficava. "Terminated" num fechamento pedido não é crash e não abre janela de erro.
- **Quadro novo só quando algum programa escreveu na janela dele** (`watchDraws` no `proc.lua`). Quem
  mudar a tela por outro caminho (título, foco, aviso, `p.minimized`) tem que marcar `dirty`. Medido no
  emulador, parado por 120 s: eram 264 quadros, agora é nenhum.
- **Janela nova: 70% da tela, com piso de 46x14**, no primeiro degrau da cascata que nenhuma janela aberta
  esteja usando. Botão da barra de tarefas fica na ordem de abertura e nunca muda de lugar; o que não
  couber vira `+N`, que abre o Tarefas.
- `terminate` ignora filtros de evento; vai só para o processo focado. `os.queueEvent` descarta funções → só ids.
- Programas externos rodam via `os.run(env, "/rom/programs/shell.lua", cmd, ...)`; o env recebe um `multishell` compatível
  para `shell.openTab`/`fg`/`bg` abrirem janelas.
- O app "Terminal" não é um arquivo: é a entrada `action = "shell"` do `apps/registry.lua`, que abre o shell da ROM numa janela.
- `ui.form` rola sozinho: `Form:draw` desloca `w.y` durante o desenho e devolve, e `Form:handle` soma `self.scroll` ao y do mouse.
  Nenhum widget sabe que existe scroll. Só `list` e `text` (com `scrollable = true`) consomem `mouse_scroll`; o resto deixa o form rolar.
- **Toda tela tem a mesma forma**: fila de botões na última linha (`ui.row`), rodapé `ui.status { above = barra }`,
  conteúdo no resto, e `empty = "..."` na lista. O título já está na barra da janela: não repita dentro.
  Quem mudar o padrão muda o guia `os/docs/04b-interface.md` junto.
- **Diálogo roda o próprio laço dentro da corrotina do app**, então `ui.dialog` guarda os `timer` que chegam e os
  devolve ao fechar. Antes disso o Relógio e o Tarefas congelavam depois de qualquer pergunta.
- **O foco inicial vai para o conteúdo**, não para o primeiro botão, mesmo com a fila entrando antes no form.
- **Programa da pessoa mora em `/apps`, nunca em `/os`**: é isso que faz a atualização não perder nada. Quem lê,
  instala e remove é só o `lib/programs`; a origem fica em `/apps/links.json`. O cabeçalho (`-- @name` etc.) é o
  formato de pacote inteiro — não crie outro arquivo de manifesto.
- **Bloco ```lua dos guias 04 e 04b é testado**: compila, cabe em 48 colunas (a largura da Ajuda) e, se tem
  `f:run()`, abre de verdade. Exemplo novo entra lá sem mexer no teste.
- Widget com `pinned = true` não rola nem conta na altura rolável: é como se faz barra de abas/rodapé fixo (ver `apps/reactor.lua`).
- **A área de trabalho é a pasta `/home/desktop`**, não uma grade vinda do `registry`. Quem desenha é o
  widget `ui.iconview` (grade, seleção, teclado, rolagem por linha, `onActivate`/`onContext`/`onEmpty`), o
  mesmo das janelas de pasta (`apps/folder.lua`). As ações e os dois menus de contexto vivem em `lib/fileops`:
  app nenhum deve ter a própria cópia — o `files.lua` tinha, e ela divergiu antes de ser removida.
- **Janela não tem sombra.** `draw.edge` põe um fio só onde a janela encosta em outra da **mesma cor**, e só
  em célula vazia: a primeira versão apagava o "x" da janela de trás.
- **O `y` de um widget é do conteúdo do form, não da tela.** Quem abre menu ou diálogo a partir de um widget
  desconta `form.scroll` (menos se for `pinned`), como o `Dropdown:open`. Sem isso a lista do Config abria no pé da tela.
- **Aviso e erro são fundo colorido (`toastBg`, `errorBg`), nunca letra colorida**: laranja, lima ou vermelho
  escritos sobre a face cinza não se leem.
- **Aba se troca com `Form:showTab(nome)`** e `tab = "nome"` no widget. O `tools/layout.js` passa por todas as abas.
- **Ícone abre com clique DUPLO**, simples só seleciona. Sem isso não dá para escolher um ícone para renomear
  ou apagar sem abrir o programa junto.
- **Atalho é `.lnk`**: uma tabela Lua serializada (`fsx.readTable`/`writeTable`) com `app` (id do registry),
  ou `path` (+ `args` opcional), mais `name` e `icon`. Quem resolve é `lib/shortcut`; quem decide o que abre
  o quê é `registry.assoc` + `registry.openFile` — nunca um `if/elseif` dentro de um app.
- **`registry.seed()` tem memória** (`/os/var/seeded.json`): atalho que o usuário apagou não volta no próximo
  update. `registry.reseed()` esquece essa memória e só deve ser chamado quando a pasta inteira sumiu.
- **`fs.isReadOnly` não serve de guarda.** Medido no CraftOS-PC 2.8.3: responde `true` para **qualquer subpasta**
  e `false` só na raiz, mesmo onde `fs.move` funciona. Cheque `/rom` (garantido em toda implementação) e deixe
  o resto falhar dentro de `pcall`.
- **O relógio do emulador em JS só anda quando um timer dispara.** Dois cliques separados por `proc.step()`
  ficam a um segundo um do outro e nunca contam como duplo — use `40,4d` no `tools/debug.js`, que enfileira
  os eventos juntos.
- **Tela: 51x19 é o padrão, 80x30 é o alvo.** O tamanho vem do `computercraft-server.toml` do servidor, não do Lua.
  Nada no OS pode assumir 51x19: tudo lê `term.getSize()` e trata `term_resize`. `--size` no craftos.js só
  funciona no modo gráfico (`shot`); o headless sempre roda 51x19.
- Sub-pixel (`lib/pixel`) é 2x3 por célula, e uma célula com sub-pixel só aceita 2 cores e nenhum texto: serve para imagem, não para interface.
- Ícone pequeno é `.nfp` (`lib/icons`, 12x12 = 6x4 células), **não** vetor: nesse tamanho cada ponto é uma decisão
  de desenho e rasterizar borra. `lib/vector` é para o que precisa mudar de tamanho (logo, gráfico).
- Ícone não cabe na taskbar nem na barra de título: ocupa 4 linhas e essas barras têm 1.
- **A calculadora não usa `load`.** `lib/expr` é um analisador descendente recursivo: precedência de verdade,
  multiplicação implícita (`2pi`), fatorial, graus/radianos e variáveis. `expr.compile` prepara uma vez e
  devolve só o avaliador — é o que o gráfico usa, porque reanalisar o texto a cada coluna custaria mais que o desenho.
- **`expr.format` não usa `%g`.** O fengari devolve `100000000000000000000` onde o C devolveria `1e+20`.
  São três implementações de Lua rodando este código; quando o formato importa, decida no Lua e não no `string.format`.
- **O 3D é nosso (`lib/mesh` + `lib/three`), e o Pine3D continua proibido.** A arquitetura foi copiada dele
  (quadro, câmera, objeto, modelo, buffer) mas o código não: ele é dependência externa instalada por pastebin, e
  o nosso instalador é travado por sha1. Diferenças: saída em sub-pixel (102x57 em 51x19), z-buffer por ponto,
  cores pela paleta do Mosaic. `mesh.voxels` emite só a face que dá para fora — a esfera de 15 tem 1791 blocos
  e sai com 2124 triângulos em vez de 10746.
- **Antes de mexer no 3D, rode `node tools/craftos.js bench`** e leia [docs/3d-performance.md](docs/3d-performance.md),
  onde cada otimização tem previsão, medida e veredito. Medido no CraftOS-PC: cubo 0,26 ms, círculo 15 maciço
  1,00 ms, esfera oca 15 (3.768 triângulos) 4,70 ms, `canvas:render` 0,48 ms, contra 50 ms de um tique.
  ~877 mil triângulos por segundo. O relatório sai em `/out/bench.txt` e uma cópia fica em `docs/bench-ultimo.txt`.
- **O rasterizador é por varredura de linha, e o caminho comum não encosta em tabela.** Passar os vértices por um
  vetor para dar conta do polígono cortado custou 21 operações de tabela por triângulo e **dobrou** o tempo da cena
  de 10 mil. Em Lua sem JIT, abstração no caminho quente custa medivelmente caro.
- **`.obj` do Blender é de mão direita; o Mosaic é de mão esquerda.** O `tools/obj.js` inverte o sinal de `z`
  na importação — sem isso o modelo sai espelhado, e espelhado quase não se nota num print. Depois dessa
  inversão a ordem dos cantos do `.obj` **já é** a do Mosaic (produto vetorial de mão direita apontando para
  dentro): não inverta de novo. As faces são conferidas uma a uma contra o `vn` do arquivo, e o conversor diz
  quantas corrigiu — se esse número explodir num modelo novo, é o exportador, não o leitor.
- **Modelo em arquivo é indexado, não uma lista de triângulos prontos.** `v` são os vértices (três
  números cada), `t` os triângulos (três índices em `v` mais o índice da cor em `cores`). Repetir os
  vértices da Suzanne — 507 para 968 triângulos — dava **105 KB**; indexado dá **33 KB**, e o computador
  do jogo tem 1 MB de disco no total. Quem desdobra é o `mesh.load`, uma vez, no carregamento.
- **`closed` do modelo importado é medido, não declarado**: toda aresta usada por exatamente duas faces significa
  casca fechada, e só aí o descarte de face é seguro. O leque de triangulação não atrapalha a conta (a diagonal
  aparece duas vezes, uma por triângulo).
- **`shade.applyTinted` escurece pela `shade.darker`**, uma tabela de "parente mais escuro" dentro das 16 cores
  (vermelho→marrom, lima→verde, rosa→magenta). Antes dela a sombra de qualquer cor virava cinza, e um modelo com
  quatro materiais aparecia monocromático. O piso é o **cinza**, nunca o preto: cor já escura demais (azul, roxo,
  marrom) cai nele mesmo sendo mais clara, senão some no fundo preto do canvas.
- **Num visualizador, a luz tem de acompanhar a câmera.** Luz parada no mundo deixa metade das voltas mostrando só
  o lado escuro. O `demos/modelo.lua` tira a direção da **mesma fórmula do `orbit`** (`-sin`, `-cos`) mais um ombro;
  escrever um ângulo de luz solto foi o que deixou a casa cinza duas vezes. E a componente vertical da luz é 0,5 e
  não 0,8: o vetor é normalizado, então luz muito de cima não sobra para os lados e as duas paredes visíveis caem
  as duas em cima do corte do `applyTinted`.
- **O disco do computador é 1.000.000 bytes, e o CC cobra no mínimo 500 por arquivo E por pasta.**
  Medido no servidor: 661.339 usados + 338.661 livres = exatamente 1.000.000. `/rom` não conta (é outra
  montagem). O sistema básico são 89 arquivos e 553 KB na conta do CC; com tudo passava de 700 KB. Por
  isso reator, prospecção, turtle, navegador e demos 3D são **pacotes** (`optional` no manifest).
- **Pacote se declara em `os/share/packs.json`, e só lá.** O primeiro arquivo da lista é o programa, e é
  a existência dele que diz "instalado". Arquivo dividido entre pacotes (`lib/shade.lua`) fica no disco
  enquanto algum dono existir. App de pacote não pode ser `require` do sistema básico: quem precisar
  confere `fs.exists` antes, como o `boot.lua` faz com a turtle.
- **NUNCA teste `update.removePack` com um pacote de verdade fora do jogo.** Nos dois emuladores o `/os`
  É a pasta do repositório: o teste apagaria o código-fonte. A regressão usa pacotes de mentira.
- **O instalador confere o espaço antes de gravar o primeiro byte.** Ele já lia `fs.getFreeSpace` e
  jogava fora o valor; o resultado era "Out of space" no arquivo 56 de 95 e o computador pela metade.
  A conta soma `max(500, size)` do manifest e desconta o que já está no disco. Manifest antigo, sem o
  campo `size`, continua instalando como antes.
- **O `computerSpaceLimit` do CraftOS-PC não funciona** (medido na 2.8.3: o disco continua com 203 GB).
  Para testar aperto de disco, troque `fs.getFreeSpace` por uma função sua antes de rodar o instalador —
  é a mesma tabela global que ele enxerga, o mesmo truque do `fake-reactor`.
- **O raw.githubusercontent tem cache de alguns minutos.** Um teste de instalador logo depois do push
  baixa o manifest anterior e "prova" o comportamento antigo. Confira o que o raw está servindo antes de
  concluir que a mudança não funcionou.
- **O `powah:reactor_part` É um inventário de 5 slots**, e é assim que se abastece o reator: ele responde
  `list`, `getItemDetail`, `getItemLimit`, `pushItems`, `pullItems`, `tanks`, `getEnergy` e
  `getEnergyCapacity`. Medido no servidor (CC:T 1.101.3 / MC 1.16.5): slot 1 vazio, 2 uraninita, 3 bloco de
  carvão, 4 bloco de redstone, 5 gelo seco, todos com limite 64, e o tanque com 1000 mB de água. O gelo seco
  **é consumido**; carvão e redstone ficaram parados no mesmo período.
- **Abasteça por NOME DE ITEM, nunca por índice de slot.** O Powah muda a ordem dos slots entre versões, e o
  slot 1 estar vazio enquanto o combustível mora no 2 já mostra que o número não significa nada. `powah.topUp`
  completa o que **já está** dentro do reator até um alvo: quem diz do que o reator precisa é o reator.
- **`pullItems`/`pushItems` só funcionam dentro da MESMA rede.** Um baú encostado no computador dá
  "Source does not exist" para um reator que vem por cabo. O app só lista inventários que podem funcionar.
- **O reator do Powah não tem liga/desliga**: o que liga é haver uraninita dentro. Por isso "Parar" é tirar o
  combustível e "Iniciar" é pô-lo de volta — o app tinha o primeiro sem o segundo desde o começo, e isso
  confundia todo mundo que abria a tela.
- **Barra cinza no vazio, e nenhum recurso pode ser cinza.** O bloco de carvão era `colors.gray`, a mesma cor
  do trecho vazio da barra: a barra dele ficava invisível. Virou marrom.
- **Gráfico de série que vive perto do máximo não pode ser preenchido.** Com `fill` e escala presa no zero, o
  buffer a 97% e a uraninita em 46 de 47 viravam retângulos sólidos de cor. Linha, escala automática, e a
  faixa escrita no título — aí o desenho mostra a forma sem mentir sobre a escala.
- **Painel de monitor reparte a altura, não desenha e para.** O teto de 7 linhas do gráfico deixava metade de
  um monitor alto cinza. Agora a sobra é dividida entre quantos gráficos couberem (4 linhas cada) e o último
  encosta embaixo.
- **Barras 3D num CÍRCULO, não em fileira**: em fileira, a meia volta da câmera você olha a fila de perfil e as
  colunas se escondem umas atrás das outras. E cor por **orientação da face** (topo na cor, lados um degrau
  abaixo por `shade.darker`), nunca Lambert — é a mesma lição do `mesh.voxels`: caixa alinhada aos eixos tem
  seis normais, e luz direcional joga metade delas no degrau escuro. Com Lambert as colunas saíram quase todas
  cinzas, com um fiapo da cor real.
- **O relay serve `/dev/<token>/<caminho>` a partir do `os/` do repositório**, para o computador do jogo puxar
  um arquivo alterado sem passar pelo GitHub: `http.get("http://<relay>/dev/<token>/apps/reactor.lua")`. Use o
  **IP público** (Radmin/Hamachi), não o da LAN: o CC:T recusa faixa privada com "Domain not permitted", mesmo
  com o websocket do relay funcionando pelo mesmo endereço.
- **`mosaic.lib` guarda o módulo em cache**: sobrescrever um `.lua` no computador não basta, o processo novo
  continua com o antigo. Reinicie o computador depois de trocar arquivo por fora.
- **O modo gráfico do CraftOS-PC NÃO existe no jogo, e é a armadilha mais cara que este projeto tem.**
  `term.setGraphicsMode`, `setPixel`, `drawPixels`, `getPixels`, `setFrozen`, `screenshot`, `showMouse`,
  `relativeMouse`, `periphemu` e `mounter` são extensões do emulador. O `term` do CC:Tweaked **não tem
  nenhuma função de pixel**, em versão nenhuma — a API inteira é `write`, `blit`, `clear`, `setCursorPos`,
  as cores e a paleta. Como o desenvolvimento roda no CraftOS-PC, isso funcionaria aqui e sumiria no
  servidor. O `tools/lint.js` barra todas.
  Números, medidos: modo gráfico dá **306x171 = 52.326 pixels com 256 cores** (6x9 por célula de texto);
  o nosso sub-pixel dá **102x57 = 5.814 com 16 cores, e só 2 por célula**. São 9x mais pixels e 16x mais
  cores que o jogo não tem. O caminho legítimo para mais área in-game é **monitor**, não pixel.
- **`Canvas:line` corta no retângulo ANTES do Bresenham** (Liang-Barsky). Sem isso o laço anda ponto a
  ponto fora da tela e o `Canvas:set` descarta em silêncio: uma aresta com vértice logo atrás da câmera
  projeta a milhões de pontos e **trava o computador nos 7 segundos**. É pré-requisito do modo arame,
  não um refinamento.
- **Modo arame (`draw(objs, { wire = true })`) não usa z-buffer** — a linha passa por cima de tudo. O
  z-buffer guarda a profundidade do que foi *pintado*, e no arame quase nada é pintado; esconder aresta
  seria remoção de linha escondida, outro assunto. O descarte de face continua valendo e já resolve
  metade do problema num modelo fechado.
- **Arame só se lê com pouco polígono.** A Suzanne de 968 triângulos em arame vira uma mancha cinza a
  100x51 sub-pixels: as arestas se encostam. E é mais *lenta* que a versão preenchida (6 ms contra 3),
  porque cada aresta interna é desenhada duas vezes e não há z-buffer para pular pixel.
- **`normalizeScale` não é enquadramento.** Ele põe a maior dimensão em 1, mas um cubo visto de canto
  ocupa a diagonal (1,73), e a escala do `three` sai de `w/2` nos **dois** eixos — numa janela mais larga
  que alta quem aperta é a altura. Enquadre pela esfera que envolve o modelo
  (`raio * begin().escala / (min(w,h)/2)`), que vale em qualquer ângulo e não muda enquanto ele gira.
- **Monitor: 102x38 na escala 0,5 = 204x114 pontos, e custa 7 ms** contra 3 ms da janela (Suzanne, 968
  triângulos). Vale desenhar nele a cada N quadros, não a cada um. Tudo dentro de `pcall`, e o monitor
  sai fora na primeira falha: no jogo alguém quebra o bloco com o computador ligado.
- **O CraftOS-PC headless não cria monitor** (`periphemu.create` responde "Monitors are not available in
  this mode"). Para testar monitor é preciso o modo gráfico, e aí o `term.screenshot` fotografa só o
  computador — a prova vem de `getSize()` e de o app não ter estourado, não de um print.
  **Mas dá para testar com periférico falso:** `tools/test/fake-periph.lua` sobrescreve o `peripheral`
  global (mesmo truque do `fake-reactor.lua`) e monta alto-falante e monitor. O `find` dele devolve
  **varargs**, como o do CC — o do `fake-reactor` devolve um só e não serve para multi-monitor.
- **Descarte de face de costas é propriedade da malha** (`m.closed`), não bandeira global: `mesh.voxels` e
  `mesh.cube` se declaram fechados; `plane` e `grid` não, e com descarte sumiriam vistos por baixo.
- **Não agrupe float por `string.format("%.0f")`.** O zero negativo vira `"-0"` em algumas
  implementações de Lua e `"0"` em outras: um teste de normais passava no emulador em JS e falhava
  na ROM do CraftOS-PC. Compare com `> 0.5` / `< -0.5`.
- **Iluminação: o degrau mais escuro da rampa de cinza é preto, e o fundo do canvas 3D também.**
  Face que cai nesse degrau some no fundo — o cubo do demo virou um losango achatado. Use
  `ambiente >= 0.3` numa rampa de quatro, ou fundo que não seja preto.
- **Luz direcional piora forma de voxel.** As faces são todas alinhadas aos eixos (seis normais),
  e uma rampa de quatro degraus joga as terraças em tons muito diferentes. O `topo/lado/base` do
  `mesh.voxels` é orientação, não direção, e por isso não cria assimetria. Medido e revertido.
- **`palette.render3d` preenche os buracos da rampa de cinza** (marrom, roxo, magenta e rosa viram
  48, 90, 160 e 224) sem tocar em preto, cinza, cinza claro e branco — a barra de tarefas e o relevo
  não mudam. Aplique no terminal **raiz** (`term.native()`), não na janela: janela do CC guarda a
  paleta só para si. Funciona porque o compositor não reempurra paleta, só faz `blit`.
- **`pixel.cell6` recebe os seis sub-pixels soltos.** A versão com vetor custava doze operações de tabela por
  célula, e são 765 células numa tela. O laço de contagem é desenrolado de propósito.
- **`w = "fill"` e `w = -3` só viram número quando `Form:layout` roda.** Ler `widget.w` antes disso dá a string,
  e `"fill" - 2` derruba o app. Use `tonumber(w.w) or padrao` em qualquer código que rode antes do primeiro layout.
- **`x` não é chave de ancoragem.** Só `w`, `h`, `right`, `bottom`, `above` e `fillTo` são. `x = -20` não encosta
  nada na direita: desenha fora da tela.
- **Widget escondido é `visible = false`, não `hidden`.** O `ui.lua` já respeita `visible ~= false` em
  `draw`, `widgetAt`, `focusNext`, `contentHeight` e `pressMnemonic` — não invente uma segunda bandeira.
- **Antes de encurtar nome numa barra de botões, tire o espaço ENTRE eles.** A barra de abas do reator
  caía para os nomes curtos por **uma** coluna, e cada botão já tem folga interna.
- **Cinza não pode ser cor de série num gráfico**: cinza é o vazio da barra, e a série some. Foi assim
  que o bloco de carvão ficou invisível no painel do reator.
- **Série perto do máximo desenhada com preenchimento vira um retângulo sólido** — bonito e mudo. Linha
  diz mais que mancha quando o valor quase não varia.
- **Barra 3D em fileira tem ângulo cego**: de perfil, as colunas se escondem umas atrás das outras. Em
  círculo não há ângulo ruim.
- **Lambert lava caixa alinhada aos eixos.** Cor por orientação da face (topo/lado/base), não por
  direção de luz — vale para `mesh.voxels` e para qualquer gráfico de barras em 3D.
- **O teste de fumaça de app olha a tela, não só se o processo morreu.** Com `holdOnError` o processo fica vivo
  mostrando o erro, então "não morreu" não prova nada.

Som (`os/lib/audio.lua`, CC:T 1.100+):
- **48 kHz, amostra de 8 bits com sinal, no máximo 128×1024 amostras por `playAudio`** (~2,7 s). O DFPWM
  gasta 1 bit por amostra, então o bloco de 16×1024 bytes dá exatamente esse máximo. Essas três constantes
  são a mesma conta vista de três lados; se uma mudar, as outras mudam junto.
- **Decodificar um bloco custa 38 ms e rende 2,7 s de som** (CraftOS-PC). São ~1,4% de CPU: música toca
  praticamente de graça, e não precisa picar o bloco. No computador do jogo é mais lento, mas o limite dos
  7 s é por *resume*, não por segundo — o que pode aparecer é engasgo no primeiro bloco.
- **O evento `speaker_audio_empty` diz QUAL alto-falante vagou.** O laço canônico da documentação
  (`while not playAudio do pullEvent end`) ignora o nome e trava com mais de um alto-falante. Por isso
  `audio.speakers()` devolve o nome junto, e `hal.findAll` não serve aqui: ele perde o nome.
- **Um decodificador por fluxo.** Ele guarda estado; reaproveitar entre músicas sai com o som errado.
- **`playNote` aceita 8 notas por tique e `playSound` um som por vez.** `false` de volta é fila cheia, não
  erro. Instrumento que não existe **levanta erro** — por isso `audio.instruments` confere antes.
- **Som do sistema nunca pode derrubar o compositor.** No `proc.lua` a chamada é `pcall`, o módulo é
  carregado tarde, e computador sem alto-falante é o caso normal: vira silêncio, não erro.
- **Um evento, um som.** Um crash chegou a tocar quatro (abrir, fechar, erro, abrir da janela de erro).
  `spec.silent` no `proc.spawn` e `p.silent` existem para isso, e o teste conta os sons.

Telas de parede (`proc.toMonitor` / `proc.toScreen`):
- **Um app na parede não passa pelo compositor.** O terminal dele (`p.term`) *vira* o monitor.
  Funciona porque `p.term` sempre pôde ser qualquer terminal (o daemon do relay já usava isso) e
  porque `Form:draw` refaz o layout sozinho quando o terminal muda de tamanho — não precisa nem de
  `term_resize`, embora o kernel mande um para o app que está parado esperando evento.
- **`wm.render` pula quem tem `p.monitor`.** Sem isso a área de trabalho mostraria a janela congelada
  no último quadro de antes da mudança. Mas o app continua na barra de tarefas, com o número do
  monitor na frente do nome — senão ele some da tela e nada explica para onde foi.
- **`monitor_touch` é só clique de botão direito.** Não existe `monitor_drag` nem `monitor_up`, e
  monitor não manda tecla. Foi isso que decidiu "um app por monitor" em vez de área de trabalho
  completa: arrastar janela numa parede é impossível, não difícil.
- **Tocar na parede NÃO rouba o foco do teclado.** Quem toca o monitor pode estar digitando em outra
  janela no computador; roubar o foco mandaria as letras para o lugar errado.
- **Monitor tem paleta própria, por terminal.** `palette.apply(mon)` na ida e `restore` na volta. O
  `mirror.lua` já sabia disso; o `reactor.lua` nunca aplicou — era um bug de cor latente.
- **`setTextScale` muda o tamanho em caracteres**, então releia `getSize()` depois de encaixar: o que
  `hal.monitors()` mediu antes já é velho. A política de escala mora em `hal.fitMonitor`, medida no
  servidor: 0,5 se render ≥56 colunas (abre layout de duas colunas), senão a **maior** que ainda
  couber — de longe, ler ganha de caber.
- **`peripheral_detach` traz o app de volta.** No jogo alguém quebra o bloco com o computador ligado;
  o app não pode ficar escrevendo num monitor que não existe. Tudo em `pcall`.
- **Popup é desenhado DEPOIS do aviso (toast).** Os dois nascem em cima da barra de tarefas, e um
  aviso de passagem tapava o menu que a pessoa acabou de abrir.
- **O menu da janela é o botão direito na barra de tarefas**, não na barra de título — ali o botão
  direito já redimensiona.
- **O menu não chama o scheduler direto.** Ele é modal (roda o próprio laço de eventos dentro de um
  processo), então dispara `mosaic:window_menu` e o laço principal resolve. Chamar `proc.toMonitor`
  de dentro de uma corrotina que o scheduler está rodando é reentrância.

Internet (`relay/gateway.js`, `relay/webdoc.js`, `relay/musica.js`, `os/lib/httpx.lua`):
- **O computador do jogo não fala com o site.** Ele pede ao relay e recebe blocos prontos. Não é
  preferência: no CC não cabe interpretar HTML — 51 colunas, Lua 5.1, teto de 7 segundos por passo. Os
  browsers antigos de CC tentaram e o resultado documentado é "bagunçado, sem imagem".
- **Tirar o acento no relay é obrigatório, não capricho.** O terminal do CC desenha byte a byte, sem
  UTF-8: sem `asciify`, toda página em português vira lixo na tela.
- **Achar o conteúdo não é só olhar `<main>`.** Medido: a Wikipedia põe o seletor de 143 idiomas dentro
  do `<main>`, e o artigo está num `<div>` mais fundo. A regra é: entre os candidatos, o maior em texto
  ganha — mas um candidato **dentro** dele que guarda ≥60% do texto ganha, porque só perdeu a moldura.
- **Link vira número, estilo lynx** (`[3]`). Em 51 colunas isso ganha de cor e de linha extra, e dá para
  escolher pelo teclado.
- **O relay bloqueia IP privado.** Ele roda na máquina de quem joga; um computador do servidor pedindo
  `192.168.0.1` faria dele um túnel para a rede de casa. É bloqueio por IP literal — um **nome** que
  resolve para endereço privado passa, então não exponha o relay a quem você não conhece.
- **Teto de tamanho lendo o corpo aos pedaços**, não `await r.text()`: um "HTML" de 300 MB seria lido
  inteiro antes de alguém reclamar.
- **A busca é raspagem do DuckDuckGo** (endpoint HTML, sem chave nem cota). Se eles mudarem o HTML ela
  para de achar resultado — e por isso devolve uma linha dizendo isso, em vez de tela vazia.
- **`yt-dlp` e `ffmpeg` são de fora e podem faltar.** O relay não morre por isso: `/api/deps` diz o que
  falta e as outras rotas continuam de pé.
- **O pedaço de áudio é de 16 KiB porque a conta manda**: DFPWM gasta 1 bit por amostra e `playAudio`
  aceita no máximo 128×1024 amostras. Um byte a mais e o alto-falante recusa o buffer.
- **`httpx.gateway()` deduz o endereço HTTP do relay do websocket já configurado.** Duas configurações
  dariam duas chances de discordar.

Música (`os/net/musicd.lua`, `os/apps/music.lua`, `relay/musica.js`):
- **A fila mora no serviço, não no app.** Música que para quando você fecha a janela não é um
  tocador, é um script.
- **O relay não espera pela conversão.** Medido: 31 s do termo de busca ao DFPWM pronto (20 s só o
  yt-dlp achar). Uma requisição HTTP do CC:T morre em 30 s, então `/api/musica` dispara o trabalho,
  responde `{estado, espere=true}` na hora, e o serviço pergunta de novo até ficar pronto.
- **Um cliente do YouTube por tentativa, não uma lista separada por vírgula.** Medido em 04/09/2026:
  o padrão, `tv` e `ios` deram HTTP 403; `web_safari` e `mweb` baixaram. A lista `a,b,c` também
  falhou — o yt-dlp escolhe o formato com um cliente e baixa com outro. Se parar de novo, o conserto
  é a variável `MOSAIC_YT_CLIENTS`, não o código.
- **"Sign in to confirm you're not a bot" recusa quase todo vídeo, não um só.** Medido em 24/12/2026: 4 de 5
  vídeos públicos falharam, e o quinto baixou normal. A busca segue no SoundCloud (`escolheFaixa`), pelo nome digitado ou pelo título
  do link (oEmbed, API pública que não pede login; `termoDoVideo` limpa). Lá o perfil oficial costuma liberar só 30 s (`format_id` com `preview`): não pegue o primeiro.
- **A consulta de metadados usa o cliente padrão.** Fixar um cliente ali quebra com "Requested format
  is not available": nem todo cliente enxerga todos os formatos. Só o download varia.
- **`yt-dlp -o -` canalizado para o ffmpeg não funciona**: o formato sai fragmentado e o ffmpeg não lê
  isso de um cano sem busca ("Invalid data found when processing input"). Arquivo intermediário.
- **Corpo vazio / 404 no pedaço é como a música acaba**, não erro. A duração anunciada não é confiável;
  o arquivo é.
- **`speaker_audio_empty` não é garantia de progresso.** A fila de eventos do CC tem 256 lugares: se um
  se perder, a música pararia calada e para sempre. Por isso o serviço tem uma batida de 1 s.
- **Sobrescrever `onKey` numa instância de widget mata a navegação.** O `onKey` vem da classe (setas,
  Enter, PageUp); guarde o original e chame-o no fim.
- **Pergunta sobre o mundo se responde na hora, não se guarda.** "Tem alto-falante?" e "tem relay?"
  ficavam gravadas no estado publicado, tiradas no boot — e no boot ainda não há periférico nenhum. O
  app dizia "nenhum alto-falante" para sempre. No jogo é pior: gruda-se periférico com o computador
  ligado. Essas respostas são calculadas dentro de `musicStatus()`.
- Exige **CC:T 1.100+** no servidor (é de lá que vêm `playAudio` e `cc.audio.dfpwm`), `http` ligado, e
  o relay num endereço que o CC aceite — faixa privada é recusada com "Domain not permitted".
- **`$private` inclui `127.0.0.0/8`**: testar em mundo local com o relay no mesmo PC **não funciona de
  fábrica**, mesmo sendo a mesma máquina. Ou libera o host em `serverconfig/computercraft-server.toml`
  (regra `allow` **antes** da `deny`, que a primeira que casa vence), ou usa um IP de VPN.
- **A música anda por HTTP, não pelo websocket.** O `mosaic.relay.url` só serve para deduzir o endereço
  HTTP. Logo o botão **Testar** das Configurações exercita exatamente o caminho da música.

Navegador (`os/apps/browser.lua`):
- **A quebra de linha é do app, não do relay.** Só o app sabe a largura da janela, e a janela pode
  ser redimensionada ou mandada para um monitor.
- **Um número sozinho na barra de endereço abre aquele link.** Links inline viram `[7]` no texto, e
  sem isso não haveria como segui-los — só os blocos que *são* um link ganham `n` e dão Enter.
- **Sem relay ele degrada, não morre**: abre texto puro e JSON por `http.get` e diz que está nesse
  modo. Janela que não abre nada e não explica por que é pior que meia funcionalidade.
- **Contar passos de `proc.step()` não serve nos dois mundos.** No emulador o relógio é virtual e um
  passo custa nada; no CraftOS ele espera evento de verdade. Um laço de 80 passava num e estourava o
  tempo no outro — espere pela **condição**.

### Rede entre computadores

- **A senha do rednet NÃO viaja: ela assina.** `netx.assina` põe um HMAC-SHA1 do conteúdo, e
  `netx.confere` valida contra o remetente que o rednet informa. Antes a senha ia em texto claro
  dentro da mensagem, e a batida do cluster era **transmissão** quando não havia mestre configurado —
  ou seja, a senha saía difundida para a rede inteira de 5 em 5 segundos. Quem quiser trocar algo
  aqui: assinar sozinho não basta, porque mensagem assinada capturada hoje vale amanhã; por isso vão
  junto a hora (`t`, janela de 60 s) e o número do pedido (`id`, guardado até sair da janela).
- **Não mexa no `id` depois de assinar.** Ele entra na assinatura. O `bate()` do netd fazia
  `corpo.id = netx.newId()` depois do `assina`, e isso faria toda batida chegar inválida.
- **O SHA-1 mora em `os/lib/update.lua` de propósito.** O instalador baixa esse arquivo cru e o roda
  com `load(..., _G)` **antes de o sistema existir**, então ele não pode dar `require` em nada. O
  `netx` importa de lá em vez de ter uma segunda cópia de 40 linhas de SHA-1.
- **`netx.open()` a cada evento de periférico, sempre.** O netd só reabria quando o modem conhecido
  tinha sumido, então grudar um **segundo** modem com o primeiro ainda aberto não abria o novo:
  metade da rede ficava invisível sem erro nenhum.

### Medido, não suposto (rede)

- **SHA-1 em Lua dá conta do sistema inteiro.** O plano do cluster mandava comparar
  **versão + tamanho** para espalhar software, supondo que hash de 95 arquivos seria lento demais.
  Medido no servidor (CC:T 1.101.3): **341 KB/s**, ou seja **1,8 s** de CPU para os 605 KB do sistema
  e **147 ms** no maior arquivo (`ui.lua`, 50 KB) — contra o teto de 7 s por resume. Folga de quatro
  vezes, e tamanho igual com conteúdo diferente deixa de passar batido. `cluster.inventario()` usa sha1.
- **`startup.lua` é o último arquivo a ser enviado**, sempre (`cluster.diferenca` ordena assim). Uma
  transferência que morre no meio deixa o nó com sistema misturado mas **bootável**, e dá para consertar
  por `wget run install.lua`. Meio `startup.lua` gravado obriga a ir até o bloco no mundo.
- **Mestre não bate ponto** — quem empurra é o nó. Dois computadores marcados como mestre, então, não se
  enxergam: cada tela diz "1 nó" como se estivesse certo. Foi encontrado no servidor e custou metade da
  frota. O botão **Procurar** do painel existe só para isso: cruza `netx.peers` com a frota e pergunta
  `whoami` a quem ficou de fora.
- **Self-check não pode mexer no `settings` real.** O `cluster.demo()` mexia e devolvia no fim — mas
  "no fim" não acontece quando uma asserção falha, e basta um `settings.save()` com o valor de teste em
  memória para ele ir ao disco. Um computador do servidor amanheceu no grupo `"mina-norte"`, que só
  existe dentro do teste. Toda leitura passa por `cluster.config`, e o teste troca **essa função**.

- **rednet entre computadores do mesmo servidor não é rede.** Medido no jogo: 1,4 MB de ida e volta
  em **14 ms** (~98 MB/s), leitura de 1,4 MB do disco em 21 ms. DFPWM precisa de 6 KB/s. Ou seja,
  transmitir áudio entre computadores é de graça — o alcance do modem é regra de jogo, não banda.
- **`os.clock()` não serve para medir tempo de parede no CC**: ele conta tempo de CPU do computador e
  **não anda enquanto o processo espera**. A primeira medição deu "0,000 s" e "5333 KB/s". Use
  `os.epoch("utc")`.

### 3D dentro do jogo é ~40x mais lento que o bench

- **Medido no servidor (CC:T 1.101.3, MC 1.16.5): ~21 mil triângulos/s.** 5.204 triângulos custaram
  **247 ms** por quadro num canvas de 160x108 pontos. O bench de `docs/3d-performance.md` diz ~877 mil/s —
  mas ele roda no **CraftOS-PC**, que é um processo nativo num PC, não Cobalt dentro de um servidor
  de Minecraft. **Não use aquele número para decidir o que cabe num app do jogo.**
- Consequência prática: **~800 blocos de voxel (≈5 mil triângulos) é o teto do que ainda se mexe.**
  É o `teto` padrão de `geo3d.cena`, e é medido, não chutado.
- **Giro automático tem de se regular pelo custo do quadro**, não por um intervalo fixo. O app de
  prospecção mede o último quadro e espera 3× isso (entre 0,3 s e 3 s). Girar mais rápido do que se
  consegue desenhar só enfileira trabalho e come o computador inteiro.
- **`mesh.voxels` corta ~47% dos triângulos** em dado real: 821 blocos deram 5.204 triângulos, contra
  9.852 se cada bloco fosse um cubo. Um `voxels` por tipo (não um cubo por bloco) é o que permite isso.

### Turtle (`os/lib/turtlex.lua`, `os/apps/turtle.lua`)

- **A posição vai para o disco A CADA PASSO**, não no fim da tarefa. É consequência direta do chunk
  descarregado: a turtle não pausa, ela perde o estado e volta ao shell vazio. Um passo dado e não
  gravado é uma turtle que renasce um bloco atrás de onde está — e o erro **acumula**.
- **Não existe API de direção no CC.** O GPS diz *onde*, nunca *para onde se olha*. `turtlex.descobre()`
  dá um passo, lê o GPS de novo, e a diferença revela a direção — depois **volta** para o lugar de origem.
  Se houver bloco à frente ele tenta para trás com o sinal invertido, senão turtle encostada em parede
  nunca se localizaria.
- **Sem constelação de GPS não há coordenada nenhuma.** Nada no CC devolve posição do mundo sem 4 hosts
  rodando `gps host`. Medido no servidor: não há. O caminho então é a âncora à mão (a pessoa lê o F3).
- **`getEquippedLeft/Right` é 1.116 — proibido aqui.** Ferramenta se descobre por sonda: o motivo do
  `dig` diz se falta ferramenta. Mas `dig` **quebra bloco**, então a sonda só roda quando o `inspect`
  garante ar à frente, e devolve `nil` quando não dá. Melhor "não sei" que cavar a parede de alguém.
- **Argumento é conferido ANTES do hardware.** `anda("diagonal")` num computador comum respondia "não sou
  uma turtle", mandando quem lê investigar a coisa errada. Erro de digitação é erro de programação com ou
  sem turtle.
- **`getFuelLevel` devolve a string `"unlimited"`** quando o servidor desliga o consumo. Não é número, e
  comparar com um limite derruba o serviço. `-1` é a convenção interna para "sem limite".

## Como testar

- `node tools/lint.js` — sintaxe Lua 5.1 (luaparse) + grep de APIs proibidas. Rode antes de dizer que terminou.
- `node tools/test.js` — self-check do kernel no emulador embutido (`tools/emu`, fengari). Não precisa do CraftOS-PC.
  - **O `bit32` de `tools/emu/bios.lua` é aritmético de propósito.** Duas armadilhas já moraram ali:
    `band`/`bor`/`bxor` são **variádicas** no CC e a versão antiga aceitava dois argumentos ignorando o
    resto **calada** (um SHA-1 que faz `bxor(a,b,c,d)` calculava errado e nenhum teste reclamava); e o
    Lua do emulador recusa operador de bit em float, enquanto no CC todo número é double. Por isso o
    self-check do `netx` confere SHA-1 e HMAC contra **valor conhecido** (FIPS 180-1 e RFC 2202), não
    contra si mesmo: implementação errada assina e confere com ela própria sem reclamar de nada.
- `node tools/layout.js [fotos]` — abre todo app em 51x19, 80x30 e 26x20 (normal, cheia e pequena) e acusa
  widget fora da janela, controle em cima de outro e texto que não cabe. Rode depois de mexer em interface:
  tem de dar zero. `fotos` grava as telas em `tools/shots/`.
- `node tools/debug.js os/apps/files.lua [36x10] [12,18] [fake]` — abre um app no emulador: tamanho de tela, cliques, e `fake` instala um reator do Powah de mentira (`tools/test/fake-reactor.lua`) para conferir o painel com dados variando.
- `node tools/emu/emu.js --show` — boota o OS de verdade e imprime a tela final; bom para conferir layout.
- `node tools/svg.js <arquivo.svg>` — converte SVG para o formato vetorial de `os/lib/vector` em `os/share/vectors/`. Le viewBox, rect, circle, polygon e path com M/L/H/V/Z; **nao le** transform, curva nem grupo (achate no editor antes).
- `node tools/obj.js <arquivo.obj>` — converte um `.obj` do Blender (com o `.mtl` ao lado) para uma malha de `os/lib/mesh` em `os/share/models/`. Le `v`, `vn`, `f`, `usemtl` e `Kd`; **nao le** textura, curva nem transformacao. Carregue com `mesh.load()`.
- `node tools/icons.js` — regera os icones de `os/share/icons` a partir da arte em texto dentro do proprio script. `--from <pasta>` converte uma pasta de PNG (precisa de `npm install pngjs`).
- `node tools/craftos.js bench` — mede compositor, icone, vetor e passo do kernel. Otimizar com numero, nao com palpite.
- `node tools/manifest.js` — regenera `manifest.json` (usado por `install.lua` e pelo app `pkg`).
- `node tools/test-gateway.js` — o lado do relay que olha para fora: HTML→blocos, filtro de endereço e
  divisão do áudio. **Roda sem rede e sem o relay ligado** — é texto entrando e blocos saindo.
- `node tools/test-relay.js` — sobe o relay de verdade e conversa com ele como um computador do jogo.
- `node tools/craftos.js live [--size 80x30]` — **um Mosaic para mexer, não para fotografar**: janela
  gráfica, alto-falante que sai som de verdade, dois monitores, e o relay ligado e configurado. Sobe o
  relay sozinho se não houver um. É o mais perto do jogo sem o jogo — e as três coisas que ele arruma
  são as mesmas do Minecraft: IP local liberado, alto-falante ao lado, endereço do relay nas
  configurações. `--check` faz o mesmo preparo mas roda headless e confere, em vez de abrir a janela —
  é o que impede o preparo de apodrecer calado.
  - **Monitor só existe no modo gráfico.** No headless o `periphemu.create` responde "Monitors are not
    available in this mode"; alto-falante, `playNote`, `playAudio` e `cc.audio.dfpwm` funcionam nos dois.
  - **O `.settings` do CC é tabela Lua, não JSON.** `{"a":"b"}` não carrega, e a falha é silenciosa: o
    OS abriria simplesmente sem relay.
- `node tools/craftos.js <test|boot|app <nome>|exec "<lua>"|run <arquivo>>` — roda no **CraftOS-PC**
  instalado na máquina (implementação real do CC: ROM, shell, `edit`, `paint` e API `window` de verdade).
  Acha o executável sozinho no Windows, ou use a variável `CRAFTOS`.
  - `test` roda **duas** suítes contra a ROM verdadeira: `tools/test/run.lua` (o mesmo do emulador)
    e `tools/test/regression.lua` (os casos que já quebraram uma vez: sha1, atualização transacional).
    A regressão **só roda aqui** — o serializador de JSON do emulador em JS usa `string.format("%d")`,
    que o fengari (Lua 5.3) recusa para float e o CC do jogo (5.1) aceita calado. Ela ficou órfã por
    um tempo, sem nenhum comando que a executasse, cobrindo justamente a parte que troca arquivo do
    OS por baixo. **Suíte que ninguém roda é suíte que não existe.**
  - `boot` liga o OS e devolve a tela composta; `app <nome>` abre um app de `os/apps` e fotografa.
  - Como o relógio redesenha a cada segundo, a foto vem de dentro do OS (`mosaic.screenshotText`
    gravado em `/out`, via um app de autostart) e não do despejo do headless.
- **O `craftos.js` monta `/os` da própria pasta do repositório** (`--mount-rw /os=<repo>/os`), então
  tudo que o OS grava em `/os/var` cai **no repo** e sobrevive ao `resetComputer()`. O emulador em JS
  mapeia `os/var` para o sandbox dele, que é apagado — foi por isso que os dois discordaram uma vez: no
  emulador a área de trabalho vinha semeada e no CraftOS-PC vinha vazia, porque o `seeded.json` do repo
  dizia "já semeei" e o `/home` tinha acabado de ser apagado. Hoje o `resetComputer()` limpa `os/var`.
- **Contar operação no papel não substitui medir.** Previ 50% de ganho no descarte de face (deu 25%) e
  metade do custo fixo em guardar canvas e quadro (deu 11%). Hipótese sem medida é palpite.
- **Geometria de teste ruim reprova código bom.** O primeiro teste do corte no plano próximo usava uma
  parede inclinada cuja parte visível projetava toda fora do canvas: falhava por geometria, não por bug.
- **O emulador em JS engolia erro de script.** O `os.run` mandava a mensagem para o terminal
  *emulado* — invisível quando o script tinha redirecionado o terminal antes de estourar — e o shell
  saía com `host.exit(0)` cravado. Script que quebrava parecia sucesso. Hoje o código de saída vem do
  resultado e a mensagem sobe para quem chamou. Se um `--script` seu sair calado, é isso que consertar.
- **Cuidado com a versão do CraftOS-PC**: da 2.8 em diante ele traz uma ROM mais nova que a do alvo
  (Lua 5.2, CC:T 1.109+). Ele pega bugs de integração, mas **não** acusa API nova demais nem sintaxe
  de 5.2 — isso é papel do `tools/lint.js`, que continua sendo a autoridade. Para testar na ROM exata
  da 1.16.5, extraia `assets/computercraft/lua` do jar do mod e passe `--rom <pasta>`.
- Relay: `cd relay && npm install && node relay.js` → `http://localhost:8765`.
- `node tools/test-relay.js` — teste de integração do relay (sobe o servidor, conecta, fecha).
