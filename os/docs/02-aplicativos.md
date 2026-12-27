# Os aplicativos

## Terminal

O shell da ROM do CC dentro de uma janela. Todos os programas de
sempre funcionam aqui: ls, edit, lua, pastebin, wget.

Depois de um wget ou pastebin, o Mosaic pergunta se o que chegou e para
colocar em Programas. Assim o que voce instala por aqui tambem ganha icone,
atalho e atualizacao. O comando instalar abre o app Instalar.

## Instalar

Poe, atualiza e tira programas. Aceita o link (ou o comando wget inteiro) e
arquivos arrastados do seu PC para a janela.

A lista tem tres partes: os seus programas, o que esta solto no computador,
e os pacotes do Mosaic: reator, prospeccao, turtle, navegador e demos 3D.
Eles vem separados para cada maquina carregar so o que usa.

Remover libera o espaco na hora. O que o programa gravou em /home fica.

## Arquivos

Navega pelo disco, com uma barra lateral de Lugares (Inicio, Area de
trabalho, Programas, Downloads, Imagens, Documentos e Apps) e de Discos.
Disquete que entrar no drive aparece na lista de Discos, e a taskbar
avisa.

Abre, renomeia, copia, recorta, cola, apaga e cria atalho. O que abre
cada tipo de arquivo esta numa tabela so, entao a area de trabalho e o
menu Iniciar abrem igual: .lua pergunta se e para executar ou editar,
.nfp vai para o paint, o resto para o editor.

Teclas: F2 renomeia, Del apaga, Ctrl+X, Ctrl+C e Ctrl+V movem e copiam,
Backspace sobe um nivel, F5 recarrega e F9 esconde a barra lateral. Em
janela estreita ela se esconde sozinha.

## Pastas

Pasta aberta pela area de trabalho vira uma janela de icones, com a
mesma grade da area de trabalho. Backspace sobe um nivel na mesma
janela, para nao entulhar a taskbar.

## Editor

Pergunta o arquivo e entrega para o edit da ROM, na mesma janela.

## Rede

Mostra o estado do relay e lista os outros computadores Mosaic na rede
local. Precisa de um modem no computador para achar os vizinhos.

## Perifericos

Lista tudo que esta conectado, de que lado, e quais metodos cada um
oferece. Serve para descobrir o nome certo antes de escrever codigo.

## Tarefas

O que esta rodando, quanto de memoria, e o botao de fechar. E aqui que
voce mata um programa travado.

## Config

Os assuntos ficam na lista da esquerda: Geral (nome do computador,
relogio da barra e papel de parede), Som, Relay, Rede e Cluster.

Em Avancado, o botao Ver todas lista tudo que comeca com mosaic. e
deixa editar na mao.

## Notas e Relogio

Notas guarda texto em /home. O relogio mostra hora real e do jogo.

## Calculadora

Quatro abas: contas, formas em bloco com desenho e 3D, grafico de funcao,
e contas de stack e bau. Tem um capitulo so para ela mais adiante.

## Musica e Cluster

O tocador e o painel de varios computadores tem capitulo proprio.

## Controle remoto

Manda codigo Lua para outro computador Mosaic pela rede local. Pede o
ID do destino. O outro lado precisa estar com a rede ligada, e com
senha se tiver sido configurada.

## Atualizar OS

Compara os arquivos daqui com o repositorio e baixa so o que mudou.
Clique em Verificar, depois em Atualizar. Reinicie no fim.

Ele so mexe no sistema. Os seus programas em /apps e os seus arquivos em
/home ficam como estao; para atualizar um programa, use o Instalar.

## Papel de parede

Aponte para um .nfp em Config. Uma imagem do tamanho da tela em
caracteres (51 x 19) desenha normal. Uma imagem MAIOR que isso e lida
em alta resolucao, com cada pixel do arquivo virando um sub-pixel:
102 x 57 numa tela padrao.
