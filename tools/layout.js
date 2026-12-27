#!/usr/bin/env node
// Confere o layout de todos os apps nos tamanhos de tela que existem no jogo.
//   node tools/layout.js            so' o relatorio (sai com 1 se houver problema)
//   node tools/layout.js fotos      e grava as telas em texto em tools/shots/layout-<tamanho>.txt
'use strict';
const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const EMU = path.join(__dirname, 'emu', 'emu.js');
const SANDBOX = path.join(__dirname, 'emu', 'sandbox');
const SHOTS = path.join(__dirname, 'shots');
const fotos = process.argv[2] === 'fotos';
// Computador avancado de fabrica, o alvo do projeto, e o pocket.
const TELAS = [[51, 19], [80, 30], [26, 20]];

let falhou = 0;
for (const [w, h] of TELAS) {
  const r = spawnSync('node', [EMU, '--script', '/test/layout.lua' + (fotos ? ' fotos' : ''),
    '--width', String(w), '--height', String(h), '--max-events', '100000'], { encoding: 'utf8' });
  const saida = path.join(SANDBOX, 'layout.txt');
  if (!fs.existsSync(saida)) {
    console.log(`Layout ${w}x${h}: nao chegou ao resultado\n${(r.stdout + r.stderr).slice(-1500)}`);
    falhou = 1;
    continue;
  }
  const texto = fs.readFileSync(saida, 'utf8').trim();
  console.log(texto);
  if (!/ 0 problemas$/.test(texto)) falhou = 1;
  if (fotos) {
    fs.mkdirSync(SHOTS, { recursive: true });
    fs.copyFileSync(path.join(SANDBOX, 'fotos.txt'), path.join(SHOTS, `layout-${w}x${h}.txt`));
  }
}
process.exit(falhou);
