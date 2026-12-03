#!/bin/bash
# Botão "Rodar pendentes" (Central de Emissão, pelo escutador):
#   1) emite as complementares pendentes (index.js)
#   2) ao terminar, chama o patch do EDI Henkel (mesma sessão SSW compartilhada)
# Informa o progresso ao DAGO (barra do botão). Substitui os crons do complementar e do patch.
# Ver log ao vivo: tail -f logs/pendentes_$(date +%F).log

export TZ=America/Sao_Paulo

BASE_DIR="${COMPLEMENTAR_DIR:-/home/rodrigo/projetodago/robos/RoboComplementar}"
EDI_DIR="${EDI_HENKEL_DIR:-/home/rodrigo/projetodago/robos/EDI/EDIHenkel}"
cd "$BASE_DIR" || exit 1

# Node 20 via nvm (Playwright exige 20), se houver.
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh" && nvm use 20 >/dev/null 2>&1

if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
fi

LOG_DIR="$BASE_DIR/logs"
mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/pendentes_$(date +%F).log"

# Mesmo lock do run-robo-complementar.sh: nunca dois complementares ao mesmo tempo.
LOCK_FILE="/tmp/robo-complementar.lock"

# Navegador visível exige tela: no servidor (sem DISPLAY) roda dentro de um Xvfb.
NODE_BIN="$(command -v node)"
if [ -z "$DISPLAY" ] && command -v xvfb-run >/dev/null 2>&1; then
  RODAR=(xvfb-run -a -s "-screen 0 1366x768x24" "$NODE_BIN")
else
  RODAR=("$NODE_BIN")
fi

progresso() { # etapa status [mensagem]
  "$NODE_BIN" -e 'require("./ssw/sessaoSswApi").reportarProgresso("complementar", process.argv[1], process.argv[2], process.argv[3], ["Complementar","Patch EDI"])' "$1" "$2" "${3:-}"
}

{
  flock -n 200 || { echo "[$(date)] ⛔ Complementar já rodando. Abortando."; progresso "Complementar" "erro" "Já havia um complementar rodando."; exit 0; }

  echo "[$(date)] ▶ Complementar (pendentes) iniciando..."
  progresso "Complementar" "rodando"
  "${RODAR[@]}" index.js
  CODIGO=$?
  echo "[$(date)] Complementar terminou com código $CODIGO"

  if [ $CODIGO -ne 0 ]; then
    progresso "Complementar" "erro" "O robô complementar terminou com erro (código $CODIGO). Veja logs/pendentes_$(date +%F).log."
    exit $CODIGO
  fi
  progresso "Complementar" "ok"

  echo "[$(date)] ▶ Chamando o patch do EDI..."
  progresso "Patch EDI" "rodando"
  if bash "$EDI_DIR/run-edi-patch.sh"; then
    progresso "Patch EDI" "ok"
    echo "[$(date)] ✅ Patch EDI finalizado (log em $EDI_DIR/logs/patch_$(date +%F).log)."
  else
    progresso "Patch EDI" "erro" "O patch do EDI terminou com erro. Veja $EDI_DIR/logs/patch_$(date +%F).log."
    exit 1
  fi
} 200>"$LOCK_FILE" >> "$LOG" 2>&1
