# A interface dos programas

Todo programa do Mosaic e montado com `mosaic.ui`. Este guia mostra as
pecas, como elas se arrumam sozinhas na janela, e o padrao que faz um
programa seu parecer parte do sistema.

## A cara de um programa

```
+------------------------------------------+
| Titulo                              _ + x|
| conteudo: lista, campos ou desenho       |
|                                          |
| rodape: quantos, estado, o que houve     |
| [Abrir] [Novo] [Apagar]                  |
+------------------------------------------+
```

- **Botoes embaixo**, encostados na ultima linha
- **Rodape** escuro logo acima, com o estado em uma frase curta
- **Conteudo** com todo o resto da janela
- O titulo ja esta na barra da janela: nao repita dentro dela

Em codigo:

```lua
local ui = mosaic.ui
local f = ui.form()
local list

local bar = ui.row(f, { bottom = 0, items = {
  { text = "&Abrir", onClick = function()
    local it = list:getSelected()
    if it then ui.msgbox(it, "Aberto") end
  end },
  { text = "&Fechar",
    onClick = function() f:stop() end },
} })
local status = f:add(ui.status {
  above = bar, text = " 3 itens" })
list = f:add(ui.list {
  x = 1, y = 1, w = "fill", fillTo = status,
  items = { "Trigo", "Cenoura", "Batata" },
  empty = "Nada plantado ainda." })

f:run()
```

Copie este esqueleto e troque o miolo.

## Lugar e tamanho

A janela muda de tamanho o tempo todo: a pessoa arrasta, maximiza, manda
para um monitor. Em vez de fazer conta, diga onde a peca deve ficar:

| voce escreve | o que acontece |
|---|---|
| `x = 2, y = 3` | coluna e linha fixas |
| `w = 20` | 20 colunas |
| `w = "fill"` | a largura inteira |
| `w = -3` | a largura menos 3 |
| `h = "fill"` ou `h = -2` | o mesmo, na altura |
| `right = 0` | encosta na direita |
| `bottom = 0` | ultima linha; `bottom = 1`, a de cima dela |
| `above = outra` | a linha logo acima de outra peca |
| `fillTo = outra` | desce ate onde outra peca comeca |

**A ordem importa.** Uma ancora so enxerga peca que ja entrou no form. Por
isso se monta de baixo para cima: botoes, rodape, e por fim a lista.

`x` negativo nao encosta na direita: some da tela. Para isso existe o
`right`.

Conteudo mais alto que a janela rola sozinho. Uma peca com `pinned = true`
fica parada enquanto o resto rola.

## As pecas

Toda peca entra com `f:add(...)`, que a devolve para voce guardar.

Mudou um campo dela na mao, como `label.text`? Ponha `f.dirty = true` para
a tela ser refeita.

### label e text

`ui.label` e uma linha. `ui.text` e um paragrafo que quebra e rola.

```lua
f:add(ui.label { x = 2, y = 2, text = "Nome:" })
f:add(ui.label { x = 2, y = 3, w = -2,
  text = "Dica em azul", fg = theme.mutedFg })
f:add(ui.text { x = 2, y = 5, w = -3, h = 4,
  text = "Um texto longo..." })
```

### status

O rodape. Ja vem com a cor e a largura certas; use `above = bar`, ou nada
para ficar na ultima linha. Comece o texto com um espaco.

### button e row

```lua
f:add(ui.button { x = 2, y = 4, text = "&Regar",
  onClick = regar })
```

O `&` marca a letra do atalho: Alt+R aciona. `disabled = true` apaga o
botao; use quando nao ha em que agir.

Para uma fila, use `ui.row`: quando os botoes nao cabem, ela sobe uma
linha em vez de deixar o ultimo sumir. Os botoes ficam em `bar.buttons`.

### textbox

```lua
local box = f:add(ui.textbox {
  x = 2, y = 3, w = -3,
  placeholder = "nome da planta",
  onEnter = function(self, text) add(text) end,
})
box:setText("trigo")
```

O que foi digitado esta em `box.text`, sempre como texto: use `tonumber`
para numero. Outros campos: `mask = "*"` esconde a senha, `maxLen` limita,
`onChange` avisa a cada letra.

### list

```lua
local list = f:add(ui.list {
  x = 1, y = 1, w = "fill", fillTo = status,
  empty = "Nenhuma planta. Nova cria uma.",
  render = function(p)
    return " " .. p.name .. " " .. p.age
  end,
  onSelect = function(_, p) show(p) end,
  onActivate = function(_, p) open(p) end,
})
list:setItems(plants)
```

- `onSelect`: clique simples ou seta
- `onActivate`: clique duplo ou Enter
- `onContext(lista, item, indice, x, y)`: botao direito
- `list:getSelected()` devolve o item; `list.selected`, a posicao
- `list:setItems(itens, true)` troca os itens sem perder a selecao
- item `{ header = true, text = "Secao" }` separa grupos
- `empty` aparece quando nao ha nada: diga o que fazer, nao so "vazio"

### checkbox, dropdown e progress

```lua
f:add(ui.checkbox { x = 2, y = 2,
  text = "&Repor sozinho", checked = true,
  onChange = function(_, on) auto = on end })
f:add(ui.dropdown { x = 2, y = 4, w = 14,
  items = { "norte", "sul" }, selected = 1,
  onChange = function(_, item) go(item) end })
local p = f:add(ui.progress {
  x = 2, y = 6, w = -3, value = 3, max = 10 })
```

