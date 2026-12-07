#!/bin/bash
# Lado del ASUS para delegar unidades de Bash Logistics al nodo de desarrollo del Ryzen (PP-DEC-29).
# Uso, desde la raíz del repo o de un worktree (Git Bash):
#   bash tools/nodo/unidad.sh preparar <bloque> <rama base>   lleva la rama base al Ryzen y prepara bl/<bloque>
#   bash tools/nodo/unidad.sh claude <bloque> <orden.md> [modelo] [esfuerzo] [solo-lectura]
#   bash tools/nodo/unidad.sh codex <bloque> <orden.md> [read-only|workspace-write] [esfuerzo]
#   bash tools/nodo/unidad.sh esperar <bloque>                se reengancha a una unidad en curso y muestra su salida
#   bash tools/nodo/unidad.sh traer <bloque>                  trae bl/<bloque> del Ryzen como rama local
# Las unidades de agente corren separadas de la conexión (setsid): si el SSH se corta, siguen, publican
# su rama al terminar y «esperar» muestra el resultado.
# La orden viaja al Ryzen; el .env y las credenciales nunca. Salida: la de remoto.sh (0, 1 o 2).
set -uo pipefail
SERVIDOR=admin123@100.76.12.10
aqui=$(cd "$(dirname "$0")" && pwd)
orden=${1:-}; bloque=${2:-}
[[ $bloque =~ ^[a-z0-9-]+$ ]] || { echo "bloque no válido: $bloque" >&2; exit 2; }
remoto() {
  ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=60 -o LogLevel=ERROR "$SERVIDOR" \
    "sudo -n -iu dev nodo-dev/con-tope.sh bash -s -- $*" < "$aqui/remoto.sh" 2> >(grep -v '^Sistema privado' >&2)
}
case "$orden" in
  preparar)
    base=${3:?falta la rama base}
    git push -q ryzen "$base:refs/heads/$base" 2>/dev/null || { echo "no pude llevar $base al Ryzen" >&2; exit 2; }
    remoto preparar "$bloque" "$base"
    ;;
  claude|codex)
    archivo=${3:?falta la orden .md}
    [ -f "$archivo" ] || { echo "no existe $archivo" >&2; exit 2; }
    if grep -qE '(sb_secret_[A-Za-z0-9]|sb_publishable_[A-Za-z0-9]|eyJ[A-Za-z0-9_-]{20,}\.|SUPABASE_DB_URL=[^ ]|postgres(ql)?://[^ ]*:[^ ]*@)' "$archivo"; then echo "la orden parece llevar una credencial: no la envío" >&2; exit 2; fi
    nombre=$(basename "$archivo")
    [[ $nombre =~ ^[A-Za-z0-9._-]+\.md$ ]] || { echo "nombre de orden no válido: $nombre" >&2; exit 2; }
    ssh -o BatchMode=yes -o LogLevel=ERROR "$SERVIDOR" "sudo -n -iu dev bash -c 'mkdir -p ~/bl-ordenes && cat > ~/bl-ordenes/$nombre'" < "$archivo" 2> >(grep -v '^Sistema privado' >&2) || exit 2
    shift 3
    extra="$*"
    [[ $extra =~ ^[A-Za-z0-9._\ -]*$ ]] || { echo "argumentos no válidos" >&2; exit 2; }
    ssh -o BatchMode=yes -o LogLevel=ERROR "$SERVIDOR" "sudo -n -iu dev bash -c 'cat > ~/bl-ordenes/remoto.sh'" < "$aqui/remoto.sh" 2> >(grep -v '^Sistema privado' >&2) || exit 2
    ssh -o BatchMode=yes -o LogLevel=ERROR "$SERVIDOR"       "sudo -n -iu dev bash -c 'mkdir -p ~/bl-informes; setsid nohup nodo-dev/con-tope.sh bash ~/bl-ordenes/remoto.sh $orden $bloque $nombre $extra > ~/bl-informes/$bloque.salida 2>&1 < /dev/null & echo \$! > ~/bl-informes/$bloque.pid'" 2> >(grep -v '^Sistema privado' >&2) || exit 2
    exec bash "$0" esperar "$bloque"
    ;;
  esperar)
    ssh -o BatchMode=yes -o ServerAliveInterval=30 -o LogLevel=ERROR "$SERVIDOR" "sudo -n -iu dev bash -s -- $bloque" 2> >(grep -v '^Sistema privado' >&2) <<'FIN'
p=$(cat ~/bl-informes/$1.pid 2>/dev/null)
[ -n "$p" ] && tail --pid="$p" -f /dev/null
cat ~/bl-informes/$1.salida
FIN
    ;;
  traer)
    git fetch -q ryzen "+refs/heads/bl/$bloque:refs/heads/bl/$bloque" 2>/dev/null || { echo "no pude traer bl/$bloque" >&2; exit 2; }
    git log --oneline -5 "bl/$bloque"
    ;;
  *) echo "orden no válida: $orden" >&2; exit 2 ;;
esac
