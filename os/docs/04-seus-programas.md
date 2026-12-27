# Criar programas

Um programa do Mosaic e um arquivo `.lua` comum, com um cabecalho que diz
quem ele e. Com isso ele ganha nome, icone, tamanho de janela, atalho no
menu, e um instalador pronto: quem quiser usar so cola o link.

Este guia vai do primeiro programa ate publicar. A parte de janelas,
botoes e cores esta no guia seguinte, **A interface dos programas**.

## O primeiro, em um minuto

1. Clique com o botao direito no vazio da area de trabalho e escolha
   **Novo programa**.
2. De um nome. O editor abre com um programa que ja funciona.
3. Mude o que quiser, grave (Ctrl abre o menu do editor, Save) e saia.
4. Abra pela pasta **Programas** ou pelo menu Iniciar.

Para editar de novo: abra o **Arquivos**, va em **Apps**, clique duas
vezes no arquivo e escolha **Editar**.

## Um programa inteiro

Este guarda um contador entre uma abertura e outra:

```lua
-- @name Contador
-- @version 1.0
-- @about Conta e lembra onde parou
-- @window 34x8

local ui = mosaic.ui
local fsx = mosaic.lib("fsx")

local FILE = "/home/contador.json"
local data = fsx.readJSON(FILE, { n = 0 })

local f = ui.form()
local label

local function add(k)
  data.n = data.n + k
  label.text = "Total: " .. data.n
  fsx.writeJSON(FILE, data)
  f.dirty = true
end

ui.row(f, { bottom = 0, items = {
  { text = "&Mais",
    onClick = function() add(1) end },
  { text = "M&enos",
    onClick = function() add(-1) end },
} })
label = f:add(ui.label { x = 2, y = 2, w = -2 })

add(0)
f:run()
```

Ele tem as quatro partes de quase todo programa: o cabecalho, o que ele
guarda, as acoes, e a janela. O `f:run()` no fim mostra a janela e fica
esperando clique e tecla ate alguem fechar.

Um exemplo maior, com lista e icone, esta no repositorio do Mosaic, na
pasta `examples/afazeres`. Da para instalar e para copiar.

## O cabecalho

Vai no comeco do arquivo, em comentarios. Tudo e opcional.

| campo | para que serve |
|---|---|
| `@name` | o nome no menu e na janela |
| `@version` | aparece no Instalar |
| `@author` | quem fez |
| `@about` | uma linha, no rodape do Instalar |
| `@window` | tamanho da janela, como `40x14` |
| `@icon` | um `.nfp` do programa, ou o nome de um icone do sistema |
| `@files` | os outros arquivos do programa, separados por virgula |
| `@link` | de onde ele se atualiza |

O Mosaic para de ler no primeiro codigo: campo depois disso nao vale.

O `@name` tambem decide o nome do arquivo: `Fazenda Nova` vira
`/apps/fazenda-nova.lua`. Trocar o nome cria outro programa, em vez de
atualizar o que ja existe.

Nao use `@window` maior que a tela de fabrica, que e 51 x 19. A janela
encolhe se nao couber, entao o programa tem de aguentar qualquer tamanho.

## Onde cada coisa mora

```
/apps/horta.lua       programa de um arquivo
/apps/horta/          programa com mais coisa
  horta.lua           o principal, mesmo nome
  horta.nfp           o icone
/home/horta.json      o que ele guarda
```

A pasta `/apps` fica fora do sistema. Atualizar o Mosaic nao encosta nela,
nem no `/home`.

Guarde os dados em `/home`, nunca em `/apps`: remover o programa apaga a
pasta dele inteira.

O computador tem 1 MB de disco no total, e cada arquivo ou pasta gasta no
minimo 500 bytes. Um arquivo so costuma ser melhor que cinco pequenos.

## Mais de um arquivo

Liste os outros em `@files`, com o caminho a partir da pasta do principal:

```
-- @icon  horta.nfp
-- @files horta.nfp, lib/rega.lua
```

Para usar a biblioteca, `require` com ponto no lugar da barra:

```lua
local rega = require("lib.rega")
```

O arquivo `lib/rega.lua` termina com `return` da tabela dele, como toda
biblioteca em Lua. Use so letras, numeros, ponto, traco e `_` nos nomes.

## O icone

E um desenho de 12 x 12 em `.nfp`, o formato do Paint do computador: uma
letra por ponto, de `0` a `f`, e espaco para transparente. Cada quadro de
2 x 3 pontos so aceita duas cores, entao desenho simples fica melhor.

Sem icone aparece a plaquinha padrao. Para usar um do sistema, escreva so
o nome, como em `@icon music`. Os nomes sao os arquivos da pasta
`/os/share/icons`.

## O que o Mosaic oferece

Dentro de um programa existe a tabela `mosaic`:

