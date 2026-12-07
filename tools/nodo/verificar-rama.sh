#!/bin/bash
# Verifica un commit de Bash Logistics en el nodo de desarrollo del Ryzen: typecheck, vitest, build,
# escáner de secretos y sintaxis de los scripts bash. Lo corre dev dentro del tope;
# verificar-en-ryzen.sh se lo pasa por la entrada estándar:
#   ~/nodo-dev/con-tope.sh bash -s -- <rama del repo bare> [trabajadores de vitest]
# Una línea por paso (OK o FALLA, con segundos) y, si falla, el final de su registro.
# Salida: 0 todo bien, 1 algún paso falló, 2 no se pudo comprobar.
set -uo pipefail
[ "$(id -un)" = dev ] || { echo "correlo como dev" >&2; exit 2; }
[ $# -ge 1 ] || { echo "uso: verificar-rama.sh <rama> [trabajadores]" >&2; exit 2; }
rama=$1; trabajadores=${2:-8}
[[ $rama =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "rama no válida: $rama" >&2; exit 2; }
[[ $trabajadores =~ ^[0-9]+$ ]] || { echo "trabajadores no válido: $trabajadores" >&2; exit 2; }
# Fuera de la ventana de respaldo del servidor (05:30 a 08:15 UTC)
ahora=$((10#$(date -u +%H) * 60 + 10#$(date -u +%M)))
if [ "$ahora" -ge 330 ] && [ "$ahora" -lt 495 ]; then echo "ventana de respaldo (05:30 a 08:15 UTC): no corro" >&2; exit 2; fi

REPO=$HOME/IA/personal/portal-producto
wt=$HOME/IA/personal/wt/bl-verificar
git -C "$REPO" fetch -q origin "$rama" || { echo "no pude traer $rama" >&2; exit 2; }
sha=$(git -C "$REPO" rev-parse FETCH_HEAD)
[ -d "$wt" ] || git -C "$REPO" worktree add -q --detach "$wt" "$sha" || exit 2
git -C "$wt" checkout -q --detach "$sha" || { echo "no pude situar $wt en $sha" >&2; exit 2; }
cd "$wt" || exit 2

# npm ci solo cuando cambia package-lock.json
huella=$(sha256sum package-lock.json | cut -c1-64)
if [ ! -d node_modules ] || [ "$(cat node_modules/.huella-lock 2>/dev/null)" != "$huella" ]; then
  npm ci --silent >/dev/null 2>&1 || { echo "FALLA   npm ci"; exit 1; }
  echo "$huella" > node_modules/.huella-lock
fi

REGISTRO=$(mktemp)
fallos=0
paso() {
  local nombre=$1 t=$SECONDS
  shift
  if "$@" > "$REGISTRO" 2>&1; then
    printf 'OK      %-10s %4s s\n' "$nombre" "$((SECONDS - t))"
  else
    printf 'FALLA   %-10s %4s s\n' "$nombre" "$((SECONDS - t))"
    tail -n 40 "$REGISTRO" | sed 's/^/        /'
    fallos=1
  fi
}
sintaxis() {
  local f mal=0
  while IFS= read -r f; do bash -n "$f" || mal=1; done < <(git ls-files 'tools/**/*.sh' '.claude/hooks/*.sh')
  return "$mal"
}

echo "commit $(git log --oneline -1 | cut -c1-72) · $(uname -n) · vitest con $trabajadores trabajadores"
paso typecheck npm run typecheck
paso vitest npx vitest run --maxWorkers="$trabajadores"
sed 's/\x1b\[[0-9;]*m//g' "$REGISTRO" | grep -E '^ *(Test Files|Tests) ' | sed 's/^ */        /'
paso build npm run build
paso secretos node tools/seguridad/escanear-secretos.mjs
paso "bash -n" sintaxis
rm -f "$REGISTRO"
exit "$fallos"
