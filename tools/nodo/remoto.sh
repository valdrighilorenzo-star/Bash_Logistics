#!/bin/bash
# Lado del Ryzen de unidad.sh. Lo corre dev dentro del tope; unidad.sh se lo pasa por la entrada estándar:
#   ~/nodo-dev/con-tope.sh bash -s -- <orden> <argumentos>
# Órdenes:
#   preparar <bloque> <rama base>                 worktree ~/IA/personal/wt/bl-<bloque> en la rama bl/<bloque>
#   claude <bloque> <orden.md> <modelo> <esfuerzo> [solo-lectura]
#   codex <bloque> <orden.md> <read-only|workspace-write> <esfuerzo>   (no usable hoy: el sandbox de Codex
#     no arranca en el Ryzen; las revisiones de Codex van por pedir-codex.ps1 desde el PC con -Incrustar)
# La orden .md ya está en ~/bl-ordenes/. Los informes quedan en ~/bl-informes/<bloque>-<orden>.*
# Al terminar un agente con escritura, lo que deje sin comitear se comitea en bl/<bloque> y se
# publica en el repo bare (de ahí lo trae el ASUS). Salida: 0 bien, 1 el agente o un paso falló, 2 uso.
set -uo pipefail
[ "$(id -un)" = dev ] || { echo "correlo como dev" >&2; exit 2; }
ahora=$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))
if [ "$ahora" -ge 330 ] && [ "$ahora" -lt 495 ]; then echo "ventana de respaldo (05:30 a 08:15 UTC): no corro" >&2; exit 2; fi
REPO=$HOME/IA/personal/portal-producto
orden=${1:-}; bloque=${2:-}
[[ $bloque =~ ^[a-z0-9-]+$ ]] || { echo "bloque no válido: $bloque" >&2; exit 2; }
wt=$HOME/IA/personal/wt/bl-$bloque
mkdir -p "$HOME/bl-informes"

publicar() {
  cd "$wt" || return 1
  if [ -n "$(git status --porcelain)" ]; then
    git add -A && git -c user.name=enzodev -c user.email=valdrighilorenzo@gmail.com \
      commit -q -m "bl/$bloque: trabajo del agente sin revisar" || return 1
  fi
  git push -q origin "bl/$bloque" || return 1
  echo "=== git: $(git log --oneline "origin/${BASE:-main}..HEAD" 2>/dev/null | wc -l) commit(s) en bl/$bloque · cabeza $(git log --oneline -1 | cut -c1-60)"
}

case "$orden" in
  preparar)
    base=${3:?falta la rama base}
    [[ $base =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "rama base no válida" >&2; exit 2; }
    git -C "$REPO" fetch -q origin || exit 1
    if [ ! -d "$wt" ]; then
      git -C "$REPO" worktree add -q "$wt" -B "bl/$bloque" "origin/$base" || exit 1
    else
      echo "AVISO   $wt ya existía: se deja en su rama"
    fi
    huella=$(sha256sum "$wt/package-lock.json" | cut -c1-64)
    if [ "$(cat "$wt/node_modules/.huella-lock" 2>/dev/null)" != "$huella" ]; then
      (cd "$wt" && npm ci --silent >/dev/null 2>&1 && echo "$huella" > node_modules/.huella-lock) || { echo "FALLA   npm ci"; exit 1; }
    fi
    echo "OK      bl-$bloque · rama $(git -C "$wt" rev-parse --abbrev-ref HEAD) · $(git -C "$wt" log --oneline -1 | cut -c1-60)"
    ;;
  claude)
    archivo=$HOME/bl-ordenes/${3:?falta la orden}; modelo=${4:-sonnet}; esfuerzo=${5:-medium}; modo=${6:-}
    [ -f "$archivo" ] && [ -d "$wt" ] || { echo "falta la orden o el worktree" >&2; exit 2; }
    salida=$HOME/bl-informes/$bloque-$(basename "$archivo" .md).json
    if [ "$modo" = solo-lectura ]; then
      herramientas='Read,Grep,Glob,Bash(git diff *),Bash(git log *),Bash(git status *),Bash(git show *),Bash(git -C * log *),Bash(git -C * show *),Bash(npm run typecheck),Bash(npx vitest *),Bash(node --check *)'
      permiso=default; negadas='Edit,Write,NotebookEdit'
    else
      herramientas='Read,Edit,Write,Grep,Glob,Bash(npm *),Bash(npx *),Bash(node *),Bash(git *)'
      permiso=acceptEdits; negadas=''
    fi
    cd "$wt" || exit 2
    setsid nohup claude -p --model "$modelo" --effort "$esfuerzo" --permission-mode "$permiso" --allowedTools "$herramientas" \
      ${negadas:+--disallowedTools "$negadas"} --strict-mcp-config --no-session-persistence --output-format json \
      < "$archivo" > "$salida" 2> "$salida.err" &
    wait $!
    codigo=0
    node -e '
      const j = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
      const u = j.usage || {};
      console.log("=== error: " + !!j.is_error + " · turnos: " + j.num_turns + " · segundos: " + Math.round((j.duration_ms || 0) / 1000) + " · tokens salida: " + (u.output_tokens || "?"));
      console.log(j.result || "(sin texto final)");
      process.exit(j.is_error ? 1 : 0);
    ' "$salida" || codigo=1
    [ "$modo" = solo-lectura ] || publicar || codigo=1
    exit "$codigo"
    ;;
  codex)
    archivo=$HOME/bl-ordenes/${3:?falta la orden}; sandbox=${4:-read-only}; esfuerzo=${5:-medium}
    [[ $sandbox =~ ^(read-only|workspace-write)$ ]] || { echo "sandbox no válido" >&2; exit 2; }
    [[ $esfuerzo =~ ^(low|medium|high)$ ]] || { echo "esfuerzo no válido" >&2; exit 2; }
    [ -f "$archivo" ] && [ -d "$wt" ] || { echo "falta la orden o el worktree" >&2; exit 2; }
    salida=$HOME/bl-informes/$bloque-$(basename "$archivo" .md).md
    cd "$wt" || exit 2
    { echo "Encargo de Claude (directora de Bash Logistics). Sandbox: $sandbox. No comitees, no publiques, no apliques esquema en ninguna base y no leas credenciales. Tu último mensaje es el informe completo."; echo; cat "$archivo"; } \
      | setsid nohup codex exec -C "$wt" -s "$sandbox" -c "model_reasoning_effort=\"$esfuerzo\"" --ephemeral --color never -o "$salida" - > "$salida.log" 2>&1 &
    wait $!
    codigo=$?
    echo "=== codex terminó con código $codigo"
    cat "$salida" 2>/dev/null || { echo "(sin informe)"; codigo=1; }
    [ "$sandbox" = read-only ] || publicar || codigo=1
    exit "$codigo"
    ;;
  *) echo "orden no válida: $orden" >&2; exit 2 ;;
esac