| nome | o que faz |
|---|---|
| `mosaic.ui` | janelas, botoes e listas (ver o proximo guia) |
| `mosaic.theme` | as cores do sistema, por papel |
| `mosaic.lib(nome)` | carrega uma biblioteca do sistema |
| `mosaic.notify(texto, segundos)` | aviso no canto da tela |
| `mosaic.setTitle(nil, texto)` | muda o titulo da janela |
| `mosaic.launchWith(opcoes, caminho)` | abre outro programa numa janela |
| `mosaic.onMonitor()` | o nome do monitor, ou nil no computador |
| `mosaic.screenSize()` | largura e altura da tela inteira |
| `mosaic.ctrlHeld()` | se o Ctrl esta apertado agora |
| `mosaic.version` | nome e versao do sistema |

E as bibliotecas que mais servem a um programa:

| biblioteca | para que serve |
|---|---|
| `fsx` | ler e gravar: `read`, `write`, `readJSON`, `writeJSON` |
| `httpx` | internet: `get`, `getJSON`, `postJSON`, `download` |
| `hal` | perifericos: `find`, `items`, `energy`, `players`, `setRedstone` |
| `strutil` | texto: `ellipsis`, `short`, `bytes`, `duration` |
| `pixel` | desenho em alta resolucao |

Tudo o que o computador ja tinha continua valendo: `peripheral`,
`redstone`, `rednet`, `turtle`, `term`, `http`.

Um exemplo com periferico:

```lua
local hal = mosaic.lib("hal")
local alto = hal.find("speaker")
if alto then
  alto.playNote("bell", 1, 12)
else
  mosaic.notify("Encoste um alto-falante.")
end
```

Confira sempre se o periferico existe. No jogo alguem tira o bloco com o
programa aberto.

## A regra que nao da para quebrar

Todo laco precisa esperar um evento. Um `while true` sem `os.pullEvent`
nem `sleep` trava o computador inteiro, e o jogo o desliga em cerca de 7
segundos.

Se voce usa `f:run()`, isso ja esta resolvido. Para repetir uma coisa de
tempos em tempos, use um timer, como mostra o proximo guia.

## Programa sem janela propria

Programa comum, que so usa `print` e `read`, tambem funciona e se instala
do mesmo jeito. Ele abre numa janela de terminal, que fecha quando ele
termina. Espere uma tecla no fim para dar tempo de ler.

## Abrir junto com o computador

Rode isto uma vez, no programa ou no `lua` do Terminal:

```lua
settings.set("mosaic.autostart", {
  "/apps/horta.lua",
})
settings.save()
```

A lista e uma so para o computador inteiro: esse comando troca a que
existia.

## Instalar

O app **Instalar** aceita de tres jeitos:

- **Link.** Cole o endereco e aperte Enter. Vale o comando inteiro tambem,
  do jeito que o autor publicou: `wget run https://...` ou
  `pastebin get AbC123`.
- **Arrastar.** Solte o arquivo do seu PC em cima do Minecraft, com o
  computador aberto. Se forem varios, solte todos juntos. Precisa do
  CC:Tweaked 1.101 ou mais novo.
- **Recolher.** Programa que ficou solto na raiz do computador aparece em
  **Soltos no computador**. Adicionar leva para o lugar certo.

Pelo Terminal tambem funciona: depois de um `wget` ou `pastebin`, o Mosaic
pergunta se e para colocar em Programas. O comando `instalar` com o link
abre a janela ja preenchida.

Se o programa de outra pessoa trocar o arquivo que liga o computador, o
Mosaic avisa e oferece voltar ao que era, sem perder o programa.

## Publicar

**No GitHub.** Suba o `.lua` e os arquivos do `@files` na mesma pasta.
Copie o endereco da pagina do arquivo: o Instalar entende tanto a pagina
quanto o botao Raw.

**No Pastebin.** Serve para programa de um arquivo so. Copie o endereco ou
o codigo.

Ponha o endereco no `@link`. Assim quem recebeu o arquivo por outro
caminho tambem consegue atualizar.

## Atualizar

Mude o arquivo no GitHub e aumente o `@version`. Quem ja tem abre o
**Instalar**, escolhe o programa e clica em **Atualizar**.

O que muda e o que esta no cabecalho: arquivo novo entra, arquivo que saiu
do `@files` e apagado, e o que o programa gravou por conta propria fica. O
GitHub leva alguns minutos para servir a versao nova.

## Quando da errado

| o que aparece | o que e |
|---|---|
| Esse link abre uma pagina | nao e o arquivo; use o botao Raw |
| Nao e um programa Lua | erro de escrita; a linha vem na mensagem |
| Falta o arquivo | esta no `@files` mas nao veio; solte todos juntos |
| Domain not permitted | o servidor do jogo bloqueia esse endereco |
| attempt to index nil | faltou conferir se algo existe antes de usar |

Se o programa quebrar, a janela dele fica aberta com o erro e o numero da
linha.

## Antes de publicar

- Abre numa janela pequena, de 26 x 10, sem nada fora do lugar
- Funciona sem o periferico, dizendo o que falta
- Funciona na primeira vez, sem nenhum dado gravado
- Os dados ficam em `/home`
- `@name`, `@version`, `@about` e `@link` preenchidos
- Instalou pelo link num computador limpo
