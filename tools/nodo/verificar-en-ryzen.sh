#!/bin/bash
# Desde el ASUS (Git Bash), en la raíz del repo o de un worktree: lleva el commit indicado al nodo de
# desarrollo del Ryzen y corre allí typecheck, vitest, build, escáner de secretos y bash -n
# (verificar-rama.sh). Solo verifica lo comiteado. Adaptado de team-portal tools/servidor/nodo-dev.
# Uso: bash tools/nodo/verificar-en-ryzen.sh [commit] [trabajadores]
# Salida: 0 bien, 1 falló un paso, 2 no se pudo comprobar.
set -uo pipefail
SERVIDOR=admin123@100.76.12.10
aqui=$(cd "$(dirname "$0")" && pwd)
sha=$(git rev-parse --verify "${1:-HEAD}^{commit}") || exit 2
[ -z "$(git status --porcelain --untracked-files=no)" ] || echo "AVISO   hay cambios sin comitear: no entran en la verificación"
rama=verificar-${sha:0:12}
git push -q ryzen "$sha:refs/heads/$rama" 2>/dev/null || { echo "no pude llevar $sha al Ryzen (¿falta el remoto ryzen?)" >&2; exit 2; }
ssh -o BatchMode=yes -o ConnectTimeout=15 -o LogLevel=ERROR "$SERVIDOR" \
  "sudo -n -iu dev nodo-dev/con-tope.sh bash -s -- $rama ${2:-8}" < "$aqui/verificar-rama.sh" 2> >(grep -v '^Sistema privado' >&2)
codigo=$?
git push -q ryzen ":refs/heads/$rama" 2>/dev/null || echo "AVISO   quedó la rama $rama en el Ryzen"
exit "$codigo"