### iconview e group

`ui.iconview` e a grade de icones da area de trabalho: recebe
`{ name = , icon = }` em `setEntries`, e tem os mesmos `onSelect`,
`onActivate` e `empty` da lista. `ui.group` e uma moldura com titulo em
volta de campos do mesmo assunto.

## Abas

De um nome de aba a cada peca e escolha qual mostrar. Peca sem `tab`
aparece em todas.

```lua
local ui = mosaic.ui
local f = ui.form()

ui.row(f, { bottom = 0, items = {
  { text = "&Painel", onClick = function()
    f:showTab("painel") end },
  { text = "&Ajustes", onClick = function()
    f:showTab("ajustes") end },
} })
f:add(ui.label { x = 2, y = 2, tab = "painel",
  text = "Tudo regado." })
f:add(ui.checkbox { x = 2, y = 2,
  tab = "ajustes", text = "Regar sozinho" })

f:showTab("painel")
f:run()
```

## Perguntas e avisos

```lua
ui.msgbox("Pronto.", "Horta")
if ui.confirm("Apagar tudo?", "Horta") then
  limpar()
end
local name = ui.prompt("Nome:", "", "Horta")
if name then criar(name) end
```

O `prompt` devolve nil se a pessoa cancelar. Para um menu:

```lua
local i = ui.menu({ "Regar", "Colher" }, 5, 3)
if i == 1 then regar() end
```

O quarto valor opcional e a largura. O `confirm` e para o que nao tem
volta; para o resto, faca e mostre no rodape.

`mosaic.notify` avisa mesmo com a janela atras das outras. Use para o que
a pessoa esta esperando, nao para cada clique.

## As cores

O sistema tem um visual so. Peca a cor pelo papel, em `mosaic.theme`:

| papel | onde |
|---|---|
| `appBg`, `appFg` | fundo e texto da janela |
| `inputBg`, `inputFg` | campos e listas |
| `mutedFg` | dica, legenda, texto secundario |
| `selBg`, `selFg` | o que esta selecionado |
| `statusBg`, `statusFg` | rodape |
| `toastBg`, `toastFg` | atencao |
| `errorBg`, `errorFg` | erro |

**Atencao e erro sao fundo colorido, nunca letra colorida.** Vermelho,
laranja ou verde escritos sobre o cinza nao se leem:

```lua
local function warn(text)
  status.text = " " .. text
  status.bg = theme.errorBg
  status.fg = theme.errorFg
  f.dirty = true
end
```

Cinza e a cor do vazio: nao a use em barra nem em grafico.

## Tempo, rede e outros eventos

`f.onEvent` recebe tudo antes das pecas. Devolva `true` no que tratou.

```lua
local ui = mosaic.ui
local f = ui.form()
local clock = f:add(ui.label {
  x = 2, y = 2, w = -2 })
local timer = os.startTimer(1)

f.onEvent = function(_, ev, id)
  if ev == "timer" and id == timer then
    timer = os.startTimer(1)
    clock.text = os.date("%H:%M:%S")
    f.dirty = true
    return true
  end
end

f:run()
```

O mesmo lugar serve para `redstone`, `rednet_message` e `peripheral`.

Nao use `sleep` dentro de um `onClick`: enquanto ele dorme, a janela nao
responde. Para uma tarefa demorada, mostre o andamento:

```lua
local busy = ui.busy("Horta", "Colhendo...")
for i = 1, 10 do
  colher(i)
  busy.set(i / 10)
end
busy.close()
f.dirty = true
```

Dois avisos do form: `f.onResize` roda depois que a janela muda de
tamanho, e `f.onDraw(f, t)` roda antes das pecas, para desenhar no fundo.

## Teclado

Ja funciona sem voce fazer nada: Tab anda pelas pecas, setas e Enter na
lista, Alt com a letra no botao. Para Enter e Esc valerem em qualquer
lugar da janela, guarde os botoes:

```lua
f.defaultButton = bar.buttons[1]
f.cancelButton = bar.buttons[2]
```

Nao use Ctrl+T, Ctrl+R nem Ctrl+S: o computador fica com eles.

## Num monitor

Qualquer programa pode ir para a parede, e quem usou as ancoras nao
precisa mudar nada. Mas la nao ha teclado nem arrastar, so um toque por
vez. Se uma acao so existe por tecla, ponha tambem um botao.

## Desenhar

Para grafico e imagem, `pixel` divide cada letra em 2 x 3 pontos:

```lua
local ui = mosaic.ui
local pixel = mosaic.lib("pixel")
local f = ui.form()

f.onDraw = function(_, t)
  local w, h = t.getSize()
  local c = pixel.new(w, h)
  c:clear(colors.black)
  c:line(1, 1, w * 2, h * 3, colors.lime)
  c:render(t, 1, 1)
end

f:run()
```

Cada letra da tela so aceita duas cores, e nao cabe texto junto do
desenho. Serve para imagem, nao para botao.

Para um icone, `mosaic.lib("icons").draw(t, "music", 2, 3, theme.appBg)`.
A ultima cor e a do fundo.

## Conferir antes de publicar

- Botoes embaixo, rodape em cima deles, conteudo no resto
- Lista vazia diz o que fazer
- Botao sem uso fica apagado
- Nenhuma letra vermelha, verde ou laranja sobre o cinza
- Texto sem acento: a tela do computador nao desenha
- Abre em 26 x 10 e maximizado sem nada fora do lugar
- Da para usar so com o mouse, e so com o teclado
